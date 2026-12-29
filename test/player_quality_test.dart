import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'package:bechi_player_prototype/player_view.dart';
import 'package:bechi_player_prototype/player_controls.dart';
import 'package:bechi_player_prototype/player_preview.dart';
import 'package:bechi_player_prototype/player_tools.dart';
import 'package:bechi_player_prototype/fairplay_player.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'native_source_test.dart' show MemorySessionStore;
import 'quality_change_test.dart' show automatic, original, reserve, resume;

// Reuse the iOS view adapter to drive the real page with deterministic decoder
// events. No native player, network or user profile is used by the widget test.
class _TestEngine extends FairPlayPlayer {
  static const channel = MethodChannel('test/player-quality');
  _TestEngine() : super(commands: channel, events: const Stream.empty());
  final calls = <String>[];
  @override
  Future<void> stop() async {
    calls.add('stop');
    acceptEvent({
      'id': id,
      'position_ms': 0,
      'duration_ms': 0,
      'playing': false,
    });
  }

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final clip = playable as Media;
    final full = clip.uri == original;
    calls.add(full ? '1080p' : 'auto');
    if (calls.length > 1) expect(clip.start, resume);
    acceptEvent({
      'id': id,
      'playing': play,
      'position_ms':
          resume.inMilliseconds + (calls.length > 1 && play ? 100 : 0),
      'duration_ms': 2710000,
      'width': full ? 1920 : 854,
      'height': full ? 1080 : 480,
    });
  }
}

void main() {
  test('preview snaps every 10 seconds in either direction, excluding EOF', () {
    const total = Duration(seconds: 30);
    final frames = [
      0,
      9,
      10,
      19,
      20,
      30,
      19,
      9,
    ].map((n) => playerPreviewPosition(Duration(seconds: n), total).inSeconds);
    expect(frames, [0, 0, 10, 10, 20, 20, 10, 0]);
    expect(
      playerPreviewPosition(const Duration(milliseconds: 9999), total),
      Duration.zero,
    );
  });
  test(
    'technical details distinguish buffer fill, time, language and peers',
    () {
      const data = PlayerState(
        position: Duration(seconds: 51),
        duration: Duration(minutes: 5),
        buffer: Duration(seconds: 65),
        bufferingPercentage: 65,
      );
      final rows = playbackInformation(
        data,
        language: 'por',
        subtitleId: 'no',
        torrent: {
          'usefulPeers': 8,
          'buffering': {'receivedBytes': 1048576, 'requiredBytes': 2097152},
        },
      );
      expect(rows['Carga do buffer'], '65%');
      expect(rows['Buffer à frente'], '14,0 s');
      expect(rows['Carregado até'], '01:05 de 05:00');
      expect(rows['Peers disponíveis'], '8');
      expect(rows['Idioma do áudio'], 'Português');
      expect(rows['Legendas'], 'Desativadas');
      expect(rows['Buffer do Magnet'], '1,0 de 2,0 MiB');
      expect(
        playbackInformation(data, live: true),
        isNot(contains('Carregado até')),
      );
      final stale = playbackInformation(
        data.copyWith(position: const Duration(seconds: 99)),
      );
      expect(stale['Buffer à frente'], '0,0 s');
      expect(stale, isNot(contains('Carregado até')));
    },
  );
  testWidgets(
    'quality badge sits above the right-aligned title with and without peers',
    (tester) async {
      for (final size in [
        const Size(844, 390),
        const Size(568, 320),
        const Size(375, 812),
      ]) {
        await tester.binding.setSurfaceSize(size);
        for (final peers in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SafeArea(
                  child: PlayerHeading(
                    title: 'Título de teste para o player',
                    episode: 'T1 · E3 · Teste de reprodução',
                    quality: 'Full HD',
                    onBack: () {},
                    onNext: () {},
                    onRestart: () {},
                    onOptions: () {},
                    onCast: () {},
                    connection: peers
                        ? const TorrentSignal(
                            status: {'usefulPeers': 8},
                            showBuffer: false,
                          )
                        : null,
                  ),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          final info = tester.getRect(find.byKey(const Key('player-info')));
          final badge = tester.getRect(
            find.byKey(const Key('player-quality-badge')),
          );
          final title = tester.getRect(
            find.text('Título de teste para o player'),
          );
          expect(badge.bottom, lessThanOrEqualTo(title.top - 3));
          expect(badge.right, closeTo(info.right, .5));
          expect(info.right, lessThanOrEqualTo(size.width));
          expect(badge.top, greaterThanOrEqualTo(0));
          expect(
            find.text('8 peers disponíveis'),
            peers ? findsOneWidget : findsNothing,
          );
          expect(title.right, closeTo(badge.right, .5));
        }
      }
      await tester.binding.setSurfaceSize(null);
    },
  );
  for (final mode in [
    'ready',
    'tools',
    'noQuality',
    'noTime',
    'noReadings',
    'cancel',
    'failed',
    'exit',
    'frozen',
    'advancing',
    'paused',
  ]) {
    testWidgets(
      'Player first open and quality change $mode',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(844, 390));
        final messenger = tester.binding.defaultBinaryMessenger;
        final commands = <String>[];
        for (final channel in [
          _TestEngine.channel,
          SystemChannels.platform_views,
        ]) {
          messenger.setMockMethodCallHandler(channel, (call) async {
            if (channel == _TestEngine.channel) commands.add(call.method);
            return null;
          });
        }
        var polls = 0;
        final api = BechiApi(
          store: MemorySessionStore(),
          transport: (m, path, body, scope) async {
            final q = Uri.parse(path).queryParameters;
            if (q['status'] == '1') {
              expect(q['position_ms'], resume.inMilliseconds.toString());
              if (++polls == 1) return reserve;
              if (mode == 'failed') {
                throw const ApiFailure('NETWORK', 'Sem conexão');
              }
              return {...reserve, 'received_bytes': 40000000, 'ready': true};
            }
            return {
              'data': {'ok': true},
            };
          },
        );
        api.preferences = {
          'show_quality': !['noQuality', 'noReadings'].contains(mode),
          'show_end_time': !['noTime', 'noReadings'].contains(mode),
        };
        addTearDown(() async {
          api.dispose();
          messenger.setMockMethodCallHandler(_TestEngine.channel, null);
          messenger.setMockMethodCallHandler(
            SystemChannels.platform_views,
            null,
          );
          await tester.binding.setSurfaceSize(null);
        });
        final src = codecCases.firstWhere((s) => s.id == 'codec-mp4');
        final session = NativeSourceSession(api, src, onStatus: (_) {})
          ..current = NativePlayback(
            url: automatic,
            name: 'Teste',
            sourceType: 'terabox',
            variants: const [
              {'label': '1080p', 'url': original},
            ],
          );
        final engine = _TestEngine();
        final key = GlobalKey<NativePlayerPageState>();
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: NativePlayerPage(
              key: key,
              api: api,
              source: src,
              player: Player(platformPlayer: engine),
              preparedSession: session,
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (['tools', 'noQuality', 'noTime', 'noReadings'].contains(mode)) {
          expect(find.textContaining('Termina às'), findsNothing);
          expect(find.textContaining('Buffer '), findsNothing);
          expect(find.text('Carga do buffer'), findsNothing);
          expect(
            find.text('SD'),
            api.preferences['show_quality'] ? findsOneWidget : findsNothing,
          );
          expect(find.textContaining('854 × 480'), findsNothing);
          {
            final before = commands.length;
            await tester.tap(find.byKey(const Key('player-information')));
            await tester.pumpAndSettle();
            expect(find.text('Informações da reprodução'), findsOneWidget);
            expect(find.text('854 × 480'), findsOneWidget);
            expect(
              find.text('Termina às'),
              api.preferences['show_end_time'] ? findsOneWidget : findsNothing,
            );
            await tester.pump(const Duration(seconds: 5));
            await tester.tap(find.byType(CloseButton));
            await tester.pumpAndSettle();
            expect(find.text('854 × 480'), findsNothing);
            expect(find.byKey(const Key('player-information')), findsOneWidget);
            expect(
              commands
                  .skip(before)
                  .where((e) => ['pause', 'seek', 'open', 'stop'].contains(e)),
              isEmpty,
            );
          }
          if (mode != 'tools') {
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
            return;
          }
          final bar = find.byKey(const Key('player-seek'));
          final touch = await tester.startGesture(tester.getCenter(bar));
          await touch.moveBy(const Offset(20, 0));
          await tester.pump();
          expect(key.currentState!.dragging, isNotNull);
          final track = tester.getRect(bar);
          for (final fraction in [.25, .75, .99, .01, .5]) {
            await touch.moveTo(
              Offset(track.left + track.width * fraction, track.center.dy),
            );
            await tester.pump();
            final slider = tester.widget<Slider>(bar);
            final target = track.left + track.width * slider.value / slider.max;
            final preview = find.byType(PlayerSeekPreview);
            final box = tester.getRect(preview);
            expect(box.center.dx, closeTo(target, .5));
            expect(track.center.dy - box.bottom, closeTo(14, .5));
            expect(
              tester.widget<PlayerSeekPreview>(preview).position.inSeconds,
              slider.value ~/ 10000 * 10,
            );
          }
          await touch.up();
          await tester.pump();
          final options = key.currentState!.chooseOptions();
          await tester.pumpAndSettle();
          final timer = find.byKey(const Key('sleep-timer'));
          await tester.ensureVisible(timer);
          await tester.tap(timer);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Ao terminar').last);
          await tester.pumpAndSettle();
          Navigator.of(tester.element(timer)).pop();
          await tester.pumpAndSettle();
          await options;
          expect(find.text('Dormir ao terminar'), findsOneWidget);
          engine.acceptEvent({
            'id': engine.id,
            'playing': false,
            'completed': true,
            'position_ms': 2710000,
            'duration_ms': 2710000,
          });
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(find.text('Temporizador encerrado'), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          return;
        }
        if (['frozen', 'advancing', 'paused'].contains(mode)) {
          final screen = key.currentState!;
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          void sample(int offset) => engine.acceptEvent({
            'id': engine.id,
            'playing': true,
            'position_ms': resume.inMilliseconds + offset,
            'duration_ms': 2710000,
            'width': 854,
            'height': 480,
          });
          sample(10);
          await tester.pump();
          expect(screen.firstFrameMs, isNull);
          if (mode == 'advancing') {
            sample(310);
            await tester.pump();
            expect(screen.firstFrameMs, isNotNull);
          }
          if (mode == 'paused') await screen.togglePlayback();
          commands.clear();
          screen.lastAdvance = DateTime.now().subtract(
            const Duration(seconds: 8),
          );
          await tester.pump(const Duration(seconds: 5));
          await tester.pump(const Duration(seconds: 5));
          expect(
            commands.where((v) => v == 'pause' || v == 'play'),
            mode == 'frozen' ? ['pause', 'play'] : isEmpty,
          );
          expect(engine.calls, ['auto']);
          expect(polls, 0);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          return;
        }
        await tester.tap(find.byKey(const Key('player-quality')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('1080p'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(session.position, resume);
        expect(engine.calls, ['auto', 'stop']);
        expect(
          find.byKey(const Key('player-loading-black-background')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('player-quality')), findsNothing);
        expect(find.textContaining('25%'), findsOneWidget);
        expect(find.text('Faltam 30,0 MB'), findsOneWidget);
        if (mode == 'exit') {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 3));
          expect(engine.calls, ['auto', 'stop']);
          expect(polls, 1);
          expect(session.scope.cancelled, isTrue);
          return;
        }
        if (mode == 'cancel') await tester.tap(find.text('Cancelar'));
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(milliseconds: 300));
        expect(engine.calls, [
          'auto',
          'stop',
          if (mode != 'ready') 'stop',
          mode == 'ready' ? '1080p' : 'auto',
        ]);
        expect(
          key.currentState!.quality,
          mode == 'ready' ? '1080p' : 'Automática',
        );
        expect(key.currentState!.busy, isFalse);
        expect(key.currentState!.error, isNull);
        expect(engine.state.playing, isTrue);
        expect(
          find.byKey(const Key('player-loading-black-background')),
          findsNothing,
        );
        expect(find.byKey(const Key('player-quality')), findsOneWidget);
        expect(
          find.textContaining('Voltamos para'),
          mode == 'failed' ? findsOneWidget : findsNothing,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
}

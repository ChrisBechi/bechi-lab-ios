import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'package:bechi_player_prototype/player_view.dart';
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
  for (final mode in [
    'ready',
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

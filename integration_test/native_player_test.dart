import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/catalog.dart'
    show CatalogHome, CatalogHighlights, TitleDetails;
import 'package:bechi_player_prototype/player_view.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'package:bechi_player_prototype/ios_catalog_tabs.dart';
import 'package:bechi_player_prototype/official_episode_view.dart';
import 'package:bechi_player_prototype/screen_loading.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'package:bechi_player_prototype/native_engine.dart'
    show selectNativeSubtitle;
import '../test/catalog_navigation_test.dart' show CatalogApi;

// The official libmpv 0.6.0 simulator slice has no AudioUnit driver. Exercise
// actual decoding through a virtual sink only in CI, never in device builds.
const simulatorDecoderOnly = bool.fromEnvironment(
  'BECHI_SIMULATOR_DECODER_ONLY',
);
const simulatorTestChannel = MethodChannel('app.bechiflix.native/test');
const expectedCodecs = {
  'codec-avi': ('mpeg4', 'mp3'),
  'codec-hevc': ('hevc', 'eac3'),
  'codec-mp4': ('h264', 'aac'),
  'codec-mkv': ('h264', 'ac3'),
  'codec-webm': ('vp9', 'opus'),
  'codec-mov': ('h264', 'pcm_s16le'),
  'codec-ts': ('h264', 'aac'),
  'codec-flv': ('flv1', 'mp3'),
  'codec-wmv': ('wmv2', 'wmav2'),
  'codec-mpeg': ('mpeg2video', 'mp2'),
  'codec-dts': ('h264', 'dts'),
};
Future<void> prepareDiagnosticPlayer(Player player) async {
  if (!simulatorDecoderOnly) return;
  final context = await simulatorTestChannel.invokeMapMethod<String, dynamic>(
    'context',
  );
  if (!Platform.isIOS || context?['simulator'] != true) {
    throw StateError('Virtual audio is restricted to the iOS simulator test.');
  }
  await (player.platform as NativePlayer).setProperty('ao', 'null');
}

class EmptyStore implements SessionStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String? value) async {}
}

Future<void> until(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 25),
}) async {
  final end = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(end)) {
      fail('O motor nativo não atingiu o estado esperado.');
    }
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
  }
}

Future<void> showControls(
  WidgetTester tester,
  GlobalKey<NativePlayerPageState> key,
  String target,
) async {
  // A player can report playing before the new texture and controls mount.
  await tester.pump();
  await until(tester, () {
    final state = key.currentState;
    return state != null &&
        state.mediaLoaded &&
        !state.busy &&
        (!state.player.state.playing || !state.player.state.buffering) &&
        state.error == null;
  });
  final state = key.currentState!;
  final button = find.byKey(Key(target));
  final wasPlaying = state.player.state.playing;
  // Wait for any outstanding single/double tap and the resulting rebuild.
  await tester.pump(const Duration(milliseconds: 400));
  if (!state.controls) {
    // The platform texture ignores taps. Use the gesture surface, clear of
    // the centre spinner and the overlay buttons at the top and bottom.
    final surface = find.byKey(const Key('player-touch-surface'));
    const point = Alignment(-.45, -.15);
    await until(
      tester,
      () => surface.hitTestable(at: point).evaluate().isNotEmpty,
    );
    await tester.tapAt(point.withinRect(tester.getRect(surface)));
    await until(tester, () => state.controls);
    expect(state.player.state.playing, wasPlaying);
  }
  await tester.pump();
  if (button.evaluate().isEmpty) {
    debugPrint(
      'NATIVE_TEST_CONTROLS target=$target controls=${state.controls} '
      'loaded=${state.mediaLoaded} busy=${state.busy} '
      'playing=${state.player.state.playing} audio=${state.audioTracks.length} '
      'subtitles=${state.subtitleTracks.length}',
    );
  }
  await until(tester, () => button.evaluate().isNotEmpty);
  await tester.ensureVisible(button);
  await tester.pump();
  await until(tester, () => button.hitTestable().evaluate().isNotEmpty);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final diagnosticRunId = DateTime.now().microsecondsSinceEpoch.toString();
  debugPrint('NATIVE_CODEC_BEGIN $diagnosticRunId');
  if (Platform.isIOS && simulatorDecoderOnly) {
    testWidgets('iPhone renders distinct loading pages and pagination', (
      tester,
    ) async {
      final layouts = <String>{};
      for (final screen in LoadingScreen.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: SafeArea(child: ScreenLoading(screen))),
          ),
        );
        // The shimmer never settles. Sample after layout, then change pages.
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(ValueKey('skeleton-${screen.name}')), findsOneWidget);
        final boxes = tester.widgetList<SizedBox>(
          find.descendant(
            of: find.byType(ScreenLoading),
            matching: find.byType(SizedBox),
          ),
        );
        layouts.add(boxes.map((box) => '${box.width}x${box.height}').join(','));
      }
      expect(layouts, hasLength(LoadingScreen.values.length));
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  Text('Catálogo'),
                  ScreenLoading.nextRow(search: false),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Catálogo'), findsOneWidget);
      final grid = tester.widget<GridView>(find.byType(GridView));
      final layout =
          grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(grid.childrenDelegate.estimatedChildCount, layout.crossAxisCount);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      debugPrint('NATIVE_SKELETONS_OK layouts=${layouts.length} pagination=1');
    });
    testWidgets(
      'iPhone isolates the official view and closes it on episode change',
      (tester) async {
        const channel = MethodChannel('app.bechiflix.native/hosted');
        Future<List<dynamic>> views([bool? enabled]) async => (await channel
            .invokeListMethod<dynamic>('testOfficialEpisode', enabled))!;
        expect(await views(true), isEmpty);
        addTearDown(() async {
          await views(false);
        });
        Future<void> expectView(int? episode) async {
          final end = DateTime.now().add(const Duration(seconds: 20));
          List<dynamic> rows;
          do {
            await tester.pump(const Duration(milliseconds: 150));
            rows = await views();
            if (episode == null && rows.isEmpty) return;
            if (episode != null &&
                rows.length == 1 &&
                rows.single['visible'] == true &&
                rows.single['episode'] == episode) {
              expect(rows.single['persistent'], isFalse);
              expect(rows.single['popups'], isFalse);
              return;
            }
          } while (DateTime.now().isBefore(end));
          fail('Expected a single official view for $episode, got $rows');
        }

        final episode = ValueNotifier<int?>(2);
        addTearDown(episode.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder<int?>(
                valueListenable: episode,
                builder: (_, selected, _) => selected == null
                    ? const SizedBox.shrink()
                    : OfficialEpisodeView(
                        episode: selected,
                        onBack: () => episode.value = null,
                        onEpisodes: () => episode.value = 8,
                        onNext: selected == 8
                            ? null
                            : () => episode.value = selected + 1,
                        onTryServer: () => fail('Unexpected server request'),
                      ),
              ),
            ),
          ),
        );
        await expectView(2);
        await tester.tap(find.byTooltip('Próximo episódio'));
        await expectView(3);
        await tester.tap(find.byTooltip('Episódios'));
        await expectView(8);
        expect(find.byTooltip('Próximo episódio'), findsNothing);
        await tester.tap(find.byTooltip('Voltar'));
        await expectView(null);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        debugPrint(
          'NATIVE_OFFICIAL_OK isolated local document E2 E3 E8 closed',
        );
      },
    );
    testWidgets('iPhone shows IMDb in highlights, posters and details', (
      tester,
    ) async {
      final api = CatalogApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: CatalogHome(api: api, onLogout: () async {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(CatalogHighlights),
          matching: find.text('7,1'),
        ),
        findsOneWidget,
      );
      expect(
        find.ancestor(of: find.text('7,8'), matching: find.byType(ClipRRect)),
        findsWidgets,
      );
      await tester.ensureVisible(find.text('Uma série'));
      await tester.tap(find.text('Uma série'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(TitleDetails),
          matching: find.text('7,1'),
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      debugPrint('NATIVE_IMDB_OK highlights posters details');
    });
    testWidgets(
      'iOS 26 mounts, synchronizes and removes the UIKit tab controller',
      (tester) async {
        const labels = ['Séries', 'Filmes', 'Início', 'Ao vivo', 'Minha lista'];
        expect(await IosCatalogTabs.available(), isTrue);
        final index = ValueNotifier<int>(2);
        addTearDown(index.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              bottomNavigationBar: SizedBox(
                height: 110,
                child: ValueListenableBuilder<int>(
                  valueListenable: index,
                  builder: (_, selected, _) => IosCatalogTabs(
                    index: selected,
                    labels: labels,
                    onSelected: (value) => index.value = value,
                  ),
                ),
              ),
            ),
          ),
        );
        Future<Map<String, dynamic>?> waitForNativeIndex(int? expected) async {
          Map<String, dynamic>? state;
          final untilTime = DateTime.now().add(const Duration(seconds: 12));
          do {
            await tester.pump(const Duration(milliseconds: 100));
            state = await simulatorTestChannel.invokeMapMethod<String, dynamic>(
              'catalogTabs',
            );
            if (state?['index'] == expected) return state;
          } while (DateTime.now().isBefore(untilTime));
          fail('Expected native tab $expected, got $state');
        }

        final initial = await waitForNativeIndex(2);
        expect(initial?['labels'], labels);
        expect(initial?['height'], greaterThan(0));
        index.value = 3;
        await waitForNativeIndex(3);
        await tester.pumpWidget(const SizedBox.shrink());
        await waitForNativeIndex(null);
      },
    );
  }
  testWidgets('Keychain writes, restores and deletes the native session', (
    tester,
  ) async {
    final store = NativeSessionStore();
    try {
      await store.write('a' * 43);
      expect(await store.read(), 'a' * 43);
    } finally {
      await store.write(null);
    }
    expect(await store.read(), isNull);
  });
  for (final source in codecCases) {
    testWidgets(
      '${source.id}: native texture, audio, pause, seek, menus and route cleanup',
      (tester) async {
        final api = BechiApi(store: EmptyStore()),
            player = Player(
              configuration: const PlayerConfiguration(
                bufferSize: 16 * 1024 * 1024,
                logLevel: MPVLogLevel.debug,
              ),
            );
        final errors = <String>[];
        final audioLog = <String>[];
        final audioSub = player.stream.log.listen((event) {
          if (event.prefix.startsWith('ao') || event.prefix.startsWith('ad/')) {
            if (audioLog.length >= 30) audioLog.removeAt(0);
            audioLog.add(
              '${event.prefix}: ${event.text.replaceAll(RegExp(r'https?://\S+'), '[media]').trim()}',
            );
          }
        });
        final sub = player.stream.error.listen(
          (e) => errors.add(e.replaceAll(RegExp(r'https?://\S+'), '[media]')),
        );
        final key = GlobalKey<NativePlayerPageState>();
        final fixtureSession = NativeSourceSession(
          api,
          source,
          onStatus: (_) {},
        );
        if (source.id == 'codec-mp4') {
          fixtureSession.seasons = [
            {
              'season_number': 1,
              'episodes': [
                for (var n = 1; n <= 3; n++)
                  {
                    'id': 'fixture-$n',
                    'episode_number': n,
                    'name': 'Episódio $n',
                    'synopsis': 'Descrição do episódio de teste.',
                    'streams': [
                      {
                        'id': 'fixture-stream-$n',
                        'name': source.name,
                        'source_type': source.sourceType,
                      },
                    ],
                  },
              ],
            },
          ];
        }
        void stage(String name) =>
            debugPrint('NATIVE_TEST_STAGE ${source.id} $name');
        final outcome = <String, dynamic>{
          'source': source.id,
          'passed': false,
          'run_id': diagnosticRunId,
        };
        var playerOwnedByPage = false;
        try {
          final configured = await tester.runAsync(() async {
            await prepareDiagnosticPlayer(player);
            return true;
          });
          expect(
            configured,
            true,
            reason: 'The native test environment must initialize.',
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData.dark(),
              home: Builder(
                builder: (context) => Scaffold(
                  body: FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => NativePlayerPage(
                          key: key,
                          api: api,
                          source: source,
                          player: player,
                          preparedSession: fixtureSession,
                        ),
                      ),
                    ),
                    child: const Text('Abrir teste'),
                  ),
                ),
              ),
            ),
          );
          stage('opening');
          await tester.tap(find.text('Abrir teste'));
          await tester.pump(const Duration(milliseconds: 500));
          playerOwnedByPage = key.currentState != null;
          await until(
            tester,
            () =>
                key.currentState?.error != null ||
                player.state.width == 320 &&
                    key.currentState?.firstFrameMs != null &&
                    player.state.position.inMilliseconds > 200 &&
                    player.state.duration.inSeconds > 3 &&
                    (player.state.audioParams.sampleRate ?? 0) > 0,
          );
          expect(key.currentState!.error, isNull);
          // Pause a decoded frame immediately, before the short fixture can end
          // during orientation or native-property checks. Gesture timing is
          // covered by player_gestures_test. An EOF is never a successful pause.
          stage('pause');
          expect(player.state.playing, isTrue);
          expect(player.state.completed, isFalse);
          await key.currentState!.togglePlayback();
          await until(tester, () => !player.state.playing);
          expect(key.currentState!.userPaused, isTrue);
          expect(player.state.completed, isFalse);
          await until(tester, () {
            final displaySize =
                binding.platformDispatcher.implicitView!.physicalSize;
            return displaySize.width > displaySize.height;
          });
          outcome['player_landscape'] = true;
          expect(player.state.height, 180);
          expect(
            player.state.tracks.audio.where(
              (t) => t.id != 'no' && t.id != 'auto',
            ),
            isNotEmpty,
          );
          stage('native-properties');
          final native = player.platform as NativePlayer;
          expect(await native.getProperty('tls-verify'), 'yes');
          expect(await native.getProperty('hls-bitrate'), 'max');
          // Current mpv versions expose codec names on track-list. The old
          // video-codec property can be absent even while decoding correctly.
          final videoCodec = player.state.tracks.video
              .where((t) => t.id != 'no' && t.id != 'auto')
              .first
              .codec;
          final audioCodec = player.state.tracks.audio
              .where((t) => t.id != 'no' && t.id != 'auto')
              .first
              .codec;
          final expected = expectedCodecs[source.id]!;
          expect(videoCodec, expected.$1);
          expect(audioCodec, expected.$2);
          await tester.runAsync(
            () => key.currentState!.controller.waitUntilFirstFrameRendered
                .timeout(const Duration(seconds: 5)),
          );
          expect(player.state.audioParams.channelCount, greaterThan(0));
          final audioOutputRate = int.tryParse(
            await native.getProperty('audio-out-params/samplerate'),
          );
          expect(audioOutputRate, greaterThan(0));
          final audioOutput = await native.getProperty('current-ao');
          expect(audioOutput, simulatorDecoderOnly ? 'null' : isNot('null'));
          // Native pause and the final queued position event arrive separately.
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 180)),
          );
          await tester.pump();
          final paused = player.state.position;
          expect(paused, greaterThan(Duration.zero));
          expect(paused, lessThan(player.state.duration));
          expect(await native.getProperty('eof-reached'), 'no');
          outcome['paused_at_ms'] = paused.inMilliseconds;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 350)),
          );
          await tester.pump();
          expect(player.state.completed, isFalse);
          expect(
            (player.state.position - paused).inMilliseconds.abs(),
            lessThan(250),
          );
          Future<void> recordTracks(String phase) async {
            final state = key.currentState!;
            final values = {
              'audio': state.audioTracks.length,
              'subtitle': state.subtitleTracks.length,
              'buffering': player.state.buffering,
              'completed': player.state.completed,
              'position_ms': player.state.position.inMilliseconds,
              'duration_ms': player.state.duration.inMilliseconds,
              'native_count': await native.getProperty('track-list/count'),
              'native_eof': await native.getProperty('eof-reached'),
            };
            outcome[phase] = values;
            debugPrint(
              'NATIVE_TEST_TRACKS ${source.id} $phase ${jsonEncode(values)}',
            );
          }

          // Check the same menu before and after seeking so a decoder losing
          // its tracks cannot be confused with a missing or hidden UI button.
          stage('languages-before-seek');
          await recordTracks('before_seek');
          await showControls(tester, key, 'player-languages');
          await tester.tap(find.byKey(const Key('player-languages')));
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.text('Legendas'), findsOneWidget);
          expect(find.text('Desativadas'), findsOneWidget);
          Navigator.of(tester.element(find.text('Legendas'))).pop();
          await tester.pump(const Duration(milliseconds: 400));
          expect(tester.takeException(), isNull);
          outcome['languages_before_seek'] = true;
          stage('seek-forward');
          await key.currentState!.seek(const Duration(seconds: 3));
          await until(
            tester,
            () => player.state.position.inMilliseconds >= 2500,
          );
          await key.currentState!.seek(const Duration(seconds: 1));
          await until(
            tester,
            () => player.state.position.inMilliseconds < 2000,
          );
          await key.currentState!.togglePlayback();
          await until(tester, () => player.state.playing);
          outcome.addAll({
            'video': '320x180',
            'video_codec': videoCodec,
            'audio_codec': audioCodec,
            'audio_sample_rate': player.state.audioParams.sampleRate,
            'audio_output_sample_rate': audioOutputRate,
            'audio_decoded': true,
            'audio_output': audioOutput,
            'system_audio_verified': !simulatorDecoderOnly,
            'pause': true,
            'seek_forward': true,
            'seek_back': true,
            'engine': 'native libmpv',
            'first_frame_ms': key.currentState!.firstFrameMs,
          });
          stage('episode-panel');
          if (source.id == 'codec-mp4') {
            await showControls(tester, key, 'player-episodes');
            await tester.tap(find.byKey(const Key('player-episodes')));
            await until(
              tester,
              () => find
                  .byKey(const Key('episodes-close'))
                  .hitTestable()
                  .evaluate()
                  .isNotEmpty,
              timeout: const Duration(seconds: 5),
            );
            expect(find.byKey(const Key('episode-panel')), findsOneWidget);
            expect(find.text('Temporada 1'), findsOneWidget);
            expect(player.state.playing, isTrue);
            expect(await tester.binding.handlePopRoute(), isTrue);
            await until(
              tester,
              () => find.byKey(const Key('episode-panel')).evaluate().isEmpty,
              timeout: const Duration(seconds: 5),
            );
            expect(key.currentState, isNotNull);
            expect(find.byKey(const Key('episode-panel')), findsNothing);
            expect(key.currentState!.controls, isTrue);
            // A single tap pauses now. Wait for the normal auto-hide before
            // exercising the hidden-controls swipe, away from the fixture end.
            await key.currentState!.seek(Duration.zero);
            await player.play();
            key.currentState!.scheduleHide();
            await until(tester, () => !key.currentState!.controls);
            await key.currentState!.seek(Duration.zero);
            await until(
              tester,
              () => player.state.position < const Duration(seconds: 1),
            );
            final size =
                tester.view.physicalSize / tester.view.devicePixelRatio;
            final before = player.state.position;
            await tester.flingFrom(
              Offset(size.width * .5, size.height * .85),
              Offset(0, -size.height * .7),
              1000,
            );
            await until(
              tester,
              () => find
                  .byKey(const Key('episodes-close'))
                  .hitTestable()
                  .evaluate()
                  .isNotEmpty,
              timeout: const Duration(seconds: 5),
            );
            expect(find.byKey(const Key('episode-panel')), findsOneWidget);
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 350)),
            );
            await tester.pump();
            expect(player.state.position, greaterThan(before));
            await tester.tap(find.byKey(const Key('episodes-close')));
            await until(
              tester,
              () => find.byKey(const Key('episode-panel')).evaluate().isEmpty,
              timeout: const Duration(seconds: 5),
            );
            expect(find.byKey(const Key('episode-panel')), findsNothing);
            expect(key.currentState!.controls, isFalse);
            outcome['episodes_button_swipe_back_and_video_clock'] = true;
            // The fixture lasts six seconds. Reconnect away from its ending.
            await key.currentState!.seek(const Duration(seconds: 1));
            await until(
              tester,
              () => player.state.position.inMilliseconds < 2000,
            );
            final resumePoint = player.state.position;
            final recovery = key.currentState!.recover(
              const ApiFailure('NETWORK', 'Synthetic connection loss'),
            );
            await until(
              tester,
              () =>
                  key.currentState!.recovery.attempts == 1 &&
                  !key.currentState!.busy &&
                  player.state.width == 320 &&
                  (player.state.audioParams.sampleRate ?? 0) > 0 &&
                  player.state.playing &&
                  player.state.position.inMilliseconds >=
                      resumePoint.inMilliseconds - 500,
            );
            expect(await recovery, true);
            expect(key.currentState!.widget.source.id, source.id);
            expect(key.currentState!.recovery.attempts, 1);
            outcome['reconnection_preserves_source_and_position'] = true;
          }
          // These samples end after 8–20 seconds. Hold the selected frame while
          // opening the sheet so EOS and the normal auto-hide cannot race taps.
          stage('show-languages');
          if (player.state.playing) {
            await key.currentState!.togglePlayback();
          }
          await until(tester, () => !player.state.playing);
          await tester.pump(const Duration(milliseconds: 400));
          await recordTracks('after_seek');
          await showControls(tester, key, 'player-languages');
          stage('languages');
          await tester.tap(find.byKey(const Key('player-languages')));
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.text('Legendas'), findsOneWidget);
          expect(find.text('Desativadas'), findsOneWidget);
          outcome['languages_after_seek'] = true;
          if (source.id == 'codec-hevc') {
            await key.currentState!.togglePlayback();
            await until(tester, () => player.state.playing);
            final audio = player.state.tracks.audio
                .where((t) => t.language == 'por')
                .first;
            stage('select-audio');
            await player.setAudioTrack(audio);
            expect(player.state.track.audio.id, audio.id);
            final subtitle = player.state.tracks.subtitle
                .where((t) => t.language == 'por')
                .first;
            stage('select-subtitles');
            await selectNativeSubtitle(player, subtitle);
            await until(
              tester,
              () => player.state.subtitle.any(
                (v) => v.contains('Teste de legenda'),
              ),
            );
            await key.currentState!.seek(const Duration(seconds: 9));
            await until(
              tester,
              () => player.state.subtitle.any(
                (v) => v.contains('A legenda continuou'),
              ),
            );
            await key.currentState!.seek(const Duration(seconds: 1));
            await until(
              tester,
              () => player.state.subtitle.any(
                (v) => v.contains('Teste de legenda'),
              ),
            );
            await selectNativeSubtitle(player, SubtitleTrack.no());
            await until(
              tester,
              () => player.state.subtitle.every((v) => v.isEmpty),
            );
            outcome['subtitle_select_seek_disable'] = true;
          }
          stage('close-languages');
          Navigator.of(tester.element(find.text('Legendas'))).pop();
          await tester.pump(const Duration(milliseconds: 400));
          expect(tester.takeException(), isNull);
          expect(errors, isEmpty);
          outcome['menus'] = true;
          await showControls(tester, key, 'player-back');
          stage('leave');
          await tester.tap(find.byKey(const Key('player-back')));
          await until(tester, () => key.currentState == null);
          await tester.pumpAndSettle();
          expect(find.text('Abrir teste'), findsOneWidget);
          await until(tester, () {
            final displaySize =
                binding.platformDispatcher.implicitView!.physicalSize;
            return displaySize.height > displaySize.width;
          });
          outcome['catalog_portrait'] = true;
          outcome['passed'] = true;
        } finally {
          if (outcome['passed'] != true) {
            outcome.addAll({
              'error': key.currentState?.error ?? 'Native codec check failed.',
              'width': player.state.width,
              'clock_ms': player.state.position.inMilliseconds,
              'audio_sample_rate': player.state.audioParams.sampleRate,
              'engine_errors': errors,
              'audio_log': audioLog,
              'subtitle_text': player.state.subtitle,
              'subtitle_track': player.state.track.subtitle.id,
            });
          }
          await sub.cancel();
          await audioSub.cancel();
          // Remove every route even after an assertion so a previous decoder
          // cannot keep rendering or hold audio resources in the next test.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          if (!playerOwnedByPage) {
            await fixtureSession.close();
            await player.dispose();
          }
          api.dispose();
          binding.reportData ??= {};
          binding.reportData![source.id] = outcome;
          debugPrint('NATIVE_CODEC_RESULT ${jsonEncode(outcome)}');
          if (source.id == codecCases.last.id) {
            final passed = codecCases
                .where(
                  (s) => (binding.reportData?[s.id] as Map?)?['passed'] == true,
                )
                .length;
            await tester.pumpWidget(
              MaterialApp(
                theme: ThemeData.dark(),
                home: Scaffold(
                  body: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            passed == codecCases.length
                                ? Icons.check_circle
                                : Icons.info,
                            color: passed == codecCases.length
                                ? Colors.greenAccent
                                : Colors.orangeAccent,
                            size: 64,
                          ),
                          const SizedBox(height: 20),
                          const Text(
                            'Testes concluídos',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '$passed de ${codecCases.length} formatos aprovados',
                            style: const TextStyle(fontSize: 20),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'A rodada terminou. Esta tela permanece aberta para você conferir o resultado.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
          }
        }
      },
    );
  }
}

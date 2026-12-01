import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/player_view.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'native_player_test.dart'
    show
        until,
        simulatorDecoderOnly,
        simulatorTestChannel,
        prepareDiagnosticPlayer;

/// Passed to the simulator process at runtime, never compiled into an IPA.
class TemporaryStore implements SessionStore {
  @override
  Future<String?> read() async {
    final token = Platform.environment['BECHI_QA_TOKEN'];
    if (token != null) return token;
    if (Platform.isAndroid) {
      // An own temporary QA identity is provisioned only into the debug app's
      // private cache at runtime and removed after the physical test.
      final fixture = File(
        '${Directory.systemTemp.path}/bechi-native-qa-session',
      );
      if (await fixture.exists()) {
        final value = (await fixture.readAsString()).trim();
        if (RegExp(r'^[A-Za-z0-9_-]{40,100}$').hasMatch(value)) return value;
      }
      return NativeSessionStore().read();
    }
    if (!Platform.isIOS) return null;
    final context = await simulatorTestChannel.invokeMapMethod<String, dynamic>(
      'context',
    );
    final nativeToken = context?['qa_session'];
    return nativeToken is String && nativeToken.isNotEmpty ? nativeToken : null;
  }

  @override
  Future<void> write(String? value) async {}
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  const requested = String.fromEnvironment('BECHI_PROVIDER_CASES');
  final wanted = requested.isEmpty ? <String>{} : requested.split('|').toSet();
  const cases = [
    ...sourceCases,
    SourceCase(
      'rede-live-sportv-embed',
      'Embed Canais',
      'SporTV',
      'live',
      liveId: 'rede-canais-sportv',
    ),
    SourceCase(
      'rede-live-premiere-embed',
      'Embed Canais',
      'Premiere',
      'live',
      liveId: 'rede-canais-premiereclubes',
    ),
    SourceCase(
      'rede-live-premiere-alternative',
      'RedeCanais TV · Alternativo',
      'Premiere',
      'live',
      liveId: 'rede-canais-rtv-68-3',
    ),
  ];
  if (wanted.any((id) => !cases.any((source) => source.id == id))) {
    throw StateError('Unknown native provider diagnostic case.');
  }
  final selectedCases = cases
      .where((source) => wanted.isEmpty || wanted.contains(source.id))
      .toList();
  for (final source in selectedCases) {
    testWidgets(
      '${source.id}: real provider and native playback',
      (tester) async {
        final api = BechiApi(store: TemporaryStore());
        final player = Player();
        final key = GlobalKey<NativePlayerPageState>();
        var playerOwnedByPage = false;
        var outcome = <String, dynamic>{
          'source': source.id,
          'passed': false,
          'stage': 'prepare',
        };
        final nativeErrors = <String>[];
        final logSubscription = player.stream.log.listen((event) {
          if (!['error', 'fatal'].contains(event.level)) return;
          if (nativeErrors.length >= 16) nativeErrors.removeAt(0);
          nativeErrors.add(
            '${event.prefix}: ${event.text}'
                .replaceAll(RegExp(r'https?://\S+'), '[media]')
                .replaceAllMapped(
                  RegExp(
                    r'([?&](?:sig|token|exp)=)[A-Za-z0-9_~%+/.=-]+',
                    caseSensitive: false,
                  ),
                  (match) => '${match[1]}[redacted]',
                )
                .trim(),
          );
        });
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
          expect(
            await tester.runAsync(api.restore),
            true,
            reason: 'The normal temporary QA session must be active.',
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
                        ),
                      ),
                    ),
                    child: const Text('Abrir fonte'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Abrir fonte'));
          await tester.pump();
          playerOwnedByPage = key.currentState != null;
          await until(
            tester,
            () =>
                key.currentState?.error != null ||
                (key.currentState?.firstFrameMs != null &&
                    key.currentState!.player.state.playing),
            timeout: const Duration(minutes: 4),
          );
          final state = key.currentState!;
          expect(
            state.error,
            isNull,
            reason: 'The requested source must open.',
          );
          expect(state.playback!.sourceType, source.sourceType);
          expect(state.player, same(player));
          expect(player.platform, isA<NativePlayer>());
          expect(player.state.width, greaterThan(0));
          expect(player.state.height, greaterThan(0));
          expect(
            player.state.tracks.audio.where(
              (v) => v.id != 'auto' && v.id != 'no',
            ),
            isNotEmpty,
          );
          await until(
            tester,
            () => (player.state.audioParams.sampleRate ?? 0) > 0,
          );
          final native = player.platform as NativePlayer;
          final audioOutput = await native.getProperty('current-ao');
          await tester.runAsync(() async {
            for (final key in ['ffmpeg-version', 'mpv-version']) {
              try {
                outcome[key.replaceAll('-', '_')] = await native
                    .getProperty(key)
                    .timeout(const Duration(seconds: 2));
              } catch (_) {
                outcome[key.replaceAll('-', '_')] = 'unavailable';
              }
            }
          });
          expect(audioOutput, simulatorDecoderOnly ? 'null' : isNot('null'));
          outcome.addAll({
            'engine': 'native libmpv',
            'first_frame_ms': state.firstFrameMs,
            'width': player.state.width,
            'height': player.state.height,
            'audio_tracks': player.state.tracks.audio.length,
            'audio_decoded': true,
            'audio_sample_rate': player.state.audioParams.sampleRate,
            'audio_output': audioOutput,
            'system_audio_verified': !simulatorDecoderOnly,
            'stage': 'steady',
          });
          final first = player.state.position;
          final steadyClock = Stopwatch()..start();
          final samples = <Map<String, dynamic>>[];
          for (var i = 0; i < 4; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(seconds: 3)),
            );
            await tester.pump();
            samples.add({
              'elapsed_ms': steadyClock.elapsedMilliseconds,
              'position_ms': player.state.position.inMilliseconds,
              'buffering': player.state.buffering,
              'playing': player.state.playing,
              'native_position': await tester.runAsync(
                () => native
                    .getProperty('time-pos')
                    .timeout(const Duration(seconds: 2)),
              ),
            });
          }
          outcome['steady_samples'] = samples;
          outcome['steady_progress_ms'] =
              (player.state.position - first).inMilliseconds;
          if (source.id == 'rede-live-premiere-alternative') {
            for (var i = 0; i < 3; i++) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(seconds: 12)),
              );
              await tester.pump();
              samples.add({
                'elapsed_ms': steadyClock.elapsedMilliseconds,
                'position_ms': player.state.position.inMilliseconds,
                'buffering': player.state.buffering,
                'playing': player.state.playing,
              });
            }
          }
          expect(state.error, isNull);
          expect(
            (outcome['steady_progress_ms'] as int) ~/ 1000,
            greaterThanOrEqualTo(9),
          );
          await player.pause();
          final paused = player.state.position;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 500)),
          );
          expect(
            (player.state.position - paused).inMilliseconds.abs(),
            lessThan(300),
          );
          await player.play();
          outcome['stage'] = 'seek';
          if (!source.isLive) {
            await state.seek(const Duration(seconds: 30));
            await until(tester, () => player.state.position.inSeconds >= 28);
            await state.seek(const Duration(seconds: 10));
            await until(
              tester,
              () =>
                  player.state.position.inSeconds >= 8 &&
                  player.state.position.inSeconds < 18,
            );
            await state.session.saveProgress();
          }
          outcome['stage'] = 'menus';
          for (final menu in <String, Future<void> Function()>{
            if (!source.isLive) 'Áudio e legendas': state.chooseLanguages,
            if (source.isLive && state.liveFeeds.length > 1)
              'Fonte da transmissão': state.chooseLiveFeed,
            if (state.playback!.variants.isNotEmpty)
              'Qualidade': state.chooseQuality,
            if (state.session.seasons.isNotEmpty)
              'Episódios': state.chooseEpisode,
          }.entries) {
            final showing = menu.value();
            await until(
              tester,
              () => find.text(menu.key).evaluate().isNotEmpty,
            );
            expect(tester.takeException(), isNull);
            Navigator.of(tester.element(find.text(menu.key).first)).pop();
            await tester.pump(const Duration(milliseconds: 400));
            await showing;
          }
          final next = state.playback!.metadata['next_stream_id'];
          if (next is String) {
            outcome['stage'] = 'next_episode';
            await tester.runAsync(state.openNext);
            await until(
              tester,
              () => state.error != null || state.firstFrameMs != null,
              timeout: const Duration(minutes: 4),
            );
            expect(state.error, isNull);
            expect(state.session.activeStreamId, next);
            expect(player.state.playing, true);
            outcome['next_episode_ms'] = state.firstFrameMs;
          }
          outcome.addAll({
            'passed': true,
            'stage': 'complete',
            'pause_resume': true,
            'seek': !source.isLive,
            'menus': true,
          });
        } catch (_) {
          // No media URLs, cookies, tokens or browser state in public diagnostics.
          outcome['error'] =
              key.currentState?.error?.replaceAll(
                RegExp(r'https?://\S+'),
                '[media]',
              ) ??
              'Native provider flow failed or timed out.';
          outcome['status'] = key.currentState?.status;
          outcome['needs_human_verification'] =
              key.currentState?.status.contains(
                'Confirmação humana necessária',
              ) ==
              true;
          rethrow;
        } finally {
          final state = key.currentState;
          if (state != null) {
            final leaving = state.leave();
            await until(
              tester,
              () => key.currentState == null,
              timeout: const Duration(seconds: 15),
            );
            await leaving;
            await tester.pumpAndSettle();
            await state.session.close();
          }
          if (!playerOwnedByPage) await player.dispose();
          api.dispose();
          await logSubscription.cancel();
          outcome['native_errors'] = nativeErrors;
          binding.reportData ??= {};
          binding.reportData![source.id] = outcome;
          // The integration runner emits this structured, non-sensitive summary.
          debugPrint('NATIVE_PROVIDER_RESULT ${jsonEncode(outcome)}');
        }
      },
      timeout: const Timeout(Duration(minutes: 10)),
    );
  }
}

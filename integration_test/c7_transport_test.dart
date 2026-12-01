import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/player_view.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'native_player_test.dart' show until, prepareDiagnosticPlayer;

/// Only the catalog metadata is a fixture (checked against the published API).
/// WebKit, source requests, range reads, the native decoder and player UI are real.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  testWidgets(
    'Berlim C7: cold provider transport in the native player',
    (tester) async {
      const titleId = '40fbc9ee-a128-40cd-8838-b7214c395700';
      const streamId = '40fbc9ee-a128-40cd-8838-b7214c395701';
      final api = BechiApi(
        transport: (method, path, body, scope) async {
          if (path == 'titles/berlim') {
            return {
              'data': {'id': titleId, 'kind': 'series'},
            };
          }
          if (path == 'titles/$titleId/seasons') {
            return {
              'data': [
                {
                  'season_number': 1,
                  'episodes': [
                    {
                      'id': 'episode-1',
                      'episode_number': 1,
                      'name': 'Episódio 1',
                      'streams': [
                        {
                          'id': streamId,
                          'name': 'C7 · Dublado',
                          'source_type': 'hosted_video',
                          'available': true,
                        },
                      ],
                    },
                  ],
                },
              ],
            };
          }
          if (path.startsWith('playback/')) {
            return {
              'data': {
                'url': 'https://abyssplayer.com/iwBlab3Rj',
                'title_name': 'Berlim',
                'episode_number': 1,
                'season_number': 1,
              },
            };
          }
          if (path.startsWith('me/')) return {'data': {}};
          throw StateError('Unexpected catalog operation.');
        },
      );
      final player = Player();
      final key = GlobalKey<NativePlayerPageState>();
      final outcome = <String, dynamic>{
        'source': 'c7',
        'scope': 'real provider transport with catalog metadata fixture',
        'passed': false,
        'stage': 'prepare',
      };
      var owned = false;
      try {
        await tester.runAsync(() => prepareDiagnosticPlayer(player));
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => NativePlayerPage(
                        key: key,
                        api: api,
                        source: sourceCases.firstWhere((s) => s.id == 'c7'),
                        player: player,
                      ),
                    ),
                  ),
                  child: const Text('Abrir C7'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Abrir C7'));
        await tester.pump();
        owned = key.currentState != null;
        await until(
          tester,
          () =>
              key.currentState?.error != null ||
              key.currentState?.firstFrameMs != null,
          timeout: const Duration(minutes: 4),
        );
        final state = key.currentState!;
        expect(state.error, isNull);
        expect(player.state.playing, true);
        expect(player.state.width, greaterThan(0));
        await until(
          tester,
          () => (player.state.audioParams.sampleRate ?? 0) > 0,
        );
        outcome.addAll({
          'first_frame_ms': state.firstFrameMs,
          'width': player.state.width,
          'height': player.state.height,
          'audio_decoded': true,
        });
        final initial = player.state.position;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 12)),
        );
        await tester.pump();
        expect(
          (player.state.position - initial).inSeconds,
          greaterThanOrEqualTo(9),
        );
        expect(state.error, isNull);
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
        await state.seek(const Duration(seconds: 30));
        await until(tester, () => player.state.position.inSeconds >= 28);
        await state.seek(const Duration(seconds: 10));
        await until(
          tester,
          () =>
              player.state.position.inSeconds >= 9 &&
              player.state.position.inSeconds < 20,
        );
        expect(state.error, isNull);
        outcome.addAll({
          'passed': true,
          'stage': 'complete',
          'pause_resume': true,
          'seek': true,
        });
      } catch (error) {
        outcome['error'] = (key.currentState?.error ?? error.toString())
            .replaceAll(RegExp(r'https?://\S+'), '[media]');
        rethrow;
      } finally {
        final state = key.currentState;
        if (state != null) {
          final leaving = state.leave();
          await until(tester, () => key.currentState == null);
          await leaving;
          await tester.pumpAndSettle();
          await state.session.close();
        }
        if (!owned) await player.dispose();
        api.dispose();
        debugPrint('NATIVE_PROVIDER_RESULT ${jsonEncode(outcome)}');
      }
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}

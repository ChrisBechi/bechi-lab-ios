import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/catalog.dart';
import 'package:bechi_player_prototype/channel_preview.dart';
import 'package:bechi_player_prototype/player_view.dart';
import 'package:bechi_player_prototype/source_case.dart' show jsonMap, jsonRows;
import 'native_player_test.dart' show until, prepareDiagnosticPlayer;
import 'provider_flow_test.dart' show TemporaryStore;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  for (final family in ['sportv', 'premiere']) {
    testWidgets(
      '$family: guide preview, source selection and full player',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final api = BechiApi(store: TemporaryStore());
        final allocated = <Player>[];
        final owned = <Player>{};
        var cursor = 0;
        final checks = <Map<String, dynamic>>[];
        final outcome = <String, dynamic>{
          'source': 'preview-$family',
          'passed': false,
          'checks': checks,
        };
        try {
          expect(await tester.runAsync(api.restore), true);
          final data = jsonMap(
            await tester.runAsync(
              () => api.request('live/catalog?source_options=1'),
            ),
          );
          final embed = family == 'sportv'
              ? 'rede-canais-sportv'
              : 'rede-canais-premiereclubes';
          final alternative = family == 'sportv'
              ? 'rede-canais-rtv-229-2'
              : 'rede-canais-rtv-68-3';
          final frame = family == 'sportv'
              ? 'rede-canais-rtv-229-1'
              : 'rede-canais-rtv-68-2';
          final dns = family == 'sportv'
              ? 'rede-canais-rtv-229-3'
              : 'rede-canais-rtv-68-1';
          final sources = [
            for (final id in [embed, frame, dns, alternative])
              jsonRows(data['channels']).singleWhere((c) => c['id'] == id),
          ];
          await tester.runAsync(() async {
            for (var i = 0; i < 6; i++) {
              final player = Player(
                configuration: const PlayerConfiguration(
                  bufferSize: 8 * 1024 * 1024,
                ),
              );
              allocated.add(player);
              await prepareDiagnosticPlayer(player);
            }
          });
          Player next() {
            final player = allocated[cursor++];
            owned.add(player);
            return player;
          }

          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData.dark(),
              home: ChannelGuide(
                api: api,
                name: family,
                sources: sources,
                guides: const {},
                previewPlayerFactory: next,
                fullscreenPlayerFactory: next,
              ),
            ),
          );
          ChannelPreviewState preview() =>
              tester.state<ChannelPreviewState>(find.byType(ChannelPreview));
          Future<void> verifyPreview(String id, {String? expectedError}) async {
            final clock = Stopwatch()..start();
            await until(
              tester,
              () =>
                  preview().error != null ||
                  ((preview().player.state.width ?? 0) > 0 &&
                      preview().player.state.position.inMilliseconds > 0),
              timeout: const Duration(seconds: 90),
            );
            final state = preview();
            expect(state.widget.source.liveId, id);
            if (expectedError != null) {
              expect(
                state.error,
                isA<ApiFailure>().having((e) => e.code, 'code', expectedError),
              );
              // The async resolver can update State between Flutter frames.
              await tester.pump();
              expect(
                find.text((state.error as ApiFailure).message),
                findsOneWidget,
              );
              checks.add({
                'id': id,
                'expected_error': expectedError,
                'message_visible': true,
              });
              return;
            }
            expect(state.error, isNull);
            await until(
              tester,
              () => (state.player.state.audioParams.sampleRate ?? 0) > 0,
            );
            await tester.runAsync(
              () => state.controller.waitUntilFirstFrameRendered.timeout(
                const Duration(seconds: 15),
              ),
            );
            final first = state.player.state.position;
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(seconds: 9)),
            );
            await tester.pump();
            expect(state.error, isNull);
            final startupProgress =
                (state.player.state.position - first).inMilliseconds;
            // Preserve a slow startup sample, then check whether the same feed
            // recovers without a retry or a provider substitution.
            if (startupProgress < 6000) {
              final settled = state.player.state.position;
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(seconds: 24)),
              );
              await tester.pump();
              expect(state.error, isNull);
              final progress =
                  (state.player.state.position - settled).inMilliseconds;
              checks.add({
                'id': id,
                'startup_progress_ms_in_9s': startupProgress,
                'recovery_progress_ms_in_24s': progress,
              });
              expect(progress, greaterThanOrEqualTo(18000));
            }
            checks.add({
              'id': id,
              'preview': true,
              'width': state.player.state.width,
              'height': state.player.state.height,
              'audio_decoded': true,
              'elapsed_ms': clock.elapsedMilliseconds,
            });
          }

          Future<void> select(String id) async {
            final dropdown = find.byType(DropdownButton<int>);
            await tester.ensureVisible(dropdown);
            await tester.tap(dropdown);
            await tester.pump(const Duration(milliseconds: 400));
            final label = channelSourceLabel(
              sources.singleWhere((s) => s['id'] == id),
            );
            await tester.tap(find.text(label).last);
            await tester.pump(const Duration(milliseconds: 400));
          }

          await verifyPreview(embed);
          await select(frame);
          await verifyPreview(frame, expectedError: 'LIVE_PLAYER_REQUIRED');
          await select(dns);
          await verifyPreview(dns, expectedError: 'LIVE_DNS');
          await select(alternative);
          await verifyPreview(alternative);
          await tester.ensureVisible(find.byType(ChannelPreview));
          await tester.tap(
            find.bySemanticsLabel('Abrir transmissão em tela cheia'),
          );
          await tester.pump(const Duration(milliseconds: 400));
          await until(
            tester,
            () => find.byType(NativePlayerPage).evaluate().isNotEmpty,
          );
          final full = tester.state<NativePlayerPageState>(
            find.byType(NativePlayerPage),
          );
          await until(
            tester,
            () => full.error != null || full.firstFrameMs != null,
            timeout: const Duration(seconds: 90),
          );
          expect(full.error, isNull);
          expect(full.selectedFeed.id, alternative);
          final menu = full.chooseLiveFeed();
          await until(
            tester,
            () => find.text('Fonte da transmissão').evaluate().isNotEmpty,
          );
          await tester.tap(find.text(channelSourceLabel(sources.first)).last);
          await tester.pump(const Duration(milliseconds: 400));
          await tester.runAsync(() => menu);
          await until(
            tester,
            () => full.error != null || full.firstFrameMs != null,
            timeout: const Duration(seconds: 90),
          );
          expect(full.error, isNull);
          expect(full.selectedFeed.id, embed);
          expect(full.player.state.width, 1920);
          outcome.addAll({
            'passed': true,
            'fullscreen_source_selection': true,
            'source_preserved': true,
          });
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          for (final player in allocated.where((p) => !owned.contains(p))) {
            await tester.runAsync(player.dispose);
          }
          api.dispose();
          semantics.dispose();
          debugPrint('NATIVE_PROVIDER_RESULT ${jsonEncode(outcome)}');
          binding.reportData = {
            ...?binding.reportData,
            'preview-$family': outcome,
          };
        }
      },
      timeout: const Timeout(Duration(minutes: 8)),
    );
  }
}

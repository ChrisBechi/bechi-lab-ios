import 'package:bechi_player_prototype/player_controls.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'package:bechi_player_prototype/live_presentation.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'native_source_test.dart' show MemorySessionStore;

void main() {
  testWidgets('one live source hides both preview and player selectors', (
    tester,
  ) async {
    for (final count in [1, 2]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                LivePlayerActions(
                  sourceLabel: 'Fonte principal',
                  sourceCount: count,
                  playing: true,
                  onSource: () {},
                  onPlay: () {},
                  onRefresh: () {},
                ),
                Expanded(
                  child: LiveChannelOverview(
                    name: 'Canal',
                    preview: const SizedBox(height: 120),
                    sources: const Text('Seletor da prévia'),
                    sourceCount: count,
                    programs: const [],
                    onWatch: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(
        find.byKey(const Key('live-source')),
        count == 1 ? findsNothing : findsOneWidget,
      );
      expect(
        find.text('Seletor da prévia'),
        count == 1 ? findsNothing : findsOneWidget,
      );
      expect(find.byKey(const Key('play-pause')), findsOneWidget);
      expect(find.byKey(const Key('live-watch')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets(
    'TV controls fit a compact landscape screen and show remaining time',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(568, 320));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var options = false, playing = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                PlayerHeading(
                  title: 'Jane, a Virgem',
                  episode: 'T1 · E1 · Capítulo 1',
                  onBack: () {},
                  onRestart: () {},
                  onNext: () {},
                  onOptions: () => options = true,
                ),
                const Spacer(),
                PlayerTimeline(
                  playing: true,
                  live: false,
                  position: const Duration(minutes: 10),
                  duration: const Duration(hours: 1, minutes: 25),
                  onPlay: () => playing = false,
                  onDrag: (_) {},
                  onSeekEnd: (_) {},
                  onSeekStart: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('1:15:00'), findsOneWidget);
      expect(
        tester.getCenter(find.text('Jane, a Virgem')).dx,
        greaterThan(tester.getCenter(find.text('Opções')).dx),
      );
      await tester.tap(find.text('Opções'));
      await tester.tap(find.byKey(const Key('play-pause')));
      expect(options, isTrue);
      expect(playing, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'magnet displays useful peers, signal and reserve without inventing counts',
    (tester) async {
      Future<void> render(Map<String, dynamic>? status) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TorrentSignal(status: status)),
        ),
      );
      await render({
        'peers': 18,
        'completePeers': 2,
        'usefulPeers': 3,
        'transmission': {'level': 3},
        'buffering': {'requiredBytes': 8, 'receivedBytes': 2},
      });
      expect(find.text('3 peers disponíveis'), findsOneWidget);
      expect(find.text('Boa'), findsOneWidget);
      expect(find.textContaining('25%'), findsOneWidget);
      await render({'completePeers': 0});
      expect(find.text('Buscando fontes…'), findsOneWidget);
      await render(null);
      expect(find.text('— peers disponíveis'), findsOneWidget);
      expect(find.text('Atualizando…'), findsOneWidget);
    },
  );
  test(
    'selected live provider and server index reach the native resolver even after a failed source',
    () async {
      final calls = <Map<String, dynamic>>[];
      final api = BechiApi(
        store: MemorySessionStore(),
        transport: (method, path, body, scope) async {
          expect(path, 'live/resolve');
          calls.add(body!);
          return {
            'data': calls.length == 1
                ? {'mode': 'iframe'}
                : {
                    'url': '$bechiOrigin/api/v1/live/media.m3u8',
                    'name': 'SporTV',
                  },
          };
        },
      );
      final session = NativeSourceSession(
        api,
        const SourceCase('live', 'SporTV', 'SporTV', 'live', liveId: 'first'),
        onStatus: (_) {},
      );
      try {
        await expectLater(session.open(), throwsA(isA<ApiFailure>()));
        final result = await session.open(
          feed: (id: 'alternate', index: 1, label: 'Alternativa'),
          refresh: true,
        );
        expect(result.isLive, isTrue);
        expect(calls.last, {
          'kind': 'channel',
          'id': 'alternate',
          'source_index': 1,
          'relay': true,
          'refresh': true,
        });
      } finally {
        await session.close();
        api.dispose();
      }
    },
  );
  testWidgets(
    'signal bars use the measured level and retain a readable label',
    (tester) async {
      const colors = [
        Color(0xff9caebe),
        Color(0xffff6b72),
        Color(0xffffbd59),
        Color(0xff9edf75),
        Color(0xff45d6a2),
      ];
      const labels = [
        'Buscando fontes…',
        'Péssimo',
        'Ruim',
        'Boa',
        'Excelente',
      ];
      for (var level = 0; level <= 4; level++) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TorrentSignal(
                status: {
                  'usefulPeers': level == 0 ? 0 : 4,
                  'transmission': {'level': level},
                },
                showBuffer: false,
              ),
            ),
          ),
        );
        expect(find.text(labels[level]), findsOneWidget);
        for (var bar = 1; bar <= 4; bar++) {
          final widget = tester.widget<Container>(
            find.byKey(ValueKey('torrent-signal-bar-$bar')),
          );
          expect(widget.color, bar <= level ? colors[level] : Colors.white24);
        }
        expect(
          tester.widget<Text>(find.text(labels[level])).style?.color,
          colors[level],
        );
        expect(find.byType(LinearProgressIndicator), findsNothing);
      }
    },
  );
  test('live header uses the current and next shows', () {
    expect(
      liveProgramLine([
        {
          'title': 'Jogo',
          'start': '2026-01-01T10:00Z',
          'end': '2026-01-01T11:00Z',
        },
        {'title': 'Resumo', 'start': '2026-01-01T11:00Z'},
      ], DateTime.utc(2026, 1, 1, 10, 30)),
      'Agora: Jogo • A seguir: Resumo',
    );
  });
}

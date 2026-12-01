import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/catalog.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'package:bechi_player_prototype/torrent_preparation.dart';

class TorrentApi extends BechiApi {
  TorrentApi({this.series = false});
  final bool series;
  bool prepared = false;
  final calls = <String>[];
  Map<String, dynamic>? creation, selection;
  Map<String, dynamic> get title => {
    'id': 'title',
    'slug': 'torrent',
    'name': 'Filme de teste',
    'kind': series ? 'series' : 'movie',
    'source_options': [
      {'id': 'option', 'label': '1080p · MKV', 'available': true},
    ],
  };
  @override
  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    CancelScope? scope,
  }) async {
    calls.add('$method $path');
    if (path == 'titles/torrent') return title;
    if (path == 'titles/title/seasons') {
      return [
        {
          'season_number': 1,
          'episodes': [
            for (var i = 1; i <= 2; i++)
              {
                'id': 'ep$i',
                'name': 'Episódio $i',
                'episode_number': i,
                'position_ms': i * 1000,
                'online_source': {'stream_id': 'stream$i'},
                'streams': [],
              },
          ],
        },
      ];
    }
    if (path.startsWith('me/')) return [];
    if (path.endsWith('/torrent-session')) {
      creation = body;
      return {'id': 'session', if (series) 'preferredFileIndex': 2};
    }
    if (path.endsWith('/selection')) {
      selection = body;
      return {};
    }
    if (method == 'DELETE' || path.endsWith('/heartbeat')) return {};
    if (path.endsWith('/playback')) {
      return {'url': '$bechiOrigin/api/v1/torrent/sessions/session/file'};
    }
    if (path == 'torrent/sessions/session') {
      return {
        'state': prepared
            ? 'READY'
            : selection == null
            ? 'FILE_REQUIRED'
            : 'BUFFERING',
        'fileIndex': selection?['fileIndex'],
        'completePeers': prepared ? 2 : 0,
        'usefulPeers': prepared ? 2 : 0,
        'files': [
          {'index': 0, 'bytes': 900000},
          {'index': 2, 'bytes': 100000},
        ],
        'buffering': {'requiredBytes': 100, 'receivedBytes': 20},
      };
    }
    throw StateError('Unexpected: $method $path');
  }
}

void main() {
  testWidgets(
    'movie prepares on details, shows real peers and disables Watch until ready',
    (tester) async {
      final api = TorrentApi();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: TitleDetails(api: api, summary: api.title),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      await tester.ensureVisible(find.text('Assistir'));
      await tester.pump();
      expect(api.creation?['source_option_id'], 'option');
      expect(find.text('0 peers disponíveis'), findsOneWidget);
      final button = find.widgetWithText(TextButton, 'Assistir');
      expect(tester.widget<TextButton>(button).onPressed, isNull);
      api.prepared = true;
      await tester.pump(const Duration(seconds: 2));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(find.text('2 peers disponíveis'), findsOneWidget);
      expect(find.text('Pronto para assistir'), findsOneWidget);
      expect(tester.widget<TextButton>(button).onPressed, isNotNull);
      expect(
        api.calls.where((v) => v.contains('/torrent-session')),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(api.calls, contains('DELETE torrent/sessions/session'));
    },
  );

  testWidgets(
    'series waits for the episode choice and prepares that episode on details',
    (tester) async {
      final api = TorrentApi(series: true);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: TitleDetails(api: api, summary: api.title),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(api.creation, isNull);
      await tester.ensureVisible(find.text('Mais episódios'));
      await tester.tap(find.text('Mais episódios'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('EP 2 · Episódio 2'));
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(api.creation?['episode_id'], 'ep2');
      expect(api.creation?['position_ms'], 2000);
      expect(api.selection?['fileIndex'], 2); // Not the largest file (index 0).
      await tester.ensureVisible(find.byType(TorrentPreparation));
      await tester.pump();
      expect(find.text('0 peers disponíveis'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(api.calls, contains('DELETE torrent/sessions/session'));
    },
  );

  test(
    'series next episode uses its own history and the authoritative file mapping',
    () async {
      final api = TorrentApi(series: true)..prepared = true;
      final session = NativeSourceSession(
        api,
        const SourceCase(
          'torrent',
          'Online',
          'Série',
          'torrent',
          slug: 'torrent',
        ),
        onStatus: (_) {},
        pollInterval: Duration.zero,
      );
      await session.open();
      expect(api.creation?['episode_id'], 'ep1');
      expect(api.selection?['fileIndex'], 2);
      expect(session.current?.metadata['next_stream_id'], 'stream2');
      session.position = const Duration(minutes: 10);
      await session.open(streamId: 'stream2');
      expect(api.creation?['episode_id'], 'ep2');
      expect(api.creation?['position_ms'], 2000);
      expect(session.current?.metadata['episode_id'], 'ep2');
      await session.close();
    },
  );
}

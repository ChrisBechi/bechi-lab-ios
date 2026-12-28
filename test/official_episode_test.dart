import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'package:bechi_player_prototype/official_episode_view.dart';
import 'package:bechi_player_prototype/server_connection.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'native_source_test.dart'
    show MemorySessionStore, seasonsFor, streamId, nextId;

const source = SourceCase(
  'rede',
  'Rede Canais · Full HD 1080p',
  'Berço de Ouro',
  'hosted_video',
  slug: 'berco-de-ouro-2025',
  episode: 2,
);
const title = 'e861115c-230c-45fd-beca-f847e220c5cd';
const full = {
  'source_type': 'hosted_video',
  'kind': 'main',
  'name': 'Rede Canais · Full HD 1080p',
};
final alternate = {
  ...full,
  'name': 'SuperFlix · Servidor Alternativo',
  'superflix_browser': true,
};
const item = <String, dynamic>{
  'title_id': title,
  'episode_id': 'episode',
  'season_number': 1,
  'episode_number': 2,
  'stream': full,
  'network_id': 'lease',
  'url': '/api/v1/web-video/fixture?sig=test',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets(
    'iPhone frame receives just the episode and releases on exit',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(568, 320));
      final messenger = tester.binding.defaultBinaryMessenger;
      final created = <int>[], disposed = <int>[], actions = <String>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') {
          expect(
            call.arguments['viewType'],
            'app.bechiflix.native/official-episode',
          );
          final bytes = call.arguments['params'] as Uint8List;
          created.add(
            const StandardMessageCodec().decodeMessage(
                  ByteData.sublistView(bytes),
                )
                as int,
          );
        } else if (call.method == 'dispose') {
          disposed.add(
            call.arguments is int
                ? call.arguments as int
                : call.arguments['id'] as int,
          );
        }
        return null;
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
        await tester.binding.setSurfaceSize(null);
      });
      Future<void> show(int episode) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: OfficialEpisodeView(
                episode: episode,
                onBack: () => actions.add('back'),
                onEpisodes: () => actions.add('list'),
                onNext: episode == 8 ? null : () => actions.add('next'),
                onTryServer: () => actions.add('server'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await show(2);
      expect(created, [2]);
      await tester.tap(find.byTooltip('Reabrir'));
      await tester.pumpAndSettle();
      expect(created, [2, 2]);
      await tester.tap(find.byTooltip('Episódios'));
      await tester.tap(find.byTooltip('Próximo episódio'));
      await show(8);
      expect(find.byTooltip('Próximo episódio'), findsNothing);
      expect(created, [2, 2, 8]);
      await tester.tap(find.text('Tentar pelo Bechi'));
      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(actions, ['list', 'next', 'server', 'back']);
      expect(disposed.toSet(), hasLength(3));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  test('each authorized Online episode can open either alternate entry', () {
    for (final stream in [full, alternate]) {
      for (var i = 1; i <= 8; i++) {
        expect(
          onlineOfficialEpisode(bechiOrigin, {
            ...item,
            'episode_number': i,
            'stream': stream,
          }),
          i,
        );
      }
    }
  });

  test(
    'another catalogue, title, episode, trailer or main provider is untouched',
    () {
      for (final origin in [
        defaultLocalOrigin,
        '$bechiOrigin.invalid',
        'http://localhost:3000',
      ]) {
        expect(onlineOfficialEpisode(origin, item), isNull);
      }
      for (final change in <Map<String, dynamic>>[
        {'title_id': 'other'},
        {'episode_id': null},
        {'season_number': 2},
        for (final i in [0, 9, 2.5, '2', null]) {'episode_number': i},
        {
          'stream': {...full, 'kind': 'trailer'},
        },
        {
          'stream': {...full, 'source_type': 'google_drive'},
        },
        {
          'stream': {...alternate, 'name': 'SuperFlix · Principal'},
        },
        {
          'stream': {...alternate, 'superflix_browser': false},
        },
      ]) {
        expect(
          onlineOfficialEpisode(bechiOrigin, {...item, ...change}),
          isNull,
        );
      }
    },
  );

  for (final mode in ['iphone', 'local', 'android', 'manual']) {
    test(
      'only the selected episode requests metadata and closes the lease once ($mode)',
      () async {
        final calls = <String>[];
        debugDefaultTargetPlatformOverride = mode == 'android'
            ? TargetPlatform.android
            : TargetPlatform.iOS;
        final local = mode == 'local';
        final endpoint = mode == 'manual'
            ? 'playback/$streamId?delivery=native&superflix=relay'
            : 'playback/$streamId${local ? '' : '?delivery=native'}';
        final api = BechiApi(
          store: MemorySessionStore(),
          connection: ServerConnection(
            mode: local ? ServerMode.local : ServerMode.online,
          ),
          transport: (method, path, body, scope) async {
            if (path == 'titles/${source.slug}') {
              return {
                'data': {'id': title, 'kind': 'series'},
              };
            }
            if (path == 'titles/$title/seasons') {
              return {'data': seasonsFor(source)};
            }
            calls.add('$method $path');
            if (path == endpoint) return {'data': item};
            if (path == 'playback/$streamId/close') {
              expect(body, {'network_id': 'lease'});
              return {
                'data': {'ok': true},
              };
            }
            throw StateError('Unexpected request $path');
          },
        );
        final session = NativeSourceSession(api, source, onStatus: (_) {});
        try {
          final playback = await session.open(tryServer: mode == 'manual');
          if (mode == 'iphone') {
            expect(playback.officialEpisode, 2);
            expect(playback.metadata['next_stream_id'], nextId);
            expect(playback.metadata.containsKey('network_id'), false);
            expect(playback.metadata.containsKey('url'), false);
            expect(playback.url, isEmpty);
            expect(playback.headers, isEmpty);
            expect(calls, ['GET $endpoint', 'POST playback/$streamId/close']);
            session.duration = const Duration(minutes: 45);
            await session.saveProgress();
          } else {
            expect(playback.officialEpisode, isNull);
            expect(playback.url, contains('web-video/fixture'));
            expect(calls, ['GET $endpoint']);
          }
        } finally {
          await session.close();
          api.dispose();
        }
        expect(calls, ['GET $endpoint', 'POST playback/$streamId/close']);
      },
    );
  }
}

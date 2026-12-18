import 'dart:async';
import 'dart:io';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/native_engine.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'package:bechi_player_prototype/playback_recovery.dart';
import 'package:bechi_player_prototype/player_episodes.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'package:flutter_test/flutter_test.dart';
import 'native_source_test.dart' show MemorySessionStore, seasonsFor, streamId;
import 'relay_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'More episodes, swipe, next and playback agree across providers and return to the original preference',
    () async {
      const initial = SourceCase(
        'c7',
        'C7 · Dublado',
        'Série',
        'hosted_video',
        slug: 'series',
        preferredStreamId: 'a',
      );
      Map<String, dynamic> item(String id, String type, String name) => {
        'id': id,
        'source_type': type,
        'name': name,
      };
      Map<String, dynamic> season(
        int i,
        List<Map<String, dynamic>> streams, {
        String? online,
      }) => {
        'season_number': i,
        'episodes': [
          {
            'id': 'ep$i',
            'episode_number': 1,
            'streams': streams,
            if (online != null) 'online_source': {'stream_id': online},
          },
        ],
      };
      final seasons = [
        season(1, [item('a', 'hosted_video', 'C7 · Dublado')]),
        season(2, [
          {...item('bad', 'hosted_video', 'C7 · Dublado'), 'available': false},
          {...item('clip', 'hosted_video', 'Trailer'), 'kind': 'trailer'},
          item('b', 'google_drive', 'Drive'),
          item('c', 'terabox', 'TeraBox'),
        ]),
        season(3, [], online: 'd'),
        season(4, [item('e', 'redecanais', 'Rede Canais')]),
        season(5, [
          item('f', 'google_drive', 'Drive'),
          item('g', 'hosted_video', 'C7 · Dublado'),
        ]),
        season(6, []),
      ];
      final mapped = playerEpisodeSeasons(seasons, initial);
      expect(mapped.expand((v) => v.episodes).map((e) => e.streamId), [
        'a',
        'b',
        'd',
        'e',
        'g',
      ]);
      expect(playerEpisodeNeighbors(mapped, 'd'), (previous: 'b', next: 'e'));
      final calls = <String>[];
      final api = BechiApi(
        store: MemorySessionStore(),
        transport: (method, path, body, scope) async {
          calls.add('$method $path');
          if (path == 'titles/series') {
            return {
              'data': {'id': 'title', 'kind': 'series'},
            };
          }
          if (path.endsWith('/seasons')) return {'data': seasons};
          if (path.endsWith('/torrent-session')) {
            expect(body?['episode_id'], 'ep3');
            return {
              'data': {'id': 'lease', 'preferredFileIndex': 2},
            };
          }
          if (path == 'torrent/sessions/lease') {
            return {
              'data': {'state': 'READY'},
            };
          }
          if (path.startsWith('playback/') || path.endsWith('/playback')) {
            return {
              'data': {'url': '$bechiOrigin/api/v1/file.mp4'},
            };
          }
          throw StateError(path);
        },
      );
      final session = NativeSourceSession(api, initial, onStatus: (_) {});
      try {
        expect((await session.open()).metadata['next_stream_id'], 'b');
        expect(calls.where((c) => c.startsWith('GET playback/')), hasLength(1));
        expect((await session.open(streamId: 'b')).sourceType, 'google_drive');
        expect(
          (await session.open(streamId: 'd')).metadata['next_stream_id'],
          'e',
        );
        expect(session.activeStreamId, 'd');
        expect((await session.open(streamId: 'e')).sourceType, 'redecanais');
        expect(
          calls.indexOf('DELETE torrent/sessions/lease'),
          inInclusiveRange(
            0,
            calls.indexOf('GET playback/e?delivery=native') - 1,
          ),
        );
        expect((await session.open(streamId: 'g')).sourceType, 'hosted_video');
        expect(session.source.id, 'c7');
        expect(session.source.season, 5);
        expect(session.alternatives.map((v) => v.preferredStreamId), ['f']);
        expect(session.preferAlternative('c'), isFalse);
        expect(session.preferAlternative('f'), isTrue);
        expect((await session.open(streamId: 'f')).sourceType, 'google_drive');
        expect(session.source.season, 5);
        expect(session.alternatives.single.preferredStreamId, 'g');
        await expectLater(
          session.open(streamId: 'bad'),
          throwsA(isA<ApiFailure>()),
        );
        expect(calls.any((c) => c.contains('playback/bad')), false);
      } finally {
        await session.close();
        api.dispose();
      }
    },
  );

  test(
    'C7 loads the index before seeking to 40:57, never starts after exit',
    () async {
      const saved = Duration(minutes: 40, seconds: 57);
      for (final leave in [false, true]) {
        var active = true, reads = 0;
        final events = <Object>[];
        await resumeC7(
          position: saved,
          duration: () => reads++ == 0
              ? Duration.zero
              : const Duration(minutes: 43, seconds: 59),
          seek: (v) async {
            events.add(v);
            active = !leave;
          },
          play: () async {
            events.add('play');
          },
          active: () => active,
          scope: CancelScope(),
        );
        expect(events, [saved, if (!leave) 'play']);
        expect(reads, greaterThan(1));
      }
    },
  );
  test(
    'Retry-After accepts seconds and HTTP dates and suppresses short generic retries',
    () {
      final now = DateTime.utc(2026, 12, 18);
      expect(sourceWait('32'), const Duration(seconds: 32));
      expect(
        sourceWait(
          HttpDate.format(now.add(const Duration(seconds: 8))),
          now: now,
        ),
        const Duration(seconds: 8),
      );
      expect(sourceWait('invalid'), const Duration(minutes: 5));
      expect(
        PlaybackRecovery().next(const ApiFailure('NETWORK', '', status: 429)),
        isNull,
      );
    },
  );
  for (final scenario in [
    'normal',
    'pause',
    'cancel',
    'foreign',
    'wrong_episode',
    'html',
    'dood',
  ]) {
    test(
      'Selected episode checks the actual delivery before decoding ($scenario)',
      () async {
        final source = scenario == 'dood'
            ? const SourceCase(
                'hosted_video',
                'DoodStream · Dublado',
                'Corpo em Chamas',
                'hosted_video',
                slug: 'corpo',
                episode: 5,
              )
            : const SourceCase(
                'redecanais',
                'Rede Canais · Dublado',
                'Sereias',
                'redecanais',
                slug: 'sereias',
                episode: 4,
              );
        final events = <String>[], statuses = <String>[];
        final waiting = Completer<void>();
        final api = BechiApi(
          store: MemorySessionStore(),
          transport: (method, path, body, scope) async {
            if (path == 'titles/${source.slug}') {
              return {
                'data': {'kind': 'series', 'id': 'series'},
              };
            }
            if (path.endsWith('/seasons')) return {'data': seasonsFor(source)};
            if (path == 'playback/$streamId?delivery=native') {
              return {
                'data': {
                  'url': scenario == 'dood'
                      ? '$bechiOrigin/api/v1/hosted/video.mp4?exp=1&sig=test'
                      : '$bechiOrigin/api/v1/superflix/start/$streamId/index.m3u8?exp=1&sig=test',
                },
              };
            }
            if (path.startsWith('superflix/connection/')) {
              events.add(body?['release'] == true ? 'release' : 'open');
              if (scenario == 'cancel' && events.length == 1) {
                return {
                  'data': {'state': 'source_error', 'retry_after_seconds': 120},
                };
              }
              return {
                'data': {'ready': true},
              };
            }
            if (method == 'HEAD') {
              if (scenario == 'dood') {
                throw const ApiFailure('SOURCE_HEAD', 'upstream', status: 502);
              }
              final start = path.startsWith('superflix/start/');
              events.add(start ? 'start' : 'media');
              if (scenario == 'pause' && events.length == 2) {
                throw const ApiFailure(
                  'SUPERFLIX_PAUSE',
                  '',
                  status: 429,
                  retryAfter: Duration(seconds: 1),
                );
              }
              if (scenario == 'foreign') {
                return {
                  'data': {'location': 'https://example.invalid/other'},
                };
              }
              if (scenario == 'wrong_episode') {
                return relayHead(path.replaceAll(streamId, 'wrong'), 'wrong');
              }
              if (scenario == 'html' && !start) {
                return {
                  'data': {'type': 'text/html'},
                };
              }
              return relayHead(path, streamId);
            }
            throw StateError(path);
          },
        );
        final session = NativeSourceSession(
          api,
          source,
          onStatus: (m) {
            statuses.add(m);
            if (m.contains('automática') && !waiting.isCompleted) {
              waiting.complete();
            }
          },
        );
        try {
          if (scenario == 'cancel') {
            final result = expectLater(
              session.open(),
              throwsA(
                isA<ApiFailure>().having((e) => e.code, 'code', 'CANCELLED'),
              ),
            );
            await waiting.future.timeout(const Duration(seconds: 2));
            await session.close();
            await result;
            expect(events, ['open', 'release']);
          } else if (scenario == 'normal' || scenario == 'pause') {
            final result = await session.open();
            expect(Uri.parse(result.url).path, endsWith('/index.mp4'));
            if (scenario == 'pause') {
              expect(statuses, contains(contains('em 1 s')));
            }
            expect(events, [
              if (scenario == 'pause') ...['open', 'start', 'release'],
              'open',
              'start',
              'media',
            ]);
            await session.close();
            expect(events.last, 'release');
          } else {
            final expected = scenario == 'dood'
                ? 'SOURCE_UNAVAILABLE'
                : 'SOURCE_DELIVERY';
            await expectLater(
              session.open(),
              throwsA(
                isA<ApiFailure>().having((e) => e.code, 'code', expected),
              ),
            );
            expect(session.current, isNull);
            if (['foreign', 'wrong_episode'].contains(scenario)) {
              expect(events, ['open', 'start', 'release']);
            }
          }
        } finally {
          await session.close();
          api.dispose();
        }
      },
    );
  }
}

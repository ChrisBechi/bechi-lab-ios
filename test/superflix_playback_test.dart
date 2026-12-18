import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'relay_fixture.dart';
import 'package:bechi_player_prototype/player_view.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'native_source_test.dart' show MemorySessionStore, seasonsFor, streamId;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.bechiflix.native/hosted');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'direct SuperFlix waits for the provider and retries the very same episode',
    () async {
      final attempts = <String>[], statuses = <String>[];
      final clock = Stopwatch()..start();
      final source = sourceCases.first;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'close') return null;
        attempts.add(call.arguments['url'] as String);
        if (attempts.length == 1) {
          clock.reset();
          throw PlatformException(
            code: 'SOURCE_WAIT',
            details: {'http_status': 429, 'retry_after': '1'},
          );
        }
        throw PlatformException(code: 'SOURCE_ACCESS');
      });
      final api = BechiApi(
        store: MemorySessionStore(),
        transport: (m, path, body, scope) async {
          if (path == 'titles/${source.slug}') {
            return {
              'data': {'id': 'series', 'kind': 'series'},
            };
          }
          if (path.endsWith('/seasons')) return {'data': seasonsFor(source)};
          if (path == 'playback/$streamId?delivery=native') {
            return {
              'data': {'url': 'https://superflixapi.boats/serie/71225/1/1'},
            };
          }
          throw StateError(path);
        },
      );
      final session = NativeSourceSession(api, source, onStatus: statuses.add);
      try {
        await expectLater(
          session.open(),
          throwsA(
            isA<ApiFailure>().having((e) => e.code, 'code', 'SOURCE_ACCESS'),
          ),
        );
        expect(statuses, contains(contains('em 1 s')));
        expect(clock.elapsedMilliseconds, greaterThanOrEqualTo(995));
        expect(attempts, hasLength(2));
        expect(attempts.toSet(), hasLength(1));
      } finally {
        await session.close();
        api.dispose();
      }
    },
  );

  test('a catalog Abyss source uses the native Abyss connector', () async {
    const source = SourceCase(
      'hosted_video',
      'BoraFlix · Dublado',
      'Muquiranas',
      'hosted_video',
      slug: 'muquiranas',
    );
    var preparations = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'close') return null;
      expect(call.method, 'prepare');
      final args = Map<String, dynamic>.from(call.arguments as Map);
      expect(args['kind'], 'c7');
      expect(args['url'], 'https://abyssplayer.com/o2vvs_yYk');
      expect(args['expectedTitle'], 'Muquiranas');
      preparations++;
      throw PlatformException(code: 'SOURCE_TEST');
    });
    final api = BechiApi(
      store: MemorySessionStore(),
      transport: (method, path, body, scope) async {
        if (path == 'titles/muquiranas') {
          return {
            'data': {'id': 'series', 'kind': 'series'},
          };
        }
        if (path.endsWith('/seasons')) return {'data': seasonsFor(source)};
        if (path == 'playback/$streamId?delivery=native') {
          return {
            'data': {
              'url': 'https://abyssplayer.com/o2vvs_yYk',
              'title_name': 'Muquiranas',
            },
          };
        }
        throw StateError(path);
      },
    );
    final session = NativeSourceSession(api, source, onStatus: (_) {});
    try {
      await expectLater(
        session.open(),
        throwsA(isA<ApiFailure>().having((e) => e.code, 'code', 'SOURCE_TEST')),
      );
      expect(preparations, 1);
    } finally {
      await session.close();
      api.dispose();
    }
  });

  test(
    'SuperFlix opens the provider episode number when it differs from the catalog',
    () async {
      final source = sourceCases.first;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'close') return null;
        final args = Map<String, dynamic>.from(call.arguments as Map);
        expect(args['kind'], 'superflix');
        expect(args['season'], 1);
        expect(args['episode'], 2);
        throw PlatformException(code: 'SOURCE_TEST');
      });
      final api = BechiApi(
        store: MemorySessionStore(),
        transport: (method, path, body, scope) async {
          if (path == 'titles/${source.slug}') {
            return {
              'data': {'id': 'series', 'kind': 'series'},
            };
          }
          if (path.endsWith('/seasons')) return {'data': seasonsFor(source)};
          if (path == 'playback/$streamId?delivery=native') {
            return {
              'data': {
                'url': 'https://superflixapi.boats/serie/59271/1/2',
                'season_number': 1,
                'episode_number': 1,
              },
            };
          }
          throw StateError(path);
        },
      );
      final session = NativeSourceSession(api, source, onStatus: (_) {});
      try {
        await expectLater(
          session.open(),
          throwsA(
            isA<ApiFailure>().having((e) => e.code, 'code', 'SOURCE_TEST'),
          ),
        );
      } finally {
        await session.close();
        api.dispose();
      }
    },
  );

  for (final (code, dnsUnavailable) in [
    ('SOURCE_DNS', true),
    ('SOURCE_SERVER', false),
    ('SOURCE_UNAVAILABLE', false),
    ('SOURCE_WAIT', false),
    ('SOURCE_AUTHORIZATION', false),
    ('SOURCE_ACCESS', true),
    ('SOURCE_TLS', true),
    ('SOURCE_NO_RESPONSE', true),
    ('SOURCE_NO_RESPONSE', false),
    ('SOURCE_CONNECTION', true),
    ('SOURCE_TIMEOUT', false),
  ]) {
    test(
      'SuperFlix delivery after $code with DNS failure=$dnsUnavailable',
      () async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'close') return null;
          throw PlatformException(
            code: code,
            details: {
              'http_status': switch (code) {
                'SOURCE_UNAVAILABLE' => 500,
                'SOURCE_WAIT' => 503,
                _ => 0,
              },
            },
          );
        });
        final source = sourceCases.first;
        var serverAttempts = 0;
        final api = BechiApi(
          store: MemorySessionStore(),
          transport: (m, path, body, scope) async {
            if (path == 'titles/${source.slug}') {
              return {
                'data': {'id': 'series', 'kind': 'series'},
              };
            }
            if (path.endsWith('/seasons')) return {'data': seasonsFor(source)};
            if (path == 'playback/$streamId?delivery=native') {
              return {
                'data': {'url': 'https://superflixapi.boats/serie/71225/1/1'},
              };
            }
            if (path == 'playback/$streamId') {
              serverAttempts++;
              return {
                'data': {
                  'url':
                      '/api/v1/superflix/start/$streamId/index.m3u8?exp=1&sig=test',
                },
              };
            }
            if (path.startsWith('superflix/connection/')) {
              return {
                'data': {'ready': true},
              };
            }
            if (m == 'HEAD') return relayHead(path, streamId);
            throw StateError(path);
          },
        );
        var lookups = 0;
        final session = NativeSourceSession(
          api,
          source,
          onStatus: (_) {},
          lookupFailed: (host) async {
            expect(host, 'superflixapi.boats');
            lookups++;
            return dnsUnavailable;
          },
        );
        try {
          final ambiguous = [
            'SOURCE_NO_RESPONSE',
            'SOURCE_CONNECTION',
            'SOURCE_TIMEOUT',
          ].contains(code);
          if (const {
                'SOURCE_DNS',
                'SOURCE_SERVER',
                'SOURCE_UNAVAILABLE',
              }.contains(code) ||
              ambiguous && dnsUnavailable) {
            final playback = await session.open();
            expect(
              playback.url,
              startsWith('$bechiOrigin/api/v1/superflix/media/$streamId/'),
            );
            expect(serverAttempts, 1);
          } else {
            await expectLater(
              session.open(),
              throwsA(isA<ApiFailure>().having((e) => e.code, 'code', code)),
            );
            expect(serverAttempts, 0);
          }
          expect(lookups, ambiguous ? 1 : 0);
        } finally {
          await session.close();
          api.dispose();
        }
      },
    );
  }

  for (final scenario in [
    'transient',
    'TIMEOUT',
    'NETWORK',
    'persistent',
    'verification',
    'verification-recovers',
    'human',
    'denied',
  ]) {
    test('server preparation reports $scenario separately', () async {
      final source = sourceCases.first;
      var attempts = 0;
      var releases = 0;
      final sessionIds = <Object?>{};
      final statuses = <String>[];
      final api = BechiApi(
        store: MemorySessionStore(),
        transport: (m, path, body, scope) async {
          if (path == 'titles/${source.slug}') {
            return {
              'data': {'id': 'series', 'kind': 'series'},
            };
          }
          if (path.endsWith('/seasons')) return {'data': seasonsFor(source)};
          if (path.startsWith('playback/')) {
            return {
              'data': {
                'url':
                    '$bechiOrigin/api/v1/superflix/start/$streamId/index.m3u8?exp=1&sig=test',
              },
            };
          }
          if (m == 'HEAD') return relayHead(path, streamId);
          if (!path.startsWith('superflix/connection/')) throw StateError(path);
          if (body?['release'] == true) {
            releases++;
            expect(sessionIds, contains(body?['session_id']));
            return {
              'data': {'ok': true},
            };
          }
          attempts++;
          sessionIds.add(body?['session_id']);
          if (attempts == 1 && ['TIMEOUT', 'NETWORK'].contains(scenario)) {
            throw ApiFailure(scenario, 'Conexão interrompida');
          }
          if (scenario == 'denied') {
            throw const ApiFailure('ACCESS', 'Negado', status: 403);
          }
          if (scenario == 'persistent' ||
              scenario == 'transient' && attempts == 1) {
            throw const ApiFailure('INTERNAL', 'Erro', status: 500);
          }
          return {
            'data': switch (scenario) {
              'verification' => {'verificationFailed': true},
              'verification-recovers' =>
                attempts == 1
                    ? {
                        'state': 'verification_required',
                        'verificationFailed': true,
                      }
                    : {'ready': true},
              'human' => {
                'mobile': {'needs_action': true},
              },
              _ => attempts == 2 ? {'state': 'loading'} : {'ready': true},
            },
          };
        },
      );
      final session = NativeSourceSession(
        api,
        source,
        onStatus: statuses.add,
        pollInterval: scenario == 'verification'
            ? const Duration(milliseconds: 25)
            : Duration.zero,
        preparationTimeout: scenario == 'verification'
            ? const Duration(milliseconds: 10)
            : const Duration(minutes: 4),
      );
      try {
        if (['transient', 'TIMEOUT', 'NETWORK'].contains(scenario)) {
          final media = await session.open();
          expect(media.url, contains('/superflix/media/$streamId/'));
          expect(statuses, contains(contains('carregando a página')));
          expect(sessionIds.length, 1);
          expect(attempts, 3);
        } else if (scenario == 'verification-recovers') {
          final media = await session.open();
          expect(media.url, contains('/superflix/media/$streamId/'));
          expect(statuses, contains(contains('Aguardando a verificação')));
          expect(attempts, 2);
          expect(sessionIds.length, 1);
        } else {
          final expected = {
            'persistent': 'INTERNAL',
            'verification': 'VERIFICATION_FAILED',
            'human': 'VERIFICATION',
            'denied': 'ACCESS',
          };
          await expectLater(
            session.open(),
            throwsA(
              isA<ApiFailure>().having(
                (e) => e.code,
                'code',
                expected[scenario],
              ),
            ),
          );
          expect(attempts, scenario == 'persistent' ? 3 : 1);
          expect(releases, 1);
        }
      } finally {
        await session.close();
        expect(releases, 1);
        api.dispose();
      }
    });
  }

  test(
    'intro and credits follow the TV markers independently of control visibility',
    () {
      final data = {
        'episode_id': 'episode',
        'next_stream_id': 'next',
        'stream': {'kind': 'main'},
        'intro_start_seconds': 1,
        'intro_end_seconds': 103,
        'episode_end_seconds': 40,
      };
      String? at(int seconds) => episodeAction(
        data,
        Duration(seconds: seconds),
        const Duration(minutes: 10),
      );
      expect(at(0), isNull);
      expect(at(1), 'intro');
      expect(at(103), isNull);
      expect(at(559), isNull);
      expect(at(560), 'next');
      data.remove('next_stream_id');
      expect(at(560), isNull);
    },
  );
}

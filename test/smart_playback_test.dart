import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/fairplay_player.dart';
import 'package:bechi_player_prototype/playback_recovery.dart';
import 'package:bechi_player_prototype/player_view.dart';
import 'package:bechi_player_prototype/smart_playback.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'native_source_test.dart' show MemorySessionStore;

const copies = <StreamRow>[
  {
    'id': 'a',
    'kind': 'main',
    'source_type': 'google_drive',
    'source_height': 720,
    'name': 'A',
    'is_default': true,
  },
  {
    'id': 'b',
    'kind': 'main',
    'source_type': 'google_drive',
    'variants': [
      {'height_px': 1080},
    ],
    'name': 'B',
  },
  {
    'id': 'c',
    'kind': 'main',
    'source_type': 'media_server',
    'source_height': 480,
    'name': 'C',
  },
  {
    'id': 'd',
    'kind': 'main',
    'source_type': 'google_drive',
    'available': false,
    'source_height': 4320,
  },
  {
    'id': 'extra',
    'kind': 'extra',
    'source_type': 'media_server',
    'source_height': 4320,
  },
];

class _Decoder extends FairPlayPlayer {
  static const channel = MethodChannel('test/smart-playback');
  final List<String> log;
  _Decoder(this.log) : super(commands: channel, events: const Stream.empty());
  @override
  Future<void> stop() async {
    log.add('stop');
    acceptEvent({
      'id': id,
      'position_ms': 0,
      'duration_ms': 0,
      'playing': false,
    });
  }

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final media = playable as Media;
    log.add('play ${media.start?.inMilliseconds}');
    sample(media.start?.inMilliseconds ?? 0);
  }

  void sample(int value) => acceptEvent({
    'id': id,
    'position_ms': value,
    'duration_ms': 1800000,
    'playing': true,
    'width': 1920,
    'height': 1080,
  });
  void fail() => acceptEvent({'id': id, 'error': 'Failed to open'});
}

void main() {
  test('Prefer highest available main video, with audio as tiebreaker', () {
    expect(rankedSources(copies).map((e) => e['id']), ['b', 'a', 'c']);
    expect(videoHeight({'name': '4K', 'source_height': 480}), 480);
    expect(videoHeight({'name': 'Full HD'}), 1080);
    expect(
      rankedSources([
        {'id': 'one', 'name': 'Legendado'},
        {'id': 'two', 'name': 'Dublado'},
      ], audio: 'pt-BR').first['id'],
      'two',
    );
    for (final code in [
      'LOGIN',
      'VERIFICATION',
      'CANCELLED',
      'DRM',
      'HTTP 429',
    ]) {
      expect(canSwitchSource(ApiFailure(code, 'Aguardando')), isFalse);
    }
  });
  for (final mode in [
    'movie',
    'episode',
    'manual',
    'initial',
    'denied',
    'frozen',
    'premature',
  ]) {
    testWidgets(
      'Switch the source of the same video · $mode',
      (tester) async {
        final log = <String>[];
        final decoder = _Decoder(log);
        final messenger = tester.binding.defaultBinaryMessenger;
        await tester.binding.setSurfaceSize(const Size(844, 390));
        for (final ch in [_Decoder.channel, SystemChannels.platform_views]) {
          messenger.setMockMethodCallHandler(ch, (call) async => null);
        }
        final movie = mode == 'movie';
        final api = BechiApi(
          store: MemorySessionStore(),
          transport: (method, path, body, scope) async {
            if (path == 'titles/test') {
              return {
                'data': {
                  'id': 'title',
                  'kind': movie ? 'movie' : 'series',
                  if (movie) 'streams': copies,
                },
              };
            }
            if (path == 'titles/title/seasons') {
              return {
                'data': [
                  {
                    'season_number': 1,
                    'episodes': [
                      {
                        'id': 'first',
                        'name': 'First',
                        'episode_number': 1,
                        'streams': copies,
                      },
                      {
                        'id': 'second',
                        'name': 'Second',
                        'episode_number': 2,
                        'streams': [
                          {
                            'id': 'other',
                            'kind': 'main',
                            'source_type': 'media_server',
                            'source_height': 4320,
                          },
                        ],
                      },
                    ],
                  },
                ],
              };
            }
            if (path.startsWith('playback/')) {
              final id = Uri.parse(path).pathSegments[1];
              if (path.endsWith('/close')) {
                log.add('close $id');
                return {
                  'data': {'ok': true},
                };
              }
              log.add('open $id');
              if (mode == 'denied') {
                throw const ApiFailure('LOGIN', 'Login', status: 401);
              }
              if (mode == 'initial' && id == 'b') {
                throw const ApiFailure('NETWORK', 'offline', status: 502);
              }
              return {
                'data': {
                  'network_id': id,
                  'url': '$bechiOrigin/api/v1/fixture/$id.mp4',
                  'position_ms': id == 'c' ? 900000 : 70000,
                  'title_name': 'Test',
                  if (!movie) 'episode_id': 'first',
                },
              };
            }
            return {
              'data': {'ok': true},
            };
          },
        );
        addTearDown(() async {
          api.dispose();
          messenger.setMockMethodCallHandler(_Decoder.channel, null);
          messenger.setMockMethodCallHandler(
            SystemChannels.platform_views,
            null,
          );
          await tester.binding.setSurfaceSize(null);
        });
        final key = GlobalKey<NativePlayerPageState>();
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: NativePlayerPage(
              key: key,
              api: api,
              source: SourceCase.fromStream(
                copies[0],
                title: 'Test',
                slug: 'test',
                season: 1,
                episode: 1,
              ),
              manualSource: mode == 'manual',
              player: Player(platformPlayer: decoder),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (mode == 'denied') {
          expect(log, ['open b']);
          expect(key.currentState!.error, contains('Login'));
        } else if (mode == 'initial') {
          expect(log, ['open b', 'stop', 'open a', 'play 70000']);
        } else if (mode == 'manual') {
          expect(log, ['open a', 'play 70000']);
        } else {
          expect(log, ['open b', 'play 70000']);
          decoder.sample(254321);
          await tester.pump();
          if (mode == 'frozen') {
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            );
            decoder.sample(254600);
            await tester.pump();
            decoder.sample(254321);
            await tester.pump();
            key.currentState!.lastAdvance = DateTime.now().subtract(
              const Duration(seconds: 30),
            );
            await tester.pump(const Duration(seconds: 5));
          } else if (mode == 'premature') {
            decoder.acceptEvent({
              'id': decoder.id,
              'position_ms': 254321,
              'duration_ms': 1800000,
              'completed': true,
            });
          } else {
            decoder.fail();
            decoder.fail();
          }
          await tester.pumpAndSettle();
          expect(log, [
            'open b',
            'play 70000',
            'stop',
            'close b',
            'open a',
            'play 254321',
          ]);
          decoder.sample(12456);
          await tester.pump();
          decoder.fail();
          await tester.pumpAndSettle();
          expect(log.sublist(6), ['stop', 'close a', 'open c', 'play 12456']);
          if (!movie) {
            expect(
              key.currentState!.playback!.metadata['next_stream_id'],
              'other',
            );
          }
          decoder.fail();
          await tester.pumpAndSettle();
          expect(log.length, 10);
          expect(key.currentState!.error, isNotNull);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
}

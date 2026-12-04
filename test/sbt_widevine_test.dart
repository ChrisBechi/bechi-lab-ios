import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'package:bechi_player_prototype/sbt_widevine.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'package:bechi_player_prototype/widevine_player.dart';

const videoId = '6352181512112';
const first = '40fbc9ee-a128-40cd-8838-b7214c395701';
const second = '40fbc9ee-a128-40cd-8838-b7214c395702';
Map<String, dynamic> configuration() => {
  'provider': 'sbt',
  'video_id': videoId,
  'manifest':
      'https://stream.maissbt.com/content/63/${videoId}_enc/streaming/manifest.mpd?Expires=123&Signature=fixture',
  'license':
      'https://dmcuqtvsug9oy.cloudfront.net/license-proxy-widevine/cenc/?specConform=true',
  'license_headers': {'x-dt-auth-token': 'fixture-token'},
};

class MemoryStore implements SessionStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String? cookie) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Widevine validates the chapter, signed manifest and fixed license server',
    () {
      final session = configuration(),
          parsed = SbtWidevine.fromSession(session);
      expect(parsed.videoId, videoId);
      expect(parsed.toString(), isNot(contains('fixture-token')));
      expect(parsed.toNative().containsKey('certificate'), false);
      for (final change in [
        {'manifest': 'http://127.0.0.1/media.mpd'},
        {
          'manifest': (session['manifest'] as String).replaceAll(
            videoId,
            '1111111111111',
          ),
        },
        {
          'manifest': (session['manifest'] as String).replaceAll(
            'stream.maissbt.com',
            'stream.maissbt.com.evil.invalid',
          ),
        },
        {'license': 'https://example.com/license-proxy-widevine/cenc/'},
        {
          'license':
              'https://dmcuqtvsug9oy.cloudfront.net/license-proxy-widevine/cenc/?redirect=1',
        },
        {
          'license':
              'https://dmcuqtvsug9oy.cloudfront.net/license-proxy-widevine/cenc/?specConform=true&specConform=true',
        },
        {
          'license_headers': {'Authorization': 'private'},
        },
        {
          'license_headers': {'x-dt-auth-token': 'token\r\nX-Header: value'},
        },
      ]) {
        expect(
          () => SbtWidevine.fromSession({...session, ...change}),
          throwsA(isA<ApiFailure>()),
        );
      }
    },
  );
  test(
    'Android resolves Widevine without FairPlay and preserves SBT on the next episode',
    () async {
      const source = SourceCase(
        'sbt',
        '+SBT',
        'Rebelde',
        'sbt',
        slug: 'rebelde-2004',
      );
      final calls = <String>[];
      final api = BechiApi(
        store: MemoryStore(),
        transport: (method, path, body, scope) async {
          calls.add(path);
          if (path == 'titles/rebelde-2004') {
            return {
              'data': {'id': 'rebelde', 'kind': 'series'},
            };
          }
          if (path == 'titles/rebelde/seasons') {
            return {
              'data': [
                {
                  'season_number': 1,
                  'episodes': [
                    for (final id in [first, second])
                      {
                        'id': 'episode-$id',
                        'episode_number': id == first ? 1 : 2,
                        'streams': [
                          {
                            'id': id,
                            'source_type': 'sbt',
                            'name': '+SBT',
                            'available': true,
                          },
                          {
                            'id': 'another-provider-$id',
                            'source_type': 'web_video',
                            'name': 'Other',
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
            final id = path.split('/')[1].split('?')[0];
            return {
              'data': {
                'url':
                    '$bechiOrigin/api/v1/sbt/session/$id?exp=123&sig=fixture',
                'position_ms': 33000,
                'stream': {'source_type': 'sbt', 'kind': 'main'},
              },
            };
          }
          if (path.startsWith('sbt/session/')) return {'data': configuration()};
          if (path.startsWith('me/')) return {'data': {}};
          throw StateError(path);
        },
      );
      final session = NativeSourceSession(
        api,
        source,
        onStatus: (_) {},
        useWidevine: true,
      );
      try {
        final playback = await session.open();
        expect(playback.widevine?.videoId, videoId);
        expect(playback.fairplay, isNull);
        expect(playback.url, contains('/streaming/manifest.mpd'));
        expect(playback.url, isNot(contains('/sbt/session/')));
        expect(playback.headers, isEmpty);
        expect(playback.metadata.containsKey('license_headers'), false);
        expect(playback.metadata['next_stream_id'], second);
        expect(playback.position, const Duration(seconds: 33));
        await session.open(streamId: second);
        expect(session.activeStreamId, second);
        expect(session.current?.widevine, isNotNull);
        expect(calls.where((p) => p.startsWith('sbt/session/')).length, 2);
        expect(calls.any((p) => p.contains('another-provider')), false);
      } finally {
        await session.close();
        api.dispose();
      }
    },
  );
  test(
    'Widevine reports progress and maps pause, resume, seek and track controls',
    () async {
      const channel = MethodChannel('test/bechi/widevine');
      final commands = <MethodCall>[],
          events = StreamController<dynamic>.broadcast();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            commands.add(call);
            return null;
          });
      final engine = WidevinePlayer(commands: channel, events: events.stream);
      try {
        await engine.openProtected(
          SbtWidevine.fromSession(configuration()),
          start: const Duration(seconds: 33),
        );
        expect(commands.single.arguments['position_ms'], 33000);
        expect(
          commands.single.arguments['source']['manifest'],
          contains('.mpd'),
        );
        events.add({
          'id': engine.id,
          'position_ms': 34000,
          'duration_ms': 2604000,
          'buffer_ms': 55000,
          'width': 1280,
          'height': 720,
          'playing': true,
          'buffering': false,
          'audio': [
            {'id': '1:0', 'language': 'pt', 'label': 'Português'},
          ],
          'audio_id': '1:0',
        });
        await Future<void>.delayed(Duration.zero);
        expect(engine.state.width, 1280);
        expect(engine.state.playing, true);
        expect(engine.state.track.audio.id, '1:0');
        await engine.pause();
        await engine.seek(const Duration(seconds: 80));
        await engine.play();
        await engine.setAudioTrack(const AudioTrack('1:0', 'Português', 'pt'));
        await engine.setSubtitleTrack(SubtitleTrack.no());
        expect(commands.map((c) => c.method), [
          'load',
          'pause',
          'seek',
          'play',
          'audio',
          'subtitle',
        ]);
        events.add({'id': 'foreign-session', 'position_ms': 90000});
        await Future<void>.delayed(Duration.zero);
        expect(engine.state.position, const Duration(seconds: 34));
      } finally {
        await engine.dispose();
        await events.close();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      }
      expect(commands.last.method, 'dispose');
    },
  );
}

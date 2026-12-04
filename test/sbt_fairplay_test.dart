import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/fairplay_player.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'package:bechi_player_prototype/sbt_fairplay.dart';
import 'package:bechi_player_prototype/source_case.dart';

const videoId = '6352181512112';
const streamId = '40fbc9ee-a128-40cd-8838-b7214c395701';
Map<String, dynamic> configuration() => {
  'provider': 'sbt',
  'video_id': videoId,
  'fairplay': {
    'manifest':
        'https://stream.maissbt.com/content/63/${videoId}_enc/streaming-hls/master.m3u8?Expires=123&Signature=fixture',
    'license': 'https://dmcuqtvsug9oy.cloudfront.net/license-server-fairplay',
    'certificate':
        'https://dmcuqtvsug9oy.cloudfront.net/license-server-fairplay/cert/sbt',
    'license_headers': {'x-dt-auth-token': 'fixture-token'},
  },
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
    'FairPlay accepts only the published provider, chapter and license endpoints',
    () {
      final session = configuration();
      expect(SbtFairPlay.fromSession(session).videoId, videoId);
      expect(
        SbtFairPlay.fromSession(session).toString(),
        isNot(contains('fixture-token')),
      );
      for (final change in [
        {'manifest': 'http://127.0.0.1/private'},
        {
          'manifest': (session['fairplay']['manifest'] as String).replaceAll(
            videoId,
            '1111111111111',
          ),
        },
        {'license': 'https://example.com/license-server-fairplay'},
        {
          'certificate':
              'https://dmcuqtvsug9oy.cloudfront.net/license-server-fairplay/cert/sbt?redirect=1',
        },
        {
          'license_headers': {'Authorization': 'private'},
        },
      ]) {
        expect(
          () => SbtFairPlay.fromSession({
            ...session,
            'fairplay': {...session['fairplay'], ...change},
          }),
          throwsA(isA<ApiFailure>()),
        );
      }
    },
  );
  test(
    'SBT resolves its signed session instead of opening JSON as media and retains the selected source',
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
                    {
                      'episode_number': 1,
                      'streams': [
                        {
                          'id': streamId,
                          'source_type': 'sbt',
                          'name': '+SBT',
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
                'url':
                    '$bechiOrigin/api/v1/sbt/session/$streamId?exp=123&sig=fixture',
                'position_ms': 42100,
                'stream': {'source_type': 'sbt', 'kind': 'main'},
              },
            };
          }
          if (path.startsWith('sbt/session/')) return {'data': configuration()};
          if (path.startsWith('me/')) return {'data': {}};
          throw StateError(path);
        },
      );
      final session = NativeSourceSession(api, source, onStatus: (_) {});
      try {
        final result = await session.open();
        expect(result.fairplay?.videoId, videoId);
        expect(result.url, contains('/streaming-hls/master.m3u8'));
        expect(result.url, isNot(contains('/sbt/session/')));
        expect(result.position, const Duration(milliseconds: 42100));
        expect(session.activeStreamId, streamId);
        expect(calls.where((p) => p.startsWith('sbt/session/')).length, 1);
        expect(result.metadata.containsKey('license_headers'), false);
      } finally {
        await session.close();
        api.dispose();
      }
    },
  );
  test(
    'the protected engine drives existing transport and state streams without mpv',
    () async {
      const channel = MethodChannel('test/bechi/fairplay');
      final commands = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            commands.add(call);
            return null;
          });
      final events = StreamController<dynamic>.broadcast(),
          engine = FairPlayPlayer(commands: channel, events: events.stream);
      try {
        await engine.openProtected(
          SbtFairPlay.fromSession(configuration()),
          start: const Duration(seconds: 17),
        );
        expect(commands.single.method, 'load');
        expect(commands.single.arguments['position_ms'], 17000);
        events.add({
          'id': engine.id,
          'position_ms': 18000,
          'duration_ms': 2604000,
          'playing': true,
          'buffering': false,
          'width': 1280,
          'height': 720,
          'audio': [
            {'id': '0', 'language': 'pt-BR', 'label': 'Português'},
          ],
          'audio_id': '0',
        });
        await Future<void>.delayed(Duration.zero);
        expect(engine.state.position, const Duration(seconds: 18));
        expect(engine.state.width, 1280);
        expect(engine.state.track.audio.language, 'pt-BR');
        await engine.pause();
        await engine.seek(const Duration(seconds: 60));
        await engine.play();
        expect(commands.map((e) => e.method), [
          'load',
          'pause',
          'seek',
          'play',
        ]);
        events.add({'id': 'another-session', 'position_ms': 90000});
        await Future<void>.delayed(Duration.zero);
        expect(engine.state.position, const Duration(seconds: 18));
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

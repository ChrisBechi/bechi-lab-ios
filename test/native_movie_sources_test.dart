import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'package:bechi_player_prototype/server_connection.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'native_source_test.dart' show MemorySessionStore, streamId, nextId;

const slug = 'a-revolucao-dos-bichos-2026';
const movie = 'A Revolução dos Bichos';
const video =
    'https://cdnst97.tokyvideo.com/videos/899/899061/mp4/sample.mp4?secure=fixture';
const embed = 'https://www.tokyvideo.com/br/embed/899061';
const sf = 'https://superflixapi.boats/filme/539745';
const toky = SourceCase(
  'hosted_video',
  'Tokyvideo · Dublado · HD 720p',
  movie,
  'hosted_video',
  slug: slug,
  preferredStreamId: streamId,
);
const superflix = SourceCase(
  'superflix-catalog',
  'SuperFlix · HD 720p',
  movie,
  'hosted_video',
  slug: slug,
  preferredStreamId: nextId,
);

BechiApi fixture(ServerMode mode, SourceCase choice, String endpoint) {
  return BechiApi(
    connection: ServerConnection(mode: mode),
    store: MemorySessionStore(),
    transport: (method, path, body, scope) async {
      if (path == 'titles/$slug') {
        return {
          'data': {
            'kind': 'movie',
            'id': 'movie',
            'name': movie,
            'streams': [
              {
                'id': streamId,
                'name': toky.name,
                'source_type': 'hosted_video',
                'available': true,
                'is_default': true,
              },
              {
                'id': nextId,
                'name': superflix.name,
                'source_type': 'hosted_video',
                'available': true,
                'superflix_browser': true,
              },
            ],
          },
        };
      }
      if (path == 'playback/${choice.preferredStreamId}?delivery=native') {
        return {
          'data': {'url': endpoint, 'title_name': movie, 'position_ms': 12345},
        };
      }
      throw StateError(path);
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final mode in ServerMode.values) {
    test(
      'Tokyvideo requests an MP4 in ${mode.name} and keeps progress',
      () async {
        final api = fixture(mode, toky, video);
        final session = NativeSourceSession(api, toky, onStatus: (_) {});
        try {
          final media = await session.open();
          expect(media.url, video);
          expect(media.headers, isEmpty);
          expect(media.position, const Duration(milliseconds: 12345));
          expect(session.activeStreamId, streamId);
        } finally {
          await session.close();
          api.dispose();
        }
      },
    );
  }
  test(
    'a legacy HTML response fails before the native decoder is opened',
    () async {
      final api = fixture(ServerMode.online, toky, embed);
      final session = NativeSourceSession(api, toky, onStatus: (_) {});
      try {
        await expectLater(
          session.open(),
          throwsA(
            isA<ApiFailure>().having((e) => e.code, 'code', 'TOKYVIDEO_MEDIA'),
          ),
        );
        expect(session.current, isNull);
      } finally {
        await session.close();
        api.dispose();
      }
    },
  );
  test(
    'selecting the second source enters the SuperFlix movie adapter',
    () async {
      const channel = MethodChannel('app.bechiflix.native/hosted');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final api = fixture(ServerMode.online, superflix, sf);
      final session = NativeSourceSession(api, superflix, onStatus: (_) {});
      var count = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'close') return null;
        expect(call.method, 'prepare');
        count++;
        expect(call.arguments['url'], sf);
        expect(call.arguments['kind'], 'superflix');
        expect(call.arguments['expectedTitle'], movie);
        throw PlatformException(code: 'TEST_HANDOFF');
      });
      try {
        await expectLater(
          session.open(),
          throwsA(
            isA<ApiFailure>().having((e) => e.code, 'code', 'TEST_HANDOFF'),
          ),
        );
        expect(count, 1);
        expect(session.activeStreamId, nextId);
      } finally {
        await session.close();
        api.dispose();
        messenger.setMockMethodCallHandler(channel, null);
      }
    },
  );
}

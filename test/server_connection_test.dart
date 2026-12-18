import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/server_connection.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'relay_fixture.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'native_source_test.dart'
    show MemorySessionStore, seasonsFor, titleId, streamId;

class RecordedHeaders extends Fake implements HttpHeaders {
  final values = <String, Object>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name.toLowerCase()] = value;
  }
}

class RecordedRequest extends Fake implements HttpClientRequest {
  RecordedRequest(this.url, this.response);
  final Uri url;
  final RecordedResponse response;
  @override
  final RecordedHeaders headers = RecordedHeaders();
  @override
  final cookies = <Cookie>[];
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async => response;
}

class RecordedResponse extends Stream<List<int>> implements HttpClientResponse {
  RecordedResponse(this.body, {this.statusCode = 200});
  final String body;
  @override
  final int statusCode;
  @override
  final cookies = <Cookie>[];
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(utf8.encode(body)).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class RecordedClient extends Fake implements HttpClient {
  RecordedClient(this.response);
  final RecordedResponse response;
  final requests = <RecordedRequest>[];
  bool closed = false;
  @override
  set connectionTimeout(Duration? value) {}
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final request = RecordedRequest(url, response);
    requests.add(request);
    return request;
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  void close({bool force = false}) {
    closed = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('LAN address accepts private IPv4 and normalizes a bare PC IP', () {
    expect(ServerConnection().origin, bechiOrigin);
    expect(
      ServerConnection.normalizeLocalOrigin('192.168.0.5'),
      'http://192.168.0.5:3000',
    );
    for (final address in [
      'http://10.1.2.3:3000/',
      'https://172.16.0.5:4443',
      'http://172.31.255.254:3000',
    ]) {
      expect(
        ServerConnection(mode: ServerMode.local, localOrigin: address).isLocal,
        true,
      );
    }
    for (final address in [
      'http://127.0.0.1:3000',
      'http://localhost:3000',
      'http://169.254.1.2:3000',
      'http://172.32.1.2:3000',
      'http://8.8.8.8:3000',
      'http://192.168.0.5:3000/path',
      'http://name:pass@192.168.0.5:3000',
      'http://192.168.0.5:3000?x=1',
      'http://192.168.0.5:3000#x',
      'file:///tmp',
      'http://192.168.0.5:0',
    ]) {
      expect(
        () => ServerConnection(mode: ServerMode.local, localOrigin: address),
        throwsFormatException,
      );
    }
  });

  test(
    'connection and authentication persist separately for each server',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        'bechi_native_session': 'A' * 43,
      });
      final settings = NativeConnectionStore();
      final online = NativeSessionStore();
      final local = NativeSessionStore(origin: defaultLocalOrigin);
      final otherPc = NativeSessionStore(origin: 'http://192.168.0.8:3000');
      expect(await settings.read().then((v) => v.mode), ServerMode.online);
      expect(await online.read(), 'A' * 43);
      expect(await local.read(), isNull);
      await local.write('B' * 43);
      await settings.write(ServerConnection(mode: ServerMode.local));
      expect((await settings.read()).origin, defaultLocalOrigin);
      expect(await online.read(), 'A' * 43);
      expect(await local.read(), 'B' * 43);
      expect(await otherPc.read(), isNull);
      await local.write(null);
      expect(await online.read(), 'A' * 43);
    },
  );

  test(
    'API requests and media credentials stay on the selected server',
    () async {
      final clients = <RecordedClient>[];
      await HttpOverrides.runZoned(
        () async {
          final local = BechiApi(
            connection: ServerConnection(mode: ServerMode.local),
            store: MemorySessionStore('B' * 43),
          );
          final online = BechiApi(store: MemorySessionStore('A' * 43));
          try {
            expect(await local.restore(), true);
            expect(await online.restore(), true);
            final localRequest = clients[0].requests.single;
            final onlineRequest = clients[1].requests.single;
            expect(
              localRequest.url.toString(),
              '$defaultLocalOrigin/api/v1/me/preferences',
            );
            expect(localRequest.headers.values['origin'], defaultLocalOrigin);
            expect(localRequest.cookies.single.value, 'B' * 43);
            expect(onlineRequest.url.origin, bechiOrigin);
            expect(onlineRequest.cookies.single.value, 'A' * 43);
            expect(localRequest.followRedirects, false);
            expect(
              local.mediaHeaders(
                Uri.parse(
                  '$defaultLocalOrigin/api/v1/superflix/start/own/index.m3u8',
                ),
              )['Cookie'],
              'cine_device=${'B' * 43}',
            );
            for (final address in [
              '$bechiOrigin/api/v1/superflix/start/own/index.m3u8',
              'http://192.168.0.8:3000/api/v1/torrent/own',
              '$defaultLocalMediaOrigin/hls/own.m3u8',
              'https://provider.example/own.m3u8',
            ]) {
              expect(local.mediaHeaders(Uri.parse(address)), isEmpty);
            }
          } finally {
            local.dispose();
            online.dispose();
          }
        },
        createHttpClient: (_) {
          final client = RecordedClient(RecordedResponse('{"data":{}}'));
          clients.add(client);
          return client;
        },
      );
    },
  );

  test(
    'health probe does not send authentication or follow redirects',
    () async {
      final client = RecordedClient(
        RecordedResponse('{"data":{"status":"ok","version":"0.1.0"}}'),
      );
      await checkServerConnection(
        ServerConnection(mode: ServerMode.local),
        client: client,
      );
      expect(
        client.requests.single.url.toString(),
        '$defaultLocalOrigin/api/v1/health',
      );
      expect(client.requests.single.cookies, isEmpty);
      expect(
        client.requests.single.headers.values.containsKey('authorization'),
        false,
      );
      expect(client.requests.single.followRedirects, false);
      expect(client.closed, true);
      for (final response in [
        RecordedResponse('{}'),
        RecordedResponse('<html>router</html>'),
        RecordedResponse('', statusCode: 302),
        RecordedResponse('x' * 20000),
      ]) {
        final invalid = RecordedClient(response);
        await expectLater(
          checkServerConnection(
            ServerConnection(mode: ServerMode.local),
            client: invalid,
          ),
          throwsA(isA<HttpException>()),
        );
        expect(invalid.closed, true);
      }
    },
  );

  test(
    'LAN playback permits only its PC and gateway; art follows the active server',
    () {
      final connection = ServerConnection(
        mode: ServerMode.local,
        localOrigin: 'http://192.168.0.8:3001',
      );
      final api = BechiApi(connection: connection);
      final session = NativeSourceSession(
        api,
        sourceCases.first,
        onStatus: (_) {},
      );
      expect(connection.mediaUri('/api/v1/own').origin, connection.origin);
      for (final invalid in ['', 'null', 'undefined']) {
        expect(session.acceptsMediaUri(connection.mediaUri(invalid)), false);
      }
      expect(connection.mediaUri('//cdn.example/video.mp4').scheme, 'https');
      expect(
        connection
            .mediaUri('$defaultLocalMediaOrigin/hls/own.m3u8?sig=fixture')
            .toString(),
        'http://192.168.0.8:8080/hls/own.m3u8?sig=fixture',
      );
      expect(
        session.acceptsMediaUri(
          Uri.parse('http://192.168.0.8:3001/api/v1/own'),
        ),
        true,
      );
      expect(
        session.acceptsMediaUri(
          Uri.parse('http://192.168.0.8:8080/hls/own.m3u8'),
        ),
        true,
      );
      for (final value in [
        'http://192.168.0.9:8080/hls/own.m3u8',
        'http://public.example/a.mp4',
        'http://127.0.0.1:1234/a',
        'file:///own',
        'javascript:example',
      ]) {
        expect(session.acceptsMediaUri(Uri.parse(value)), false);
      }
      expect(
        connection.artworkUri('/art/cover.webp')!.origin,
        connection.origin,
      );
      expect(
        connection.artworkUri('$bechiOrigin/api/v1/covers/own')!.origin,
        connection.origin,
      );
      expect(
        connection.artworkUri('https://image.tmdb.org/t/p/w500/own.jpg')!.host,
        'image.tmdb.org',
      );
      expect(
        ServerConnection()
            .artworkUri('$defaultLocalOrigin/art/own.webp')!
            .origin,
        bechiOrigin,
      );
      unawaited(session.close());
      api.dispose();
    },
  );

  test(
    'Local SuperFlix waits for the PC connector and never prepares on the phone',
    () async {
      final source = sourceCases.first;
      final calls = <String>[];
      final leaseBodies = <Map<String, dynamic>>[];
      var polls = 0;
      final api = BechiApi(
        connection: ServerConnection(mode: ServerMode.local),
        store: MemorySessionStore(),
        transport: (method, path, body, scope) async {
          calls.add(path);
          if (method == 'HEAD') return relayHead(path, streamId, hls: true);
          if (path == 'titles/${source.slug}') {
            return {
              'data': {'id': titleId, 'kind': 'series'},
            };
          }
          if (path.endsWith('/seasons')) return {'data': seasonsFor(source)};
          if (path == 'playback/$streamId') {
            return {
              'data': {
                'url':
                    '$defaultLocalOrigin/api/v1/superflix/start/$streamId/index.m3u8?exp=1&sig=fixture',
              },
            };
          }
          if (path.startsWith('superflix/connection/')) {
            leaseBodies.add(body!);
            return {
              'data': {'ready': ++polls > 1, 'state': 'connected'},
            };
          }
          throw StateError(path);
        },
      );
      final session = NativeSourceSession(
        api,
        source,
        onStatus: (_) {},
        pollInterval: Duration.zero,
      );
      final opened = await session.open();
      expect(Uri.parse(opened.url).origin, defaultLocalOrigin);
      expect(opened.url, contains('/superflix/media/$streamId/'));
      expect(opened.url, contains('/index.m3u8?'));
      expect(calls.any((v) => v.contains('delivery=native')), false);
      expect(session.canShowSource, false);
      await api.closeSessions();
      expect(leaseBodies.last['release'], true);
      expect(leaseBodies.map((v) => v['session_id']).toSet(), hasLength(1));
      api.dispose();
    },
  );
}

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/player_view.dart';
import 'package:bechi_player_prototype/player_tools.dart';
import 'package:bechi_player_prototype/server_connection.dart';
import 'package:bechi_player_prototype/source_case.dart';

class _Store implements SessionStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String? cookie) async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  testWidgets(
    'Native video advances after failure of the best source',
    (tester) async {
      final bytes = (await rootBundle.load(
        'assets/fixtures/native-aac.mp4',
      )).buffer.asUint8List();
      final network = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      final address = network
          .expand((n) => n.addresses)
          .firstWhere((a) => ServerConnection.privateIpv4(a.address));
      final origin = await HttpServer.bind(address, 0);
      final root = 'http://${address.address}:${origin.port}';
      final fetched = <String>{};
      origin.listen((req) async {
        final response = req.response;
        try {
          if (!['/high.mp4', '/low.mp4'].contains(req.uri.path)) {
            response.statusCode = 404;
            return;
          }
          final range = req.headers.value('range');
          final match = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(range ?? '');
          final start = int.tryParse(match?.group(1) ?? '') ?? 0;
          final end = (int.tryParse(match?.group(2) ?? '') ?? bytes.length - 1)
              .clamp(0, bytes.length - 1);
          if (start > end) {
            response.statusCode = 416;
            return;
          }
          response.headers.contentType = ContentType('video', 'mp4');
          response.headers.set('accept-ranges', 'bytes');
          response.contentLength = end - start + 1;
          if (match != null) {
            response.statusCode = 206;
            response.headers.set(
              'content-range',
              'bytes $start-$end/${bytes.length}',
            );
          }
          if (req.method == 'GET') {
            fetched.add(req.uri.path);
            response.add(bytes.sublist(start, end + 1));
          }
        } finally {
          await response.close();
        }
      });
      final events = <String>[];
      const copies = [
        {
          'id': 'low',
          'name': '720p',
          'source_type': 'google_drive',
          'kind': 'main',
          'source_height': 720,
        },
        {
          'id': 'high',
          'name': '1080p',
          'source_type': 'google_drive',
          'kind': 'main',
          'source_height': 1080,
        },
      ];
      final api = BechiApi(
        store: _Store(),
        connection: ServerConnection(mode: ServerMode.local, localOrigin: root),
        transport: (method, path, body, scope) async {
          if (path == 'titles/fixture') {
            return {
              'data': {'kind': 'movie', 'id': 'fixture', 'streams': copies},
            };
          }
          if (path.startsWith('playback/')) {
            final id = Uri.parse(path).pathSegments[1];
            if (path.endsWith('/close')) {
              events.add('close $id');
            } else {
              events.add('open $id');
              return {
                'data': {
                  'title_name': 'Teste',
                  'stream': {'id': id, 'kind': 'main'},
                  'title_id': 'fixture',
                  'intro_start_seconds': 0,
                  'intro_end_seconds': 1,
                  'url': '$root/$id.mp4',
                  'network_id': id,
                  'position_ms': 0,
                },
              };
            }
          }
          return {
            'data': {'ok': true},
          };
        },
      );
      final key = GlobalKey<NativePlayerPageState>();
      addTearDown(() async {
        api.dispose();
        await origin.close(force: true);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: NativePlayerPage(
            key: key,
            api: api,
            source: SourceCase.fromStream(
              copies.first,
              title: 'Teste',
              slug: 'fixture',
              season: 1,
              episode: 1,
            ),
          ),
        ),
      );
      final screen = key.currentState!;
      Future<int> waitForVideo(String id, int threshold) async {
        final wait = Stopwatch()..start();
        while (wait.elapsed.inSeconds < 30) {
          await tester.pump(const Duration(milliseconds: 100));
          if (screen.error != null) fail(screen.error!);
          final state = screen.player.state;
          if (screen.session.activeStreamId == id &&
              screen.mediaLoaded &&
              !screen.busy &&
              state.playing &&
              (state.width ?? 0) > 0 &&
              state.position.inMilliseconds >= threshold) {
            return state.position.inMilliseconds;
          }
        }
        fail('Native playback did not advance for $id. $events');
      }

      final before = await waitForVideo('high', 1800);
      expect(fetched, {'/high.mp4'});
      final saved = screen.checkpoint.inMilliseconds;
      expect(saved, greaterThanOrEqualTo(1200));
      final swap = screen.recover(
        const ApiFailure('NETWORK', 'Interrupção simulada.'),
      );
      final after = await waitForVideo('low', saved + 250);
      expect(await swap, isTrue);
      expect(events, ['open high', 'close high', 'open low']);
      expect(fetched, {'/high.mp4', '/low.mp4'});
      expect(after, lessThan(saved + 1800));
      final tools = PlayerTools()
        ..normalize = true
        ..audio = 200
        ..subtitle = -300;
      await tools.apply(screen.player);
      final engine = screen.player.platform as NativePlayer;
      expect(
        double.parse(await engine.getProperty('audio-delay')),
        closeTo(.2, .01),
      );
      expect(
        double.parse(await engine.getProperty('sub-delay')),
        closeTo(-.3, .01),
      );
      expect(await engine.getProperty('replaygain'), 'track');
      final advanced = await waitForVideo('low', after + 450);
      final frame = await screen.player.screenshot();
      expect(frame?.isNotEmpty, isTrue);
      debugPrint(
        'TOOLS_VIDEO_OK metrics=${playerMetrics(screen.player.state)} position=$advanced jpeg=${frame?.length}',
      );
      debugPrint(
        'SMART_VIDEO_OK first=$before resume=$saved advanced=$after events=$events',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 500));
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

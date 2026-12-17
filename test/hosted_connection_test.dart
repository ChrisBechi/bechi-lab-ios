import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:bechi_player_prototype/hosted_source.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'package:flutter_test/flutter_test.dart';
import 'native_source_test.dart' show MemorySessionStore, seasonsFor, streamId;

void main() {
  test(
    'leaving Berlim releases just this playback, even on double Back',
    () async {
      const source = SourceCase(
        'hosted_video',
        'MixDrop · Dublado',
        'Berlim',
        'hosted_video',
        slug: 'berlim',
      );
      const networkId = 'd452524a-2ba3-4515-9183-d8d7d3ba7e0c';
      var releases = 0;
      final api = BechiApi(
        store: MemorySessionStore(),
        transport: (method, path, body, scope) async {
          if (path == 'titles/berlim') {
            return {
              'data': {'id': 'series', 'kind': 'series'},
            };
          }
          if (path.endsWith('/seasons')) return {'data': seasonsFor(source)};
          if (path == 'playback/$streamId?delivery=native') {
            return {
              'data': {
                'network_id': networkId,
                'url': '/api/v1/web-video/media/$streamId?exp=1&sig=test',
                'title_name': 'Berlim',
              },
            };
          }
          if (path == 'playback/$streamId/close') {
            expect(method, 'POST');
            expect(body, {'network_id': networkId});
            releases++;
            return {
              'data': {'ok': true},
            };
          }
          throw StateError(path);
        },
      );
      final session = NativeSourceSession(api, source, onStatus: (_) {});
      try {
        await session.open();
        expect(releases, 0);
        await session.close();
        await session.close();
        expect(releases, 1);
      } finally {
        await session.close();
        api.dispose();
      }
    },
  );
  test(
    'loading and seeking share one upstream and leaving closes the title',
    () async {
      const total = 100000;
      final provider = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final downstream = HttpClient();
      final upstream = HttpClient();
      final seen = <String>[];
      var active = 0, peak = 0;
      final held = Completer<void>(), release = Completer<void>();
      provider.listen((request) async {
        active++;
        peak = max(active, peak);
        final range = request.headers.value('range')!;
        seen.add(range);
        final bounds = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range)!;
        final start = int.parse(bounds[1]!), end = int.parse(bounds[2]!);
        try {
          if (start == 90000) {
            held.complete();
            await release.future;
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
          request.response.statusCode = 206;
          request.response.headers.set(
            'Content-Range',
            'bytes $start-$end/$total',
          );
          request.response.add(List<int>.filled(end - start + 1, start % 256));
          await request.response.close();
        } on IOException {
          // The client closes its socket on exit.
        } finally {
          active--;
        }
      });
      var closes = 0;
      final source = HostedSource(
        publicAddress: (_) async => true,
        invoke: (method, args) async {
          if (method == 'close') {
            closes++;
            upstream.close(force: true);
            return {};
          }
          final request = await upstream.getUrl(
            Uri.parse('http://127.0.0.1:${provider.port}/video'),
          );
          request.headers.set('Range', args!['range'] as String);
          final r = await request.close();
          return {
            'status': r.statusCode,
            'type': 'video/mp4',
            'range': r.headers.value('content-range'),
            'data': Uint8List.fromList(await r.expand((b) => b).toList()),
          };
        },
      );
      try {
        final media = await source.attach({
          'frame': 'own',
          'format': 'mp4',
          'variants': [
            {'url': 'https://media.example/video.mp4', 'height': 1080},
          ],
        });
        Future<List<int>> read(int start) async {
          final r = await downstream.getUrl(media.url);
          r.headers.set('Range', 'bytes=$start-${start + 31}');
          final data = await r.close();
          return data.expand((b) => b).toList();
        }

        final offsets = [100, 2100, 3000, 70000, 2100, 80000, 4000];
        final results = await Future.wait(offsets.map(read));
        for (var i = 0; i < offsets.length; i++) {
          expect(results[i], List<int>.filled(32, offsets[i] % 256));
        }
        expect(peak, 1);
        expect(seen.where((v) => v == 'bytes=2100-2131'), hasLength(1));
        Future<void> untilClosed(int offset) async {
          try {
            await read(offset);
          } on IOException {
            /* closed */
          }
        }

        final inFlight = untilClosed(90000);
        await held.future.timeout(const Duration(seconds: 3));
        final queued = untilClosed(93000);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await source.close();
        release.complete();
        await Future.wait([inFlight, queued]);
        expect(seen, isNot(contains('bytes=93000-93031')));
        expect(source.owns(media.url), false);
        await source.close();
        expect(closes, 1);
        expect(peak, 1);
      } finally {
        if (!release.isCompleted) release.complete();
        await source.close();
        downstream.close(force: true);
        upstream.close(force: true);
        await provider.close(force: true);
      }
    },
  );
}

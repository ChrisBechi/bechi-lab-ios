import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'package:bechi_player_prototype/player_controls.dart';
import 'package:bechi_player_prototype/quality_change.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'native_source_test.dart' show MemorySessionStore, streamId;

const original =
    '$bechiOrigin/api/v1/terabox/media/$streamId/original.mkv?exp=1&sig=fixture';
const automatic =
    '$bechiOrigin/api/v1/terabox/media/$streamId/index.m3u8?exp=1&sig=fixture';
const resume = Duration(minutes: 21, seconds: 13);
const reserve = {
  'required_bytes': 40000000,
  'received_bytes': 10000000,
  'cached_bytes': 60000000,
  'total_bytes': 2300000000,
  'mbps': 8.0,
  'ready': false,
};
QualityChange select({bool play = true}) =>
    QualityChange(label: '1080p original', position: resume, playing: play);
QualityFrame frame({bool buffering = false, Duration position = resume}) => (
  hasVideo: true,
  buffering: buffering,
  position: position,
  duration: const Duration(minutes: 48),
);

NativeSourceSession testSession(
  ApiTransport transport, {
  Duration timeout = const Duration(seconds: 5),
}) {
  final api = BechiApi(store: MemorySessionStore(), transport: transport);
  final session = NativeSourceSession(
    api,
    sourceCases.firstWhere((s) => s.id == 'terabox'),
    pollInterval: Duration.zero,
    preparationTimeout: timeout,
    onStatus: (_) {},
  );
  addTearDown(() async {
    await session.close();
    api.dispose();
  });
  return session;
}

void main() {
  test(
    '1080p stops the old read, polls one fixed position and waits for an advancing frame',
    () async {
      final calls = <String>[];
      final values = <int>[];
      final selection = select();
      late NativeSourceSession session;
      session = testSession((method, path, body, scope) async {
        final params = Uri.parse(path).queryParameters;
        if (params.containsKey('lease')) {
          calls.add('lease ${params['lease']}');
          return {
            'data': {'ok': true},
          };
        }
        expect(params['position_ms'], resume.inMilliseconds.toString());
        calls.add('status');
        session.position += const Duration(seconds: 5);
        return {
          ...reserve,
          if (calls.length == 3) ...{'received_bytes': 40000000, 'ready': true},
        };
      });
      session.position = resume;
      var polls = 0;
      await selection.run(
        stop: () async {
          calls.add('stop');
          session.position = Duration.zero;
        },
        prepare: (notify) => session.prepareQuality(
          original,
          at: selection.position,
          cancellation: selection.scope,
          onProgress: (buffer) {
            values.add(buffer.remaining);
            notify(buffer);
          },
        ),
        open: (url, start, play) async {
          expect(url.toString(), original);
          expect(start, resume);
          expect(play, isTrue);
          calls.add('open');
        },
        frame: () {
          polls++;
          if (polls == 1) return frame(buffering: true);
          return frame(
            position: resume + Duration(milliseconds: polls == 2 ? 0 : 450),
          );
        },
        seek: (_) async => fail('unexpected seek'),
        changed: () {},
      );
      expect(polls, 3);
      expect(values, [30000000, 0]);
      expect(selection.buffer?.fraction, 1);
      await session.prepareQuality(automatic);
      expect(calls, ['stop', 'status', 'status', 'lease 1', 'open', 'lease 0']);
    },
  );

  test(
    'The resume point is pinned even when a caller does not supply an explicit position',
    () async {
      var count = 0;
      late NativeSourceSession session;
      session = testSession((method, path, body, scope) async {
        final p = Uri.parse(path).queryParameters;
        if (!p.containsKey('status')) return {};
        expect(p['position_ms'], resume.inMilliseconds.toString());
        session.position = Duration.zero;
        return {'ready': ++count == 2};
      });
      session.position = resume;
      await session.prepareQuality(original);
      expect(count, 2);
    },
  );

  test(
    'Cancel during buffering never opens a late response and preserves the episode',
    () async {
      final selection = select();
      final session = testSession((m, p, b, s) async => {...reserve});
      var opened = false;
      await expectLater(
        selection.run(
          stop: () async {},
          prepare: (notify) => session.prepareQuality(
            original,
            cancellation: selection.scope,
            onProgress: notify,
          ),
          open: (_, _, _) async {
            opened = true;
          },
          frame: () => frame(),
          seek: (_) async {},
          changed: () {
            if (selection.buffer != null) selection.scope.cancel();
          },
        ),
        throwsA(isA<ApiFailure>().having((e) => e.code, 'code', 'CANCELLED')),
      );
      expect(opened, isFalse);
      expect(session.scope.cancelled, isFalse);
      expect((await session.prepareQuality(automatic)).toString(), automatic);
    },
  );

  test(
    'A stalled source is bounded even if its request never finishes',
    () async {
      final blocked = Completer<Map<String, dynamic>>();
      final session = testSession(
        (m, p, b, s) => blocked.future,
        timeout: const Duration(milliseconds: 60),
      );
      await expectLater(
        session.prepareQuality(original),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.code,
            'code',
            'PREPARATION_TIMEOUT',
          ),
        ),
      );
      blocked.complete({'ready': true});
      expect((await session.prepareQuality(automatic)).toString(), automatic);
    },
  );

  test('Cancelling a stalled request does not wait for its timeout', () async {
    final selection = select();
    final waiting = Completer<void>();
    final response = Completer<Map<String, dynamic>>();
    var requests = 0;
    final session = testSession((method, path, body, scope) {
      requests++;
      waiting.complete();
      return response.future;
    });
    final change = selection.run(
      stop: () async {},
      prepare: (notify) => session.prepareQuality(
        original,
        at: resume,
        cancellation: selection.scope,
        onProgress: notify,
      ),
      open: (_, _, _) async => fail('opened a cancelled variant'),
      frame: () => frame(),
      seek: (_) async {},
      changed: () {},
    );
    await waiting.future;
    selection.scope.cancel();
    await expectLater(
      change.timeout(const Duration(milliseconds: 500)),
      throwsA(isA<ApiFailure>().having((e) => e.code, 'code', 'CANCELLED')),
    );
    await session.prepareQuality(automatic);
    response.complete({'ready': true});
    await Future<void>.delayed(Duration.zero);
    expect(requests, 1);
    expect(selection.buffer, isNull);
  });

  test('A release failure does not prevent going back to automatic', () async {
    var releases = 0;
    final session = testSession((method, path, body, scope) async {
      if (Uri.parse(path).queryParameters['lease'] == '0') {
        releases++;
        throw const ApiFailure('NETWORK', 'Falha de conexão');
      }
      return {'ready': true};
    });
    await session.prepareQuality(original);
    expect((await session.prepareQuality(automatic)).toString(), automatic);
    await session.heartbeat();
    expect(releases, 1);
  });

  test(
    'A decoder error interrupts opening before a late frame is accepted',
    () async {
      final change = select();
      final opening = Completer<void>();
      await expectLater(
        change
            .run(
              stop: () async {},
              prepare: (_) async => Uri.parse(automatic),
              open: (_, _, _) {
                scheduleMicrotask(change.decoderFailed);
                return opening.future;
              },
              frame: () => fail('read after decoder failure'),
              seek: (_) async {},
              changed: () {},
            )
            .timeout(const Duration(milliseconds: 500)),
        throwsA(isA<ApiFailure>().having((e) => e.code, 'code', 'CANCELLED')),
      );
      expect(change.failed, isTrue);
      opening.complete();
    },
  );

  test('A late position from the wrong point is ignored', () async {
    var polls = 0;
    await select().run(
      stop: () async {},
      prepare: (_) async => Uri.parse(automatic),
      open: (_, _, _) async {},
      frame: () => frame(
        position: resume + Duration(milliseconds: ++polls == 1 ? 50000 : 320),
      ),
      seek: (_) async {},
      changed: () {},
    );
    expect(polls, 2);
  });

  test('A paused video stays paused on a normal quality variant', () async {
    final selection = select(play: false);
    await selection.run(
      stop: () async {},
      prepare: (_) async => Uri.parse(automatic),
      open: (u, pos, play) async {
        expect(pos, resume);
        expect(play, isFalse);
      },
      frame: () => frame(),
      seek: (_) async {},
      changed: () {},
    );
    expect(selection.buffer, isNull);
  });

  test('An opened decoder with no advancing frame times out', () async {
    await expectLater(
      select().run(
        stop: () async {},
        prepare: (_) async => Uri.parse(automatic),
        open: (_, _, _) async {},
        frame: () => frame(),
        seek: (_) async {},
        changed: () {},
        openTimeout: const Duration(milliseconds: 30),
      ),
      throwsA(
        isA<ApiFailure>().having((e) => e.code, 'code', 'QUALITY_TIMEOUT'),
      ),
    );
  });

  test('The ETA uses only the required reserve and stops during retries', () {
    final buffer = QualityBuffer.parse(reserve)!;
    expect(buffer.fraction, .25);
    expect(buffer.remaining, 30000000);
    expect(buffer.secondsLeft, 30);
    expect(
      QualityBuffer.parse({...reserve, 'retrying': true})!.secondsLeft,
      isNull,
    );
    expect(QualityBuffer.parse({...reserve, 'mbps': 0})!.secondsLeft, isNull);
    expect(QualityBuffer.parse({'ready': true}), isNull);
    expect(
      () => QualityBuffer.parse({...reserve, 'received_bytes': 49000000}),
      throwsA(isA<ApiFailure>()),
    );
  });

  testWidgets(
    'A single progress bar covers the old frame and shows the reserve and time remaining',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(568, 320));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final change = select()
        ..stage = QualityStage.preparing
        ..buffer = QualityBuffer.parse(reserve);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Colors.red),
                const Positioned.fill(
                  child: PlayerLoadingOverlay(showProgress: false),
                ),
                QualityLoading(change: change, onCancel: change.scope.cancel),
              ],
            ),
          ),
        ),
      );
      final cover = find.byKey(const Key('player-loading-black-background'));
      expect(tester.widget<ColoredBox>(cover).color, Colors.black);
      expect(tester.getSize(cover), const Size(568, 320));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('quality-buffer')),
            )
            .value,
        .25,
      );
      expect(find.text('Carregando 1080p original'), findsOneWidget);
      expect(find.textContaining('25%'), findsOneWidget);
      expect(find.text('Faltam 30,0 MB'), findsOneWidget);
      expect(find.textContaining('00:30'), findsOneWidget);
      await tester.tap(find.byKey(const Key('quality-cancel')));
      expect(change.scope.cancelled, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}

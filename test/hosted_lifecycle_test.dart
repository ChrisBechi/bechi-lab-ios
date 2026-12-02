import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/hosted_source.dart';
import 'package:bechi_player_prototype/bechi_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'a provider HTTP failure preserves its status in the player error',
    () async {
      const channel = MethodChannel('app.bechiflix.native/hosted');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'close') return null;
        throw PlatformException(
          code: 'SOURCE_UNAVAILABLE',
          details: {'http_status': 503},
        );
      });
      final source = HostedSource();
      try {
        await expectLater(
          source.prepare(
            url: 'https://superflixapi.boats/serie/71225/1/1',
            kind: 'superflix',
            title: 'As Telefonistas',
            season: 1,
            episode: 1,
          ),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.code, 'code', 'SOURCE_UNAVAILABLE')
                .having((e) => e.message, 'message', contains('HTTP 503')),
          ),
        );
      } finally {
        await source.close();
        messenger.setMockMethodCallHandler(channel, null);
      }
    },
  );
  test(
    'a late response cannot open a player after the episode closes',
    () async {
      final started = Completer<void>();
      final reply = Completer<Map<String, dynamic>?>();
      final source = HostedSource(
        bundledShell: true,
        invoke: (method, args) async {
          if (method == 'close') return null;
          expect(method, 'prepare');
          expect(args?['bundledShell'], true);
          started.complete();
          return reply.future;
        },
      );
      final pending = source.prepare(
        url: 'https://media.example/episode',
        kind: 'c7',
        title: 'Teste',
        season: 1,
        episode: 1,
      );
      await started.future;
      await source.close();
      reply.complete({});
      await expectLater(
        pending,
        throwsA(isA<ApiFailure>().having((e) => e.code, 'code', 'CANCELLED')),
      );
      expect(source.canShowSource, isFalse);
    },
  );
}

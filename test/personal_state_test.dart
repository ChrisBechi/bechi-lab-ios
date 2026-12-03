import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/personal_state.dart';
import 'package:bechi_player_prototype/diagnostics.dart';
import 'package:bechi_player_prototype/playback_recovery.dart';
import 'package:bechi_player_prototype/app_info.dart';

class MemoryPersonalStore implements PersonalStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Offline progress keeps latest position; channel writes keep distinct channels',
    () async {
      var offline = true;
      final sent = <Map<String, dynamic>>[];
      final api = BechiApi(
        transport: (method, path, body, scope) async {
          if (path == 'me/session') {
            return {
              'data': {
                'account': false,
                'installation_id': 'device1',
                'profiles': [],
              },
            };
          }
          if (offline) throw const ApiFailure('NETWORK', 'Offline');
          sent.add({'path': path, ...?body});
          return {
            'data': body ?? {'ok': true},
          };
        },
      );
      final state = PersonalState(api, store: MemoryPersonalStore());
      await state.refresh();
      await state.write(
        'me/progress/one',
        body: {'position_ms': 1000, 'observed_at_ms': 1},
      );
      await state.write(
        'me/progress/one',
        body: {'position_ms': 5000, 'observed_at_ms': 2},
      );
      await state.write(
        'me/live-library',
        body: {'channel_key': 'chaves', 'favorite': true},
      );
      await state.write(
        'me/live-library',
        body: {'channel_key': 'naruto', 'favorite': true},
      );
      expect(state.pending, 3);
      offline = false;
      await state.flush();
      expect(state.pending, 0);
      expect(
        sent.where((v) => v['path'] == 'me/progress/one').single['position_ms'],
        5000,
      );
      expect(sent.where((v) => v['path'] == 'me/live-library').length, 2);
      state.dispose();
      api.dispose();
    },
  );
  test(
    'Outbox survives restart and never crosses profile boundaries',
    () async {
      var profile = 'first';
      final storage = MemoryPersonalStore();
      final api = BechiApi(
        transport: (method, path, body, scope) async {
          if (path == 'me/session') {
            return {
              'data': {'account': false, 'profile_id': profile, 'profiles': []},
            };
          }
          throw const ApiFailure('NETWORK', 'Offline');
        },
      );
      final first = PersonalState(api, store: storage);
      await first.refresh();
      await first.write('me/progress/one', body: {'position_ms': 9000});
      first.dispose();
      profile = 'second';
      final second = PersonalState(api, store: storage);
      await second.refresh();
      expect(second.pending, 0);
      profile = 'first';
      await second.refresh();
      expect(second.pending, 1);
      expect(
        jsonDecode(storage.values.values.first)[0]['body']['position_ms'],
        9000,
      );
      second.dispose();
      api.dispose();
    },
  );
  test(
    'Permission failures are surfaced and removed rather than replayed',
    () async {
      final api = BechiApi(
        transport: (m, p, b, s) async {
          if (p == 'me/session') {
            return {
              'data': {'account': false, 'installation_id': 'one'},
            };
          }
          throw const ApiFailure('CREDENTIALS', 'Login', status: 401);
        },
      );
      final state = PersonalState(api, store: MemoryPersonalStore());
      await state.refresh();
      await expectLater(
        state.write('me/watchlist/title', method: 'POST'),
        throwsA(isA<ApiFailure>()),
      );
      expect(state.pending, 0);
      state.dispose();
      api.dispose();
    },
  );
  test(
    'Recovery is bounded and ignores verification, absent source and codec errors',
    () {
      final retry = PlaybackRecovery();
      for (final code in [
        'VERIFICATION_FAILED',
        'SOURCE_UNAVAILABLE',
        'SOURCE_FORMAT',
        'SOURCE_ACCESS',
      ]) {
        expect(retry.next(ApiFailure(code, 'blocked')), isNull);
        expect(retry.next(ApiFailure(code, 'blocked', status: 503)), isNull);
      }
      expect(
        [
          retry.next(const ApiFailure('NETWORK', '')),
          retry.next(const ApiFailure('NETWORK', '')),
          retry.next(const ApiFailure('NETWORK', '')),
        ],
        [
          const Duration(seconds: 1),
          const Duration(seconds: 3),
          const Duration(seconds: 7),
        ],
      );
      expect(retry.next(const ApiFailure('NETWORK', '')), isNull);
      retry.reset();
      retry.running = true;
      expect(retry.next(const ApiFailure('NETWORK', '')), isNull);
    },
  );
  test(
    'Diagnostic redaction handles long and short strings without leaking secrets',
    () {
      final raw =
          'https://example.invalid/${'x' * 800} token=topsecret user@example.invalid Bearer private';
      final result = safeDiagnosticText(raw);
      expect(result.length, lessThanOrEqualTo(400));
      expect(result, isNot(contains('example.invalid')));
      expect(result, isNot(contains('topsecret')));
      expect(result, isNot(contains('private')));
      final log = PlaybackDiagnostics();
      for (var i = 0; i < 50; i++) {
        log.record('opening');
      }
      expect(log.events.length, 25);
      log.record('https://unsafe.invalid');
      expect(log.events.length, 25);
    },
  );
  test('Updates only open this application release pages', () {
    expect(
      trustedReleaseUrl(
        'https://github.com/ChrisBechi/bechi-lab-ios/releases/tag/native-0.2.0-build37',
      ),
      true,
    );
    for (final value in [
      'http://github.com/ChrisBechi/bechi-lab-ios/releases/latest',
      'https://github.com.attacker.invalid/ChrisBechi/bechi-lab-ios/releases/latest',
      'https://github.com/other/repo/releases/latest',
      'https://user@github.com/ChrisBechi/bechi-lab-ios/releases/latest',
      'https://github.com/ChrisBechi/bechi-lab-ios/releases/latest?next=evil',
    ]) {
      expect(trustedReleaseUrl(value), false);
    }
  });
}

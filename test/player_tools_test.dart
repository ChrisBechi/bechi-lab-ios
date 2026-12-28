import 'package:bechi_player_prototype/player_tools.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'sync settings persist for one title and source across episodes',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      Map<String, dynamic> item(String title, String name, String id) => {
        'title_id': title,
        'stream': {'id': id, 'source_type': 'local', 'name': name},
      };
      final t = PlayerTools();
      await t.select(item('a', 'pt', '1'));
      t.audio = -400;
      t.subtitle = 100;
      t.normalize = true;
      await t.saveMix();
      final next = PlayerTools();
      await next.select(item('a', 'pt', '2'));
      expect([next.audio, next.subtitle, next.normalize], [-400, 100, true]);
      for (final other in [item('b', 'pt', '2'), item('a', 'en', '1')]) {
        await next.select(other);
        expect([next.audio, next.subtitle, next.normalize], [0, 0, false]);
      }
      await next.select(item('a', 'pt', '3'));
      next.audio = next.subtitle = 0;
      next.normalize = false;
      await next.saveMix();
      await t.select(item('a', 'pt', '1'));
      expect([t.audio, t.subtitle, t.normalize], [0, 0, false]);
    },
  );
  const p = <String, dynamic>{
    'stream': {'kind': 'main'},
    'episode_id': 'a',
    'recap_start_seconds': 0,
    'recap_end_seconds': 12,
    'intro_start_seconds': 12,
    'intro_end_seconds': 22,
  };
  const d = Duration(minutes: 5);
  test(
    'one skip per episode with independent switches and optional metadata',
    () {
      final t = PlayerTools();
      expect(t.skip(p, Duration.zero, d), const Duration(seconds: 22));
      expect(t.skip(p, Duration.zero, d), isNull);
      t.intro = false;
      expect(
        t.skip({...p, 'episode_id': 'b'}, Duration.zero, d),
        const Duration(seconds: 12),
      );
      expect(
        PlayerTools().skip({...p, 'recap_end_seconds': null}, Duration.zero, d),
        isNull,
      );
      expect(
        PlayerTools().skip(p, Duration.zero, const Duration(seconds: 5)),
        isNull,
      );
    },
  );
  test('sleep follows wall clock across episodes and can be cancelled', () {
    final t = PlayerTools(), now = DateTime(2026, 1, 1, 23, 58);
    t.arm(15, now);
    expect(t.due(now.add(d), ended: true), isFalse);
    expect(t.due(now.add(const Duration(minutes: 15))), isTrue);
    t.arm(-1, now);
    expect(t.due(now.add(d)), isFalse);
    expect(t.due(now, ended: true), isTrue);
    t.arm(0, now);
    expect(t.due(now, ended: true), isFalse);
    expect(finishTime(now, Duration.zero, d), '00:03');
    expect(finishTime(now, Duration.zero, d, rate: 2), '00:00');
  });
  test('quality badge and finish clock have independent data', () {
    expect(
      qualityBadge(const PlayerState(width: 1920, height: 804)),
      'Full HD',
    );
    expect(qualityBadge(const PlayerState(width: 1280, height: 720)), 'HD');
    expect(qualityBadge(const PlayerState()), isEmpty);
    expect(
      finishTime(
        DateTime(2026, 12, 28, 12),
        Duration.zero,
        const Duration(minutes: 10),
      ),
      '12:10',
    );
  });
  test('metrics use decoded dimensions and time ahead', () {
    expect(
      playerMetrics(
        const PlayerState(
          width: 1280,
          height: 720,
          position: Duration(seconds: 3),
          buffer: Duration(seconds: 12),
        ),
      ),
      'Buffer 9,0 s',
    );
  });
}

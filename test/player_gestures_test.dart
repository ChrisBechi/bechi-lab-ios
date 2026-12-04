import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/player_episodes.dart';
import 'package:bechi_player_prototype/player_gestures.dart';

void main() {
  testWidgets(
    'hidden controls reveal first; only a visible-controls tap pauses',
    (tester) async {
      var visible = false, playing = true, toggles = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => PlayerTouchSurface(
              controlsVisible: visible,
              onShowControls: () => setState(() => visible = true),
              onTap: () {
                playing = !playing;
                toggles++;
              },
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      );
      await tester.tapAt(const Offset(600, 200));
      await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 20));
      expect(visible, isTrue);
      expect(playing, isTrue);
      expect(toggles, 0);
      await tester.tapAt(const Offset(600, 200));
      await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 20));
      expect(playing, isFalse);
      expect(toggles, 1);
      await tester.tapAt(const Offset(600, 200));
      await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 20));
      expect(playing, isTrue);
      expect(toggles, 2);
    },
  );
  testWidgets('video action remains accessible while seek feedback changes', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerTouchSurface(
          onTap: () => taps++,
          onSeekBy: (_) {},
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    );
    for (final x in [200.0, 600.0]) {
      await tester.tapAt(Offset(x, 200));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(Offset(x, 200));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.byKey(const Key('player-video-semantics'))),
        matchesSemantics(label: 'Reprodução', hasTapAction: true),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(taps, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
  testWidgets('one tap toggles playback once and never seeks', (tester) async {
    var playing = true;
    final seeks = <Duration>[];
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerTouchSurface(
          onTap: () => playing = !playing,
          onSeekBy: seeks.add,
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    );
    await tester.tapAt(const Offset(600, 200));
    await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 20));
    expect(playing, isFalse);
    expect(seeks, isEmpty);
    await tester.tapAt(const Offset(200, 200));
    await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 20));
    expect(playing, isTrue);
    expect(seeks, isEmpty);
  });

  testWidgets('double tap seeks ten seconds on either side without pausing', (
    tester,
  ) async {
    var pauses = 0;
    final seeks = <Duration>[];
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerTouchSurface(
          onTap: () => pauses++,
          onSeekBy: seeks.add,
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    );
    for (final x in [600.0, 200.0, 600.0]) {
      await tester.tapAt(Offset(x, 200));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(Offset(x, 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.byIcon(x < 400 ? Icons.replay_10 : Icons.forward_10),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    }
    expect(seeks.map((offset) => offset.inSeconds), [10, -10, 10]);
    expect(pauses, 0);
  });

  testWidgets('control buttons consume their own taps', (tester) async {
    var pauses = 0, options = 0;
    final seeks = <Duration>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              PlayerTouchSurface(
                onTap: () => pauses++,
                onSeekBy: seeks.add,
                child: const ColoredBox(color: Colors.black),
              ),
              Center(
                child: TextButton(
                  onPressed: () => options++,
                  child: const Text('Opções'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Opções'));
    await tester.pumpAndSettle();
    expect(options, 1);
    expect(pauses, 0);
    expect(seeks, isEmpty);
  });

  testWidgets('live double taps do not toggle playback twice', (tester) async {
    var pauses = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerTouchSurface(
          onTap: () => pauses++,
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    );
    await tester.tapAt(const Offset(600, 200));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(600, 200));
    await tester.pumpAndSettle();
    expect(pauses, 0);
    expect(find.byIcon(Icons.forward_10), findsNothing);
  });

  testWidgets('episode swipe and season taps do not pause or seek the video', (
    tester,
  ) async {
    var pauses = 0;
    final seeks = <Duration>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlayerEpisodeBrowser(
            seasons: const [
              PlayerEpisodeSeason(1, []),
              PlayerEpisodeSeason(2, []),
            ],
            activeEpisodeId: null,
            controlsVisible: false,
            enabled: true,
            onSelected: (_) async {},
            onVisibilityChanged: (_) {},
            child: PlayerTouchSurface(
              onTap: () => pauses++,
              onSeekBy: seeks.add,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ),
    );
    await tester.flingFrom(const Offset(400, 500), const Offset(0, -450), 1000);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('episode-season-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('episode-panel')), findsOneWidget);
    expect(pauses, 0);
    expect(seeks, isEmpty);
  });
}

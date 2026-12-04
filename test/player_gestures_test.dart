import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/player_episodes.dart';
import 'package:bechi_player_prototype/player_gestures.dart';
import 'package:bechi_player_prototype/player_controls.dart';
import 'player_episodes_test.dart' show VideoStandIn;

Future<void> captureSwipe(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String name,
) async {
  if (!const bool.fromEnvironment('BECHI_CAPTURE_UI')) return;
  await tester.pump();
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final folder = Directory('.local/episode-swipe41')
      ..createSync(recursive: true);
    await File(
      '${folder.path}/$name.png',
    ).writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  testWidgets(
    'episode preparation has one loading indicator over a fully black background',
    (tester) async {
      var loading = false;
      final next = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Stack(
                fit: StackFit.expand,
                children: [
                  PlayerTouchSurface(
                    onTap: () {},
                    showTransitionLoadingIndicator: false,
                    nextEpisodePreview: const ColoredBox(color: Colors.blue),
                    onNextEpisode: () {
                      setState(() => loading = true);
                      return next.future;
                    },
                    onSwipeActivityChanged: (active) {
                      if (!active) setState(() => loading = false);
                    },
                    child: const ColoredBox(color: Colors.green),
                  ),
                  if (loading)
                    const Positioned.fill(child: PlayerLoadingOverlay()),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.dragFrom(const Offset(720, 200), const Offset(-400, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Carregando vídeo…'), findsOneWidget);
      final background = find.byKey(
        const Key('player-loading-black-background'),
      );
      expect(tester.widget<ColoredBox>(background).color, Colors.black);
      expect(tester.getRect(background), const Rect.fromLTWH(0, 0, 800, 600));
      next.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(PlayerLoadingOverlay), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'video starts centered before any gesture and stays centered after readiness and resize',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var ready = false;
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return PlayerTouchSurface(
                onTap: () {},
                onNextEpisode: () async {},
                nextEpisodePreview: const ColoredBox(color: Colors.blue),
                child: ColoredBox(
                  key: const Key('opening-video'),
                  color: ready ? Colors.green : Colors.black,
                ),
              );
            },
          ),
        ),
      );
      void expectCentered([Size expectedSize = const Size(800, 600)]) {
        final transform = tester.widget<Transform>(
          find.byKey(const Key('episode-outgoing-video')),
        );
        expect(transform.transform.storage[12], 0);
        expect(transform.transform.storage[13], 0);
        expect(find.byKey(const Key('episode-incoming-preview')), findsNothing);
        expect(
          tester.getRect(find.byKey(const Key('opening-video'))),
          Offset.zero & expectedSize,
        );
      }

      expectCentered();
      update(() => ready = true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expectCentered();
      await tester.binding.setSurfaceSize(const Size(568, 320));
      await tester.pump();
      expectCentered(const Size(568, 320));
    },
  );
  testWidgets(
    'episode transition follows the finger, rolls back and keeps the video mounted',
    (tester) async {
      var mountedVideo = 0, disposedVideo = 0, navigated = 0;
      final boundary = GlobalKey(), ready = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RepaintBoundary(
              key: boundary,
              child: PlayerTouchSurface(
                onTap: () {},
                onNextEpisode: () {
                  navigated++;
                  return ready.future;
                },
                nextEpisodePreview: const ColoredBox(
                  color: Color(0xff113a55),
                  child: Center(child: Text('NEXT EPISODE')),
                ),
                child: VideoStandIn(
                  onMount: () => mountedVideo++,
                  onDispose: () => disposedVideo++,
                ),
              ),
            ),
          ),
        ),
      );
      var gesture = await tester.startGesture(const Offset(720, 220));
      await gesture.moveBy(const Offset(-200, 0));
      await tester.pump();
      final front = tester.widget<Transform>(
        find.byKey(const Key('episode-outgoing-video')),
      );
      final back = tester.widget<Transform>(
        find.byKey(const Key('episode-incoming-preview')),
      );
      expect(front.transform.storage[12], closeTo(-200, 1));
      expect(back.transform.storage[12], 0);
      expect(back.transform.storage[13], 12);
      expect(
        tester
            .widget<Transform>(find.byKey(const Key('episode-preview-depth')))
            .transform
            .storage[0],
        closeTo(.5, .001),
      );
      expect(
        tester
            .widget<Stack>(find.byKey(const Key('episode-swipe-layers')))
            .children
            .last
            .key,
        const Key('episode-outgoing-video'),
      );
      expect(navigated, 0);
      await captureSwipe(tester, boundary, 'partial');
      await gesture.moveBy(const Offset(-200, 0));
      await tester.pump();
      expect(
        tester
            .widget<Transform>(find.byKey(const Key('episode-preview-depth')))
            .transform
            .storage[0],
        inExclusiveRange(.83, .9),
      );
      expect(
        tester
            .widget<Transform>(find.byKey(const Key('episode-outgoing-video')))
            .transform
            .storage[12],
        lessThan(-500),
      );
      expect(
        tester
            .widget<Stack>(find.byKey(const Key('episode-swipe-layers')))
            .children
            .last
            .key,
        const Key('episode-incoming-layer'),
      );
      await gesture.moveBy(const Offset(200, 0));
      await tester.pump();
      expect(
        tester
            .widget<Transform>(find.byKey(const Key('episode-preview-depth')))
            .transform
            .storage[0],
        closeTo(.5, .001),
      );
      expect(
        tester
            .widget<Stack>(find.byKey(const Key('episode-swipe-layers')))
            .children
            .last
            .key,
        const Key('episode-outgoing-video'),
      );
      expect(mountedVideo, 1);
      expect(disposedVideo, 0);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(navigated, 0);
      expect(find.byKey(const Key('episode-incoming-preview')), findsNothing);
      expect(
        tester
            .widget<Transform>(find.byKey(const Key('episode-outgoing-video')))
            .transform
            .storage[12],
        0,
      );
      expect(mountedVideo, 1);
      expect(disposedVideo, 0);
      gesture = await tester.startGesture(const Offset(720, 220));
      await gesture.moveBy(const Offset(-400, 0));
      await tester.pump();
      expect(navigated, 0);
      await captureSwipe(tester, boundary, 'half');
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(navigated, 1);
      expect(
        tester
            .widget<Transform>(find.byKey(const Key('episode-outgoing-video')))
            .transform
            .storage[12],
        -800,
      );
      expect(
        tester
            .widget<Transform>(find.byKey(const Key('episode-preview-depth')))
            .transform
            .storage[0],
        1,
      );
      expect(
        tester
            .widget<Transform>(
              find.byKey(const Key('episode-incoming-preview')),
            )
            .transform
            .storage[12],
        0,
      );
      expect(find.text('NEXT EPISODE'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await captureSwipe(tester, boundary, 'committed');
      ready.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('episode-incoming-preview')), findsNothing);
      expect(mountedVideo, 1);
      expect(disposedVideo, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cancelled episode drag returns without navigating', (
    tester,
  ) async {
    var navigated = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerTouchSurface(
          onTap: () {},
          onNextEpisode: () async {
            navigated++;
          },
          nextEpisodePreview: const ColoredBox(color: Colors.blue),
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    );
    final gesture = await tester.startGesture(const Offset(720, 220));
    await gesture.moveBy(const Offset(-400, 0));
    await tester.pump();
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(navigated, 0);
    expect(find.byKey(const Key('episode-incoming-preview')), findsNothing);
  });
  testWidgets(
    'one tap only shows or hides controls and never toggles playback',
    (tester) async {
      var visible = false, playing = true, toggles = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => PlayerTouchSurface(
              onTap: () => setState(() => visible = !visible),
              onTogglePlayback: () {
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
      expect(visible, isFalse);
      expect(playing, isTrue);
      expect(toggles, 0);
      await tester.tapAt(const Offset(600, 200));
      await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 20));
      expect(playing, isTrue);
      expect(visible, isTrue);
      expect(toggles, 0);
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
    for (final x in [100.0, 700.0]) {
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
  testWidgets('one tap anywhere toggles controls once and never seeks', (
    tester,
  ) async {
    var visible = true;
    final seeks = <Duration>[];
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerTouchSurface(
          onTap: () => visible = !visible,
          onSeekBy: seeks.add,
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    );
    await tester.tapAt(const Offset(600, 200));
    await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 20));
    expect(visible, isFalse);
    expect(seeks, isEmpty);
    await tester.tapAt(const Offset(200, 200));
    await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 20));
    expect(visible, isTrue);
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
    for (final x in [700.0, 100.0, 700.0]) {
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

  testWidgets(
    'double-tap zones are exactly 25 percent, 50 percent, 25 percent',
    (tester) async {
      var controls = 0, toggles = 0;
      final seeks = <Duration>[];
      var playing = true;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => PlayerTouchSurface(
              playing: playing,
              onTap: () => controls++,
              onTogglePlayback: () => setState(() {
                playing = !playing;
                toggles++;
              }),
              onSeekBy: seeks.add,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      );
      for (final x in [199.0, 200.0, 400.0, 599.0, 600.0]) {
        await tester.tapAt(Offset(x, 200));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(Offset(x, 200));
        await tester.pump(const Duration(milliseconds: 180));
        if (x == 200 || x == 599) {
          expect(find.byIcon(Icons.pause), findsOneWidget);
        }
        if (x == 400) expect(find.byIcon(Icons.play_arrow), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
      }
      expect(seeks.map((offset) => offset.inSeconds), [-10, 10]);
      expect(toggles, 3);
      expect(controls, 0);
    },
  );

  for (final width in [568.0, 844.0]) {
    testWidgets(
      'episode swipe requires 40 percent of a $width-wide screen, even at high velocity',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 390));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var next = 0, previous = 0, controls = 0, playback = 0;
        final seeks = <Duration>[];
        await tester.pumpWidget(
          MaterialApp(
            home: PlayerTouchSurface(
              onTap: () => controls++,
              onTogglePlayback: () => playback++,
              onSeekBy: seeks.add,
              onNextEpisode: () async {
                next++;
              },
              onPreviousEpisode: () async {
                previous++;
              },
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        );
        for (final fraction in [-.35, .35]) {
          await tester.flingFrom(
            Offset(width * (fraction < 0 ? .9 : .1), 200),
            Offset(width * fraction, 0),
            2000,
          );
          await tester.pumpAndSettle();
        }
        expect(next, 0);
        expect(previous, 0);
        final drag = await tester.startGesture(Offset(width * .9, 200));
        await drag.moveBy(Offset(-width * .41, 0));
        await tester.pump();
        expect(next, 0, reason: 'Navigation waits for the finger to lift.');
        await drag.up();
        await tester.pumpAndSettle();
        expect(next, 1);
        expect(previous, 0);
        await tester.dragFrom(Offset(width * .1, 200), Offset(width * .41, 0));
        await tester.pumpAndSettle();
        expect(previous, 1);
        expect(next, 1);
        expect(controls, 0);
        expect(playback, 0);
        expect(seeks, isEmpty);
      },
    );
  }

  testWidgets('swipe in an unavailable episode direction does nothing', (
    tester,
  ) async {
    var next = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerTouchSurface(
          onTap: () {},
          onNextEpisode: () async {
            next++;
          },
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    );
    await tester.dragFrom(const Offset(80, 250), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(next, 0);
    await tester.dragFrom(const Offset(720, 250), const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect(next, 1);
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
    var pauses = 0, episodeChanges = 0;
    final seeks = <Duration>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlayerEpisodeBrowser(
            seasons: [
              for (var s = 1; s <= 8; s++)
                PlayerEpisodeSeason(s, [
                  for (var e = 1; e <= 8; e++)
                    PlayerEpisode(
                      id: '$s-$e',
                      streamId: 'stream-$s-$e',
                      number: e,
                      name: 'Episode $e',
                    ),
                ]),
            ],
            activeEpisodeId: null,
            controlsVisible: false,
            enabled: true,
            onSelected: (_) async {},
            onVisibilityChanged: (_) {},
            child: PlayerTouchSurface(
              onTap: () => pauses++,
              onSeekBy: seeks.add,
              onNextEpisode: () async {
                episodeChanges++;
              },
              onPreviousEpisode: () async {
                episodeChanges++;
              },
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
    await tester.drag(
      find.byKey(const Key('episode-seasons')),
      const Offset(-400, 0),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('episode-cards-2')),
      const Offset(-400, 0),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('episode-panel')), findsOneWidget);
    expect(pauses, 0);
    expect(seeks, isEmpty);
    expect(episodeChanges, 0);
  });
}

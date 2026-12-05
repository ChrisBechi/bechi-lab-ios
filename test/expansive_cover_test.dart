import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/expansive_cover.dart';

void main() {
  test('Drive compositions use the same panoramic artwork in both states', () {
    const panorama = '/art/expansive47/a/banner-123.webp';
    expect(expansiveArtwork({'landscape_cover': panorama}), panorama);
    expect(
      expansiveArtwork({
        'drive_source': true,
        'landscape_cover': '/art/custom/title.webp',
      }),
      '/art/custom/title.webp',
    );
    expect(
      expansiveArtwork({'drive_source': true, 'poster': '/poster.webp'}),
      isNull,
    );
    expect(
      expansiveArtwork({'landscape_cover': '/ordinary-still.webp'}),
      isNull,
    );
    expect(
      expansiveArtwork({'drive_source': true, 'landscape_cover': ''}),
      isNull,
    );
  });

  for (final size in [
    const Size(320, 700),
    const Size(390, 844),
    const Size(820, 1180),
  ]) {
    testWidgets('touch reveals panorama at constant height in $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var opened = 0;
      final sources = <String?>[];
      const panorama = '/art/expansive47/test/banner-a.webp';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 180,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  ExpansiveCover(
                    width: 100,
                    artworkHeight: 150,
                    artwork: panorama,
                    onActivate: () => opened++,
                    builder: (source) {
                      sources.add(source);
                      return GestureDetector(
                        onTap: () => opened++,
                        child: const ColoredBox(
                          key: ValueKey('art'),
                          color: Colors.blue,
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 200),
                ],
              ),
            ),
          ),
        ),
      );
      final original = tester.getSize(find.byKey(const ValueKey('art')));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('art'))),
      );
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pump(const Duration(milliseconds: 250));
      final wide = tester.getSize(find.byKey(const ValueKey('art')));
      expect(wide.width, closeTo(150 * 16 / 9, .1));
      expect(wide.height, original.height);
      expect(opened, 0);
      expect(sources.toSet(), {panorama});
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const ValueKey('art'))), original);
      await tester.tap(find.byKey(const ValueKey('art')));
      expect(opened, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'grid expansion leaves neighboring cells and scroll position unchanged',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GridView.count(
              controller: scroll,
              crossAxisCount: 3,
              childAspectRatio: 2 / 3,
              children: List.generate(
                18,
                (index) => ExpansiveCover(
                  width: 130,
                  artworkHeight: 195,
                  artwork: '/art/expansive47/$index/banner.webp',
                  overlay: true,
                  onActivate: () {},
                  builder: (_) => ColoredBox(
                    key: ValueKey('grid-$index'),
                    color: Colors.blue,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final next = tester.getRect(find.byKey(const ValueKey('grid-1')));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('grid-0'))),
      );
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('grid-0')), findsNWidgets(2));
      expect(tester.getRect(find.byKey(const ValueKey('grid-1'))), next);
      expect(scroll.offset, 0);
      final preview = tester.getRect(find.byKey(const ValueKey('grid-0')).last);
      expect(preview.left, greaterThanOrEqualTo(0));
      expect(preview.right, lessThanOrEqualTo(390));
      expect(preview.width, greaterThan(130));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('grid-0')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('missing panoramic artwork preserves the normal card width', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 180,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                ExpansiveCover(
                  width: 100,
                  artworkHeight: 150,
                  artwork: null,
                  onActivate: () {},
                  builder: (_) => const ColoredBox(
                    key: ValueKey('fallback'),
                    color: Colors.blue,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byKey(const ValueKey('fallback'))).width, 100);
    expect(tester.takeException(), isNull);
  });

  testWidgets('focus expands and Enter opens once with reduced motion', (
    tester,
  ) async {
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            disableAnimations: true,
          ),
          child: Scaffold(
            body: SizedBox(
              height: 180,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  ExpansiveCover(
                    width: 100,
                    artworkHeight: 150,
                    artwork: '/art/expansive47/test/banner.webp',
                    onActivate: () => opened++,
                    builder: (_) => const ColoredBox(
                      key: ValueKey('keyboard'),
                      color: Colors.blue,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      tester.getSize(find.byKey(const ValueKey('keyboard'))).width,
      greaterThan(100),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'removing an open grid preview disposes its overlay and animation',
    (tester) async {
      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: shown,
              builder: (context, visible, _) => visible
                  ? SizedBox(
                      width: 100,
                      height: 150,
                      child: ExpansiveCover(
                        width: 100,
                        artworkHeight: 150,
                        artwork: '/art/expansive47/test/banner.webp',
                        overlay: true,
                        onActivate: () {},
                        builder: (_) => const ColoredBox(
                          key: ValueKey('removed'),
                          color: Colors.blue,
                        ),
                      ),
                    )
                  : const Text('Outra tela'),
            ),
          ),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('removed'))),
      );
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('removed')), findsNWidgets(2));
      shown.value = false;
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('removed')), findsNothing);
      expect(find.text('Outra tela'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

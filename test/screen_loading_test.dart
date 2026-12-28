import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/screen_loading.dart';

void main() {
  for (final size in [
    const Size(280, 320),
    const Size(390, 844),
    const Size(1024, 768),
  ]) {
    testWidgets('Distinct loading layouts fit ${size.width}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final geometry = <String>{};
      for (final screen in LoadingScreen.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: ScreenLoading(screen, key: ValueKey(screen))),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull, reason: screen.name);
        expect(find.byKey(ValueKey('skeleton-${screen.name}')), findsOneWidget);
        final sizes = tester.widgetList<SizedBox>(
          find.descendant(
            of: find.byType(ScreenLoading),
            matching: find.byType(SizedBox),
          ),
        );
        geometry.add(
          sizes.map((box) => '${box.width}:${box.height}').join(','),
        );
      }
      expect(geometry.length, LoadingScreen.values.length);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'Pagination keeps the loaded page and adds just one row without filters',
    (tester) async {
      for (final search in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  const SliverToBoxAdapter(child: Text('Já exibido')),
                  SliverToBoxAdapter(
                    child: ScreenLoading.nextRow(search: search),
                  ),
                ],
              ),
            ),
          ),
        );
        expect(find.text('Já exibido'), findsOneWidget);
        final grid = tester.widget<GridView>(find.byType(GridView));
        final layout =
            grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
        expect(
          grid.childrenDelegate.estimatedChildCount,
          layout.crossAxisCount,
        );
        expect(find.byType(Wrap), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );
  testWidgets('Reduced motion leaves loading static and accessible', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(body: ScreenLoading(LoadingScreen.details)),
        ),
      ),
    );
    expect(
      find.bySemanticsLabel('Carregando detalhes do título'),
      findsOneWidget,
    );
    final before = tester.widget<Opacity>(find.byType(Opacity)).opacity;
    await tester.pump(const Duration(seconds: 2));
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, before);
    expect(tester.binding.hasScheduledFrame, isFalse);
    semantics.dispose();
  });
}

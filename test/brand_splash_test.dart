import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/brand_splash.dart';
import 'package:bechi_player_prototype/main.dart';
import 'player_layout_test.dart' show app, save, loadUiFonts;

class StartupApi extends BechiApi {
  final attempts = <Completer<bool>>[];
  @override
  Future<bool> restore() {
    final pending = Completer<bool>();
    attempts.add(pending);
    return pending.future;
  }
}

void main() {
  setUpAll(loadUiFonts);
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(820, 1180),
  ]) {
    testWidgets('branded startup fits $size and uses bundled assets', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(app(const BrandSplash()));
      await tester.runAsync(() async {
        final context = tester.element(find.byType(BrandSplash));
        await precacheImage(
          const AssetImage('assets/brand/loading-logo-v1.png'),
          context,
        );
        await precacheImage(
          const AssetImage('assets/brand/splash-background-v1.png'),
          context,
        );
      });
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.bySemanticsLabel('Bechi Flix'), findsOneWidget);
      expect(find.text('Carregando…'), findsOneWidget);
      final images = tester.widgetList<Image>(find.byType(Image)).toList();
      expect(images, hasLength(2));
      expect(images.first.fit, BoxFit.cover);
      expect(
        (images.last.image as ResizeImage).imageProvider,
        const AssetImage('assets/brand/loading-logo-v1.png'),
      );
      expect(tester.takeException(), isNull);
      await save(tester, 'splash-${size.width.toInt()}');
    });
  }
  testWidgets('reduced motion leaves the brand at its final size', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        const MediaQuery(
          data: MediaQueryData(size: Size(390, 844), disableAnimations: true),
          child: BrandSplash(),
        ),
      ),
    );
    final animation = tester.widget<TweenAnimationBuilder<double>>(
      find.byType(TweenAnimationBuilder<double>),
    );
    expect(animation.duration, Duration.zero);
    expect(tester.takeException(), isNull);
  });
  testWidgets('network failure shows a usable retry on a small display', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var retried = false;
    await tester.pumpWidget(
      app(
        BrandSplash(failed: true, onRetry: () => retried = true),
        scale: 1.25,
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Não foi possível conectar'), findsOneWidget);
    expect(find.text('Carregando…'), findsNothing);
    await tester.tap(find.text('Tentar novamente'));
    expect(retried, isTrue);
    expect(tester.takeException(), isNull);
    await save(tester, 'splash-offline');
  });
  testWidgets('startup leaves the splash as soon as restore completes', (
    tester,
  ) async {
    final api = StartupApi();
    await tester.pumpWidget(BechiNativeApp(api: api));
    await tester.pump();
    expect(find.byType(BrandSplash), findsOneWidget);
    expect(api.attempts, hasLength(1));
    api.attempts.single.complete(false);
    await tester.pump();
    await tester.pump();
    expect(find.byType(NativeLogin), findsOneWidget);
    expect(find.byType(BrandSplash), findsNothing);
  });
  testWidgets(
    'startup retry repeats initialization and keeps the normal login flow',
    (tester) async {
      final api = StartupApi();
      await tester.pumpWidget(BechiNativeApp(api: api));
      await tester.pump();
      api.attempts.single.completeError(
        const ApiFailure('NETWORK', 'Indisponível'),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Não foi possível conectar'), findsOneWidget);
      await tester.tap(find.text('Tentar novamente'));
      await tester.pump();
      expect(api.attempts, hasLength(2));
      expect(find.text('Carregando…'), findsOneWidget);
      api.attempts.last.complete(false);
      await tester.pump();
      await tester.pump();
      expect(find.byType(NativeLogin), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

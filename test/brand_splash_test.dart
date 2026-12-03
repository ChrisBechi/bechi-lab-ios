import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/brand_splash.dart';
import 'package:bechi_player_prototype/main.dart';
import 'package:bechi_player_prototype/account_vault.dart';
import 'package:bechi_player_prototype/accounts_page.dart';
import 'native_source_test.dart' show MemorySessionStore;
import 'player_layout_test.dart' show app, save, loadUiFonts;

class SlowAccounts implements AccountStore {
  final attempts = <Completer<String?>>[];
  @override
  Future<String?> read(String key) {
    final pending = Completer<String?>();
    attempts.add(pending);
    return pending.future;
  }

  @override
  Future<void> write(String key, String value) async {}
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
          const AssetImage('assets/brand/loading-logo-v2.png'),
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
        const AssetImage('assets/brand/loading-logo-v2.png'),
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
  testWidgets(
    'startup shows the accounts as soon as secure storage completes',
    (tester) async {
      final store = SlowAccounts();
      final api = BechiApi(store: MemorySessionStore());
      await tester.pumpWidget(BechiNativeApp(api: api, accountStore: store));
      await tester.pump();
      expect(find.byType(BrandSplash), findsOneWidget);
      expect(store.attempts, hasLength(1));
      store.attempts.single.complete(null);
      await tester.pump();
      await tester.pump();
      expect(find.byType(AccountsPage), findsOneWidget);
      expect(find.byType(BrandSplash), findsNothing);
    },
  );
  testWidgets(
    'startup retry repeats initialization and keeps the normal login flow',
    (tester) async {
      final store = SlowAccounts();
      final api = BechiApi(store: MemorySessionStore());
      await tester.pumpWidget(BechiNativeApp(api: api, accountStore: store));
      await tester.pump();
      store.attempts.single.completeError(
        const ApiFailure('NETWORK', 'Indisponível'),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Não foi possível conectar'), findsOneWidget);
      await tester.tap(find.text('Tentar novamente'));
      await tester.pump();
      expect(store.attempts, hasLength(2));
      expect(find.text('Carregando…'), findsOneWidget);
      store.attempts.last.complete(null);
      await tester.pump();
      await tester.pump();
      expect(find.byType(AccountsPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

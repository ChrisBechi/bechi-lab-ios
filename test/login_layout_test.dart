import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Login mantém a logo inteira e o botão acessível com teclado', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.view.viewInsets = const FakeViewPadding(bottom: 270);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: NativeLogin(api: BechiApi(), onLogin: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    final logo = tester.widget<Image>(find.byKey(const Key('login-logo')));
    expect(logo.fit, BoxFit.contain);
    expect(
      find.ancestor(
        of: find.byKey(const Key('login-logo')),
        matching: find.byType(OverflowBox),
      ),
      findsNothing,
    );
    await tester.ensureVisible(find.text('Entrar'));
    expect(find.text('Entrar').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

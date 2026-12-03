import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/login_artwork.dart';
import 'package:bechi_player_prototype/login_page.dart';
import 'package:bechi_player_prototype/login_posters.dart';
import 'package:bechi_player_prototype/server_connection.dart';
import 'player_layout_test.dart' show loadUiFonts;

class ArtworkMemory implements LoginArtworkStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String origin) async => values[origin];
  @override
  Future<void> write(String origin, String value) async {
    values[origin] = value;
  }
}

class LoginTestApi extends BechiApi {
  String? email, password;
  Completer<void>? pending;
  bool reject = false;
  @override
  Future<void> login(String email, String password) async {
    this.email = email;
    this.password = password;
    if (pending != null) await pending!.future;
    if (reject) throw const ApiFailure('ACCESS', 'E-mail ou senha incorretos.');
  }
}

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  if (!const bool.fromEnvironment('BECHI_CAPTURE_UI')) return;
  await tester.pump();
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final folder = Directory('.local/login36')..createSync(recursive: true);
    await File(
      '${folder.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadUiFonts();
    final config = File('.dart_tool/package_config.json').absolute;
    final packages =
        (jsonDecode(await config.readAsString()) as Map)['packages'] as List;
    final root = config.uri.resolve(
      packages.singleWhere((p) => p['name'] == 'cupertino_icons')['rootUri'],
    );
    final loader = FontLoader('packages/cupertino_icons/CupertinoIcons');
    loader.addFont(
      File.fromUri(
        Uri.parse('${root.toString()}/assets/CupertinoIcons.ttf'),
      ).readAsBytes().then(ByteData.sublistView),
    );
    await loader.load();
  });
  for (final config in [
    (const Size(320, 568), TargetPlatform.iOS, 1.0),
    (const Size(390, 844), TargetPlatform.iOS, 1.0),
    (const Size(390, 844), TargetPlatform.android, 1.0),
    (const Size(820, 1180), TargetPlatform.iOS, 1.0),
    (const Size(320, 568), TargetPlatform.iOS, 1.8),
  ]) {
    testWidgets(
      'clean login fits ${config.$1} ${config.$2} scale ${config.$3}',
      (tester) async {
        await tester.binding.setSurfaceSize(config.$1);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final key = GlobalKey(), api = LoginTestApi();
        addTearDown(api.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: Brightness.dark,
              fontFamily: 'Roboto',
              platform: config.$2,
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(config.$3)),
              child: child!,
            ),
            home: RepaintBoundary(
              key: key,
              child: ServerScope(
                connection: ServerConnection(),
                openSettings: () {},
                child: NativeLogin(
                  api: api,
                  onLogin: () {},
                  artwork: LoginArtworkController(store: ArtworkMemory()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final context = tester.element(find.byType(NativeLogin));
          await Future.wait([
            for (final poster in loginPosters)
              precacheImage(AssetImage(poster.art), context),
            precacheImage(
              const AssetImage('assets/brand/loading-logo-v2.png'),
              context,
            ),
          ]);
        });
        await tester.pumpAndSettle();
        expect(find.byType(AppBar), findsNothing);
        expect(tester.getSize(find.byType(LoginPosterWall)), config.$1);
        final form = tester.getRect(find.byKey(const Key('login-form')));
        expect(form.center.dx, closeTo(config.$1.width / 2, 1));
        if (form.height + 48 <= config.$1.height) {
          expect(form.center.dy, closeTo(config.$1.height / 2, 1));
        }
        expect(
          tester.widget<Image>(find.byKey(const Key('login-logo'))).fit,
          BoxFit.contain,
        );
        await capture(
          tester,
          key,
          'login-${config.$1.width.toInt()}-${config.$2.name}-${config.$3}',
        );
        await tester.ensureVisible(find.text('Entrar'));
        expect(find.text('Entrar').hitTestable(), findsOneWidget);
        expect(find.text('Servidor: Online'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'login keeps native actions, exact credentials and useful errors',
    (tester) async {
      final api = LoginTestApi()..reject = true;
      addTearDown(api.dispose);
      var loggedIn = 0, settings = 0;
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark().copyWith(platform: TargetPlatform.iOS),
          home: ServerScope(
            connection: ServerConnection(mode: ServerMode.local),
            openSettings: () => settings++,
            child: NativeLogin(
              api: api,
              onLogin: () => loggedIn++,
              artwork: LoginArtworkController(store: ArtworkMemory()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoButton), findsOneWidget);
      await tester.tap(find.text('Entrar'));
      await tester.pump();
      expect(find.text('Informe seu e-mail e sua senha.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('login-email')),
        ' test@example.invalid ',
      );
      await tester.enterText(
        find.byKey(const Key('login-password')),
        '  example password  ',
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('login-password')))
            .obscureText,
        isTrue,
      );
      await tester.tap(find.byKey(const Key('login-password-visibility')));
      await tester.pump();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('login-password')))
            .obscureText,
        isFalse,
      );
      await tester.ensureVisible(find.text('Entrar'));
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(api.password, '  example password  ');
      expect(loggedIn, 0);
      expect(find.text('E-mail ou senha incorretos.'), findsOneWidget);
      await tester.ensureVisible(find.text('Servidor: Local'));
      await tester.tap(find.text('Servidor: Local'));
      expect(settings, 1);
      api.reject = false;
      api.pending = Completer<void>();
      await tester.ensureVisible(find.text('Entrar'));
      await tester.tap(find.text('Entrar'));
      await tester.pump();
      expect(find.text('Entrando…'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(const Key('login-email'))).enabled,
        isFalse,
      );
      api.pending!.complete();
      await tester.pumpAndSettle();
      expect(loggedIn, 1);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('login-password')))
            .controller!
            .text,
        isEmpty,
      );
    },
  );
}

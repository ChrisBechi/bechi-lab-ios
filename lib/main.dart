import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'catalog.dart';
import 'web_mobile_style.dart';
import 'package:media_kit/media_kit.dart';
import 'bechi_api.dart';
import 'brand_splash.dart';
import 'login_page.dart';
import 'login_artwork.dart';
export 'login_page.dart' show NativeLogin;
import 'server_connection.dart';
import 'server_settings.dart';
import 'dart:async';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
  ]);
  MediaKit.ensureInitialized();
  runApp(const BechiNativeApp());
}

class BechiNativeApp extends StatefulWidget {
  const BechiNativeApp({
    super.key,
    this.api,
    this.connectionStore,
    this.apiFactory,
    this.connectionCheck = checkServerConnection,
  });
  final BechiApi? api;
  final ConnectionStore? connectionStore;
  final BechiApi Function(ServerConnection)? apiFactory;
  final Future<void> Function(ServerConnection) connectionCheck;
  @override
  State<BechiNativeApp> createState() => _BechiNativeAppState();
}

class _BechiNativeAppState extends State<BechiNativeApp> {
  late BechiApi api;
  final loginArtwork = LoginArtworkController();
  late Future<bool> restored;
  late final connectionStore =
      widget.connectionStore ?? NativeConnectionStore();
  GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  BechiApi createApi(ServerConnection connection) =>
      widget.apiFactory?.call(connection) ?? BechiApi(connection: connection);
  @override
  void initState() {
    super.initState();
    api = widget.api ?? BechiApi();
    restored = initialize();
  }

  Future<bool> initialize() async {
    if (widget.api == null) {
      final connection = await connectionStore.read();
      if (!mounted) return false;
      final old = api;
      setState(() => api = createApi(connection));
      old.dispose();
    }
    final authenticated = await api.restore();
    if (authenticated) unawaited(loginArtwork.refresh(api));
    return authenticated;
  }

  void openServerSettings() {
    final context = navigatorKey.currentContext;
    final navigator = navigatorKey.currentState;
    if (context == null || navigator == null) return;
    Widget page(BuildContext _) => ServerSettingsPage(
      connection: api.connection,
      onApply: applyConnection,
      check: widget.connectionCheck,
    );
    navigator.push(
      Theme.of(context).platform == TargetPlatform.iOS
          ? CupertinoPageRoute<void>(builder: page)
          : MaterialPageRoute<void>(builder: page),
    );
  }

  Future<void> applyConnection(ServerConnection connection) async {
    try {
      await connectionStore.write(connection);
    } catch (_) {
      throw const FormatException(
        'NÃ£o foi possÃ­vel salvar a conexÃ£o neste aparelho. Tente novamente.',
      );
    }
    final previous = api;
    await previous.closeSessions();
    if (!mounted) return;
    setState(() {
      api = createApi(connection);
      navigatorKey = GlobalKey<NavigatorState>();
      restored = api.restore();
    });
    previous.dispose();
  }

  @override
  void dispose() {
    final previous = api;
    unawaited(previous.closeSessions().whenComplete(previous.dispose));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Bechi Flix',
    navigatorKey: navigatorKey,
    builder: (_, child) => ServerScope(
      connection: api.connection,
      openSettings: openServerSettings,
      child: LoginArtworkScope(controller: loginArtwork, child: child!),
    ),
    locale: const Locale('pt', 'BR'),
    supportedLocales: const [Locale('pt', 'BR')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      colorSchemeSeed: Colors.lightBlue,
      scaffoldBackgroundColor: MobileLayout.background,
      fontFamily: 'Arial',
      fontFamilyFallback: const ['Helvetica', 'Roboto', 'sans-serif'],
      appBarTheme: const AppBarTheme(
        backgroundColor: MobileLayout.background,
        toolbarHeight: 50,
        scrolledUnderElevation: 0,
      ),
      textTheme: const TextTheme(
        bodyMedium: TextStyle(fontSize: 14, height: 1.4),
        bodySmall: TextStyle(fontSize: 12, height: 1.4),
      ),

      useMaterial3: true,
    ),
    home: FutureBuilder<bool>(
      future: restored,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return BrandSplash(onSettings: openServerSettings);
        }
        if (snapshot.hasError) {
          return BrandSplash(
            failed: true,
            onSettings: openServerSettings,
            onRetry: () => setState(() {
              restored = api.restore();
            }),
          );
        }
        return api.authenticated
            ? CatalogHome(
                api: api,
                onLogout: () async {
                  await api.logout();
                  setState(() {});
                },
              )
            : NativeLogin(
                api: api,
                artwork: loginArtwork,
                onLogin: () {
                  unawaited(loginArtwork.refresh(api));
                  setState(() {});
                },
              );
      },
    ),
  );
}

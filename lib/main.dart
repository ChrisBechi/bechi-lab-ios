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
import 'account_vault.dart';
import 'accounts_page.dart';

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
    this.accountStore,
  });
  final BechiApi? api;
  final ConnectionStore? connectionStore;
  final BechiApi Function(ServerConnection)? apiFactory;
  final Future<void> Function(ServerConnection) connectionCheck;
  final AccountStore? accountStore;
  @override
  State<BechiNativeApp> createState() => _BechiNativeAppState();
}

class _BechiNativeAppState extends State<BechiNativeApp> {
  late BechiApi api;
  final loginArtwork = LoginArtworkController();
  late Future<bool> restored;
  late final vault = AccountVault(
    store: widget.accountStore ?? const SecureAccountStore(),
  );
  List<SavedAccount> accounts = [];
  bool entered = false, adding = false, accountBusy = false;
  String? accountError, activeAccount;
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
    return loadAccounts();
  }

  Future<bool> loadAccounts() async {
    final entries = await vault.load(
      api.origin,
      legacyToken: await api.store.read(),
    );
    if (mounted) setState(() => accounts = entries);
    return true;
  }

  Future<void> chooseAccount(SavedAccount account) async {
    if (accountBusy) return;
    setState(() {
      accountBusy = true;
      accountError = null;
    });
    final previous = api;
    await previous.closeSessions();
    final next = createApi(previous.connection);
    try {
      await next.store.write(account.token);
      if (!await next.restore()) {
        throw const ApiFailure(
          'CREDENTIALS',
          'Entre novamente para renovar esta conta.',
          status: 401,
        );
      }
      if (!mounted) {
        next.dispose();
        return;
      }
      setState(() {
        api = next;
        entered = true;
        adding = false;
        activeAccount = account.id;
        navigatorKey = GlobalKey<NavigatorState>();
      });
      previous.dispose();
      unawaited(loginArtwork.refresh(api));
    } catch (e) {
      next.dispose();
      if (mounted) {
        setState(
          () => accountError = e is ApiFailure
              ? e.message
              : 'Não foi possível abrir esta conta. Tente novamente.',
        );
      }
    } finally {
      if (mounted) setState(() => accountBusy = false);
    }
  }

  Future<void> showAccounts({bool add = false}) async {
    final previous = api;
    await previous.closeSessions();
    if (!mounted) return;
    final next = createApi(previous.connection);
    setState(() {
      api = next;
      entered = false;
      adding = add;
      accountError = null;
      navigatorKey = GlobalKey<NavigatorState>();
      restored = loadAccounts();
    });
    previous.dispose();
  }

  Future<void> rememberAccount() async {
    setState(() => accountBusy = true);
    try {
      final token = await api.store.read(), email = api.signedInEmail;
      if (token == null || email == null) {
        throw const ApiFailure(
          'SESSION',
          'Entre novamente para salvar sua conta.',
        );
      }
      try {
        await api.personal.refresh();
      } on ApiFailure {
        /* Keep a valid login if profile metadata is temporarily unavailable. */
      }
      final principal =
          api.personal.profiles
                  .where((p) => p['is_default'] == true)
                  .firstOrNull?['id']
              as String?;
      await vault.save(
        api.origin,
        SavedAccount(
          id: email,
          label: email,
          email: email,
          token: token,
          accountKey: principal,
        ),
      );
      if (!mounted) return;
      setState(() {
        entered = true;
        adding = false;
        activeAccount = email;
      });
      unawaited(loginArtwork.refresh(api));
    } catch (e) {
      if (mounted) {
        setState(() {
          adding = false;
          accountError = e is ApiFailure
              ? e.message
              : 'Não foi possível salvar esta conta no aparelho.';
        });
      }
    } finally {
      if (mounted) setState(() => accountBusy = false);
    }
  }

  Future<void> removeAccount(SavedAccount account) async {
    final context = navigatorKey.currentContext;
    if (context == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remover deste aparelho?'),
        content: Text(
          'Você precisará entrar novamente para usar ${account.label} neste aparelho.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await vault.remove(api.origin, account.id);
    if (await api.store.read() == account.token) await api.store.write(null);
    await loadAccounts();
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
      entered = false;
      adding = false;
      activeAccount = null;
      navigatorKey = GlobalKey<NavigatorState>();
      restored = loadAccounts();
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
      child: AccountSelectionScope(
        open: () => unawaited(showAccounts()),
        child: LoginArtworkScope(controller: loginArtwork, child: child!),
      ),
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
              restored = initialize();
            }),
          );
        }
        if (adding && accountBusy) return const BrandSplash();
        if (!entered && !adding) {
          return AccountsPage(
            accounts: accounts,
            busy: accountBusy,
            error: accountError,
            onSelect: (a) => unawaited(chooseAccount(a)),
            onAdd: () => unawaited(showAccounts(add: true)),
            onRemove: (a) => unawaited(removeAccount(a)),
          );
        }
        return entered && api.authenticated
            ? CatalogHome(
                api: api,
                onLogout: () async {
                  await api.logout();
                  if (activeAccount != null) {
                    await vault.remove(api.origin, activeAccount!);
                  }
                  await showAccounts();
                },
              )
            : NativeLogin(
                api: api,
                artwork: loginArtwork,
                onBack: () => unawaited(showAccounts()),
                onLogin: () => unawaited(rememberAccount()),
              );
      },
    ),
  );
}

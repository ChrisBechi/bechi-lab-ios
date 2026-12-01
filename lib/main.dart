import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'catalog.dart';
import 'web_mobile_style.dart';
import 'package:media_kit/media_kit.dart';
import 'bechi_api.dart';
import 'brand_splash.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
  ]);
  MediaKit.ensureInitialized();
  runApp(const BechiNativeApp());
}

class BechiNativeApp extends StatefulWidget {
  const BechiNativeApp({super.key, this.api});
  final BechiApi? api;
  @override
  State<BechiNativeApp> createState() => _BechiNativeAppState();
}

class _BechiNativeAppState extends State<BechiNativeApp> {
  late final api = widget.api ?? BechiApi();
  late Future<bool> restored = api.restore();
  @override
  void dispose() {
    api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Bechi Flix',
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
          return const BrandSplash();
        }
        if (snapshot.hasError) {
          return BrandSplash(
            failed: true,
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
            : NativeLogin(api: api, onLogin: () => setState(() {}));
      },
    ),
  );
}

class NativeLogin extends StatefulWidget {
  const NativeLogin({super.key, required this.api, required this.onLogin});
  final BechiApi api;
  final VoidCallback onLogin;
  @override
  State<NativeLogin> createState() => _NativeLoginState();
}

class _NativeLoginState extends State<NativeLogin> {
  final email = TextEditingController(), password = TextEditingController();
  bool busy = false;
  String? error;
  Future<void> login() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.login(email.text, password.text);
      password.clear();
      if (mounted) widget.onLogin();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is ApiFailure
              ? e.message
              : 'Não foi possível entrar. Confira sua conexão.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Widget credential(
    String label,
    TextEditingController controller,
    bool secret,
  ) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: const BorderSide(color: Color(0xff35404e)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Color(0xffdce5ee),
          ),
        ),
        const SizedBox(height: 7),
        TextField(
          key: Key(secret ? 'login-password' : 'login-email'),
          controller: controller,
          obscureText: secret,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: secret
              ? TextInputType.visiblePassword
              : TextInputType.emailAddress,
          autofillHints: [
            secret ? AutofillHints.password : AutofillHints.username,
          ],
          textInputAction: secret ? TextInputAction.done : TextInputAction.next,
          onSubmitted: secret ? (_) => login() : null,
          style: const TextStyle(fontSize: 16),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xff0d131b),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 13,
              vertical: 13,
            ),
            enabledBorder: border,
            focusedBorder: border.copyWith(
              borderSide: const BorderSide(color: Color(0xff7ccfff), width: 2),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -.8),
            radius: .9,
            colors: [Color(0xff13283c), MobileLayout.background],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
              child: Container(
                width: 410,
                padding: EdgeInsets.all((width * .05).clamp(22.0, 36.0)),
                decoration: BoxDecoration(
                  color: const Color(0xff111821),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: Colors.white10),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Image.asset(
                        'assets/bechi-flix.webp',
                        width: 145,
                        height: 90,
                        fit: BoxFit.contain,
                        semanticLabel: 'Bechi Flix',
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Entrar no Bechi Flix',
                      style: TextStyle(
                        fontSize: (width * .06).clamp(23.0, 29.0),
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.7,
                      ),
                    ),
                    const SizedBox(height: 22),
                    credential('E-mail', email, false),
                    const SizedBox(height: 16),
                    credential('Senha', password, true),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          error!,
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                      ),
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xffedf6ff),
                          foregroundColor: const Color(0xff0e1a26),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        onPressed: busy ? null : login,
                        child: Text(
                          busy ? 'Entrando…' : 'Entrar',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

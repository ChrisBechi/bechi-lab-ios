import 'dart:math' as math;
import 'package:flutter/cupertino.dart' show CupertinoIcons, CupertinoButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'bechi_api.dart';
import 'login_artwork.dart';
import 'login_posters.dart';
import 'server_connection.dart';

class NativeLogin extends StatefulWidget {
  const NativeLogin({
    super.key,
    required this.api,
    required this.onLogin,
    this.artwork,
    this.onBack,
  });
  final BechiApi api;
  final VoidCallback onLogin;
  final VoidCallback? onBack;
  final LoginArtworkController? artwork;
  @override
  State<NativeLogin> createState() => _NativeLoginState();
}

class _NativeLoginState extends State<NativeLogin> {
  final email = TextEditingController(), password = TextEditingController();
  final passwordFocus = FocusNode();
  late Future<List<LoginPoster>> posters =
      (widget.artwork ?? LoginArtworkController()).load(widget.api.origin);
  bool busy = false, passwordVisible = false;
  String? error;

  @override
  void didUpdateWidget(covariant NativeLogin oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api.origin != widget.api.origin) {
      posters = (widget.artwork ?? LoginArtworkController()).load(
        widget.api.origin,
      );
    }
  }

  Future<void> login() async {
    if (busy) return;
    if (email.text.trim().isEmpty || password.text.isEmpty) {
      setState(() => error = 'Informe seu e-mail e sua senha.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.login(email.text, password.text);
      TextInput.finishAutofillContext();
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
    passwordFocus.dispose();
    super.dispose();
  }

  Widget _field(String label, TextEditingController controller, bool secret) {
    final apple = Theme.of(context).platform == TargetPlatform.iOS;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0x263E5369)),
    );
    return TextField(
      key: Key(secret ? 'login-password' : 'login-email'),
      controller: controller,
      focusNode: secret ? passwordFocus : null,
      obscureText: secret && !passwordVisible,
      enabled: !busy,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: secret
          ? TextInputType.visiblePassword
          : TextInputType.emailAddress,
      autofillHints: [secret ? AutofillHints.password : AutofillHints.username],
      textInputAction: secret ? TextInputAction.done : TextInputAction.next,
      onSubmitted: secret
          ? (_) => login()
          : (_) => passwordFocus.requestFocus(),
      style: const TextStyle(fontSize: 16, color: Colors.white, height: 1.3),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Color(0xff91A0B1), fontSize: 14),
        floatingLabelStyle: const TextStyle(
          color: Color(0xff8FD9FF),
          fontSize: 13,
        ),
        prefixIcon: Icon(
          secret
              ? (apple ? CupertinoIcons.lock : Icons.lock_outline_rounded)
              : (apple ? CupertinoIcons.mail : Icons.mail_outline_rounded),
          size: 19,
          color: const Color(0xff8090A2),
        ),
        suffixIcon: secret
            ? IconButton(
                key: const Key('login-password-visibility'),
                tooltip: passwordVisible ? 'Ocultar senha' : 'Mostrar senha',
                onPressed: busy
                    ? null
                    : () => setState(() => passwordVisible = !passwordVisible),
                icon: Icon(
                  apple
                      ? (passwordVisible
                            ? CupertinoIcons.eye_slash
                            : CupertinoIcons.eye)
                      : (passwordVisible
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined),
                  size: 21,
                  color: const Color(0xffA6B6C8),
                ),
              )
            : null,
        filled: true,
        fillColor: const Color(0xE618202B),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
        enabledBorder: border,
        disabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: const BorderSide(color: Color(0xff77CFFF), width: 1.3),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context), width = media.size.width;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: const Color(0xff090D13),
      ),
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: const Color(0xff090D13),
        body: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(
              child: RepaintBoundary(
                child: FutureBuilder<List<LoginPoster>>(
                  future: posters,
                  builder: (_, snapshot) =>
                      LoginPosterWall(posters: snapshot.data ?? const []),
                ),
              ),
            ),
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xAA082C56),
                      Color(0xC0082343),
                      Color(0xC6071C38),
                    ],
                    stops: [0, .5, 1],
                  ),
                ),
              ),
            ),
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.center,
                    radius: .9,
                    colors: [Color(0xA006152C), Colors.transparent],
                  ),
                ),
              ),
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final available = bounds.maxHeight - media.viewInsets.bottom;
                  return SingleChildScrollView(
                    key: const Key('login-scroll'),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                      width < 360 ? 22 : 28,
                      0,
                      width < 360 ? 22 : 28,
                      media.viewInsets.bottom,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: math.max(0, available),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const SizedBox(height: 24),
                          ConstrainedBox(
                            key: const Key('login-form'),
                            constraints: const BoxConstraints(maxWidth: 390),
                            child: AutofillGroup(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Align(
                                    alignment: Alignment.center,
                                    child: Image.asset(
                                      'assets/brand/loading-logo-v2.png',
                                      key: const Key('login-logo'),
                                      width: width < 360 ? 112 : 130,
                                      height: width < 360 ? 50 : 58,
                                      fit: BoxFit.contain,
                                      cacheWidth: 390,
                                      semanticLabel: 'Bechi Flix',
                                    ),
                                  ),
                                  const SizedBox(height: 22),
                                  Text(
                                    'Sua próxima história.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: width < 360 ? 26 : 30,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -.9,
                                      height: 1.1,
                                    ),
                                  ),
                                  const SizedBox(height: 9),
                                  const Text(
                                    'Entre e continue de onde parou.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Color(0xffA4ADB9),
                                      fontSize: 14,
                                      height: 1.4,
                                    ),
                                  ),
                                  const SizedBox(height: 26),
                                  _field('E-mail', email, false),
                                  const SizedBox(height: 12),
                                  _field('Senha', password, true),
                                  if (error != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: Semantics(
                                        liveRegion: true,
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Padding(
                                              padding: EdgeInsets.only(
                                                top: 1,
                                                right: 7,
                                              ),
                                              child: Icon(
                                                Icons.error_outline_rounded,
                                                color: Color(0xffFFAAA5),
                                                size: 17,
                                              ),
                                            ),
                                            Expanded(
                                              child: Text(
                                                error!,
                                                style: const TextStyle(
                                                  color: Color(0xffFFAAA5),
                                                  fontSize: 13,
                                                  height: 1.4,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 20),
                                  SizedBox(
                                    height: 52,
                                    child:
                                        Theme.of(context).platform ==
                                            TargetPlatform.iOS
                                        ? CupertinoButton(
                                            color: const Color(0xff9CDFFF),
                                            disabledColor: const Color(
                                              0xff273848,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            padding: EdgeInsets.zero,
                                            onPressed: busy ? null : login,
                                            child: _submit(),
                                          )
                                        : FilledButton(
                                            style: FilledButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xff9CDFFF,
                                              ),
                                              foregroundColor: const Color(
                                                0xff082437,
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                              ),
                                            ),
                                            onPressed: busy ? null : login,
                                            child: _submit(),
                                          ),
                                  ),
                                  if (widget.onBack != null)
                                    TextButton.icon(
                                      onPressed: busy ? null : widget.onBack,
                                      icon: const Icon(
                                        Icons.arrow_back,
                                        size: 18,
                                      ),
                                      label: const Text('Voltar às contas'),
                                    ),
                                  if (ServerScope.maybeOf(context)
                                      case final server?) ...[
                                    const SizedBox(height: 18),
                                    Center(
                                      child: TextButton.icon(
                                        key: const Key('login-server-settings'),
                                        style: TextButton.styleFrom(
                                          foregroundColor: const Color(
                                            0xff8B9BAE,
                                          ),
                                          textStyle: const TextStyle(
                                            fontSize: 12,
                                          ),
                                        ),
                                        onPressed: busy
                                            ? null
                                            : server.openSettings,
                                        icon: Icon(
                                          server.connection.isLocal
                                              ? Icons.computer_rounded
                                              : Icons.cloud_outlined,
                                          size: 16,
                                        ),
                                        label: Text(
                                          'Servidor: ${server.connection.label}',
                                          style: TextStyle(
                                            fontFamily: Theme.of(
                                              context,
                                            ).textTheme.bodyMedium?.fontFamily,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _submit() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      if (busy)
        const Padding(
          padding: EdgeInsets.only(right: 9),
          child: SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator.adaptive(strokeWidth: 2),
          ),
        ),
      Text(
        busy ? 'Entrando…' : 'Entrar',
        style: TextStyle(
          color: Color(0xff082437),
          fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
      if (!busy)
        const Padding(
          padding: EdgeInsets.only(left: 9),
          child: Icon(
            Icons.arrow_forward_rounded,
            color: Color(0xff082437),
            size: 19,
          ),
        ),
    ],
  );
}

class LoginPosterWall extends StatelessWidget {
  const LoginPosterWall({super.key, this.posters = const []});
  final List<LoginPoster> posters;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final width = (bounds.maxWidth / 3.1).clamp(112.0, 190.0),
          height = width * 1.48;
      const gap = 7.0;
      final columns =
          ((bounds.maxWidth + bounds.maxHeight * .22) / (width + gap)).ceil() +
          2;
      final rows =
          ((bounds.maxHeight + bounds.maxWidth * .22) / (height + gap)).ceil() +
          2;
      final selected = [...posters, ...loginPosters];
      return ClipRect(
        child: OverflowBox(
          maxWidth: columns * (width + gap),
          minWidth: columns * (width + gap),
          maxHeight: rows * (height + gap),
          minHeight: rows * (height + gap),
          child: Transform.rotate(
            angle: -.15,
            child: SizedBox(
              width: columns * (width + gap),
              height: rows * (height + gap),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var column = 0; column < columns; column++)
                    Transform.translate(
                      offset: Offset(0, column.isOdd ? -height * .34 : 0),
                      child: Column(
                        children: [
                          for (var row = 0; row < rows; row++)
                            Padding(
                              padding: const EdgeInsets.all(gap / 2),
                              child: SizedBox(
                                width: width,
                                height: height,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: _poster(
                                    context,
                                    selected[(row * columns + column) %
                                        selected.length],
                                    loginPosters[(row * columns + column) %
                                        loginPosters.length],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
  Widget _poster(
    BuildContext context,
    LoginPoster poster,
    LoginPoster fallback,
  ) {
    Widget asset(LoginPoster p) => Image.asset(
      p.art,
      fit: BoxFit.cover,
      cacheWidth: 300,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xff142330)),
    );
    if (poster.asset) return asset(poster);
    final uri = (ServerScope.maybeOf(context)?.connection ?? ServerConnection())
        .artworkUri(poster.art);
    if (uri == null) return asset(fallback);
    return Image.network(
      uri.toString(),
      fit: BoxFit.cover,
      cacheWidth: 300,
      excludeFromSemantics: true,
      frameBuilder: (_, child, frame, synchronous) =>
          frame != null || synchronous ? child : asset(fallback),
      errorBuilder: (_, _, _) => asset(fallback),
    );
  }
}

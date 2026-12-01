import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The platform launch screens show the same mark before Flutter's first frame.
/// This surface stays only while the real session initialization is pending.
class BrandSplash extends StatelessWidget {
  const BrandSplash({super.key, this.failed = false, this.onRetry});
  final bool failed;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final markSize = (media.size.width * .42).clamp(144.0, 184.0);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: const Color(0xff0c1015),
      ),
      child: Scaffold(
        backgroundColor: const Color(0xff0c1015),
        body: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(
              child: Image.asset(
                'assets/brand/splash-background-v1.png',
                fit: BoxFit.cover,
                cacheWidth: (media.size.width * media.devicePixelRatio)
                    .clamp(320, 941)
                    .round(),
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    const ColoredBox(color: Color(0xff0c1015)),
              ),
            ),
            SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: .94, end: 1),
                        duration: media.disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 360),
                        curve: Curves.easeOutCubic,
                        child: Container(
                          width: markSize,
                          height: markSize,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(markSize * .2),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x182b9be8),
                                blurRadius: 44,
                                spreadRadius: 5,
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(markSize * .2),
                            child: Image.asset(
                              'assets/brand/app-icon-v1.png',
                              cacheWidth: 552,
                              semanticLabel: 'Bechi Flix',
                            ),
                          ),
                        ),
                        builder: (_, value, child) => Transform.scale(
                          scale: value,
                          child: Opacity(opacity: value, child: child),
                        ),
                      ),
                      const SizedBox(height: 24),
                      if (failed) ...[
                        const Icon(
                          Icons.wifi_off_rounded,
                          size: 22,
                          color: Color(0xff9fd8f5),
                        ),
                        const SizedBox(height: 9),
                        const Text(
                          'Não foi possível conectar',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Confira sua conexão e tente novamente.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xffa6b7c8),
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: onRetry,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('Tentar novamente'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xff9cdfff),
                            side: const BorderSide(color: Color(0xff355770)),
                          ),
                        ),
                      ] else
                        Semantics(
                          liveRegion: true,
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox.square(
                                dimension: 15,
                                child: CircularProgressIndicator.adaptive(
                                  strokeWidth: 1.7,
                                  valueColor: AlwaysStoppedAnimation(
                                    Color(0xff8bd9ff),
                                  ),
                                ),
                              ),
                              SizedBox(width: 10),
                              Text(
                                'Carregando…',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Color(0xffb1c2d2),
                                  letterSpacing: .2,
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
          ],
        ),
      ),
    );
  }
}

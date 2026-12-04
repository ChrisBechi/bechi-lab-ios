import 'dart:async';
import 'package:flutter/material.dart';

/// The video surface shares one tap recognizer so a double tap never also
/// pauses playback. Control overlays belong above this surface in the Stack,
/// keeping their buttons independent of the double-tap recognition delay.
class PlayerTouchSurface extends StatefulWidget {
  const PlayerTouchSurface({
    super.key,
    required this.child,
    required this.onTap,
    this.onSeekBy,
    this.controlsVisible = true,
    this.onShowControls,
  });

  final Widget child;
  final VoidCallback onTap;
  final bool controlsVisible;
  final VoidCallback? onShowControls;
  final ValueChanged<Duration>? onSeekBy;

  @override
  State<PlayerTouchSurface> createState() => _PlayerTouchSurfaceState();
}

class _PlayerTouchSurfaceState extends State<PlayerTouchSurface> {
  double _tapX = 0;
  int? _feedback;
  Timer? _feedbackTimer;
  void _singleTap() {
    if (widget.controlsVisible) {
      widget.onTap();
    } else {
      widget.onShowControls?.call();
    }
  }

  void _doubleTap(double width) {
    final seek = widget.onSeekBy;
    if (seek == null) return; // Live streams have no seekable timeline.
    final seconds = _tapX < width / 2 ? -10 : 10;
    seek(Duration(seconds: seconds));
    _feedbackTimer?.cancel();
    setState(() => _feedback = seconds);
    _feedbackTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _feedback = null);
    });
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Semantics(
      key: const Key('player-video-semantics'),
      container: true,
      explicitChildNodes: true,
      label: 'Reprodução',
      onTap: _singleTap,
      child: GestureDetector(
        key: const Key('player-touch-surface'),
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        onTap: _singleTap,
        onDoubleTapDown: (details) => _tapX = details.localPosition.dx,
        onDoubleTap: () => _doubleTap(box.maxWidth),
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 150),
                    child: _feedback == null
                        ? const SizedBox.shrink()
                        : Align(
                            key: ValueKey(_feedback),
                            alignment: Alignment(_feedback! < 0 ? -.5 : .5, 0),
                            child: DecoratedBox(
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(0x99000000),
                              ),
                              child: SizedBox.square(
                                dimension: 76,
                                child: Icon(
                                  _feedback! < 0
                                      ? Icons.replay_10
                                      : Icons.forward_10,
                                  size: 38,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

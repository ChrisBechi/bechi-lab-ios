import 'dart:async';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

/// The video surface shares one tap recognizer so a double tap never also
/// toggles controls. Control overlays belong above this surface in the Stack,
/// keeping their buttons independent of the double-tap recognition delay.
class PlayerTouchSurface extends StatefulWidget {
  const PlayerTouchSurface({
    super.key,
    required this.child,
    required this.onTap,
    this.onSeekBy,
    this.onTogglePlayback,
    this.playing = false,
    this.onNextEpisode,
    this.onPreviousEpisode,
  });

  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onTogglePlayback;
  final bool playing;
  final VoidCallback? onNextEpisode, onPreviousEpisode;
  final ValueChanged<Duration>? onSeekBy;

  @override
  State<PlayerTouchSurface> createState() => _PlayerTouchSurfaceState();
}

class _PlayerTouchSurfaceState extends State<PlayerTouchSurface> {
  double _tapX = 0;
  int? _feedback;
  IconData? _centerActionIcon;
  Timer? _feedbackTimer;
  double _dragDistance = 0;

  void _endHorizontalDrag(double width) {
    final distance = _dragDistance;
    _dragDistance = 0;
    // Fast short swipes must not bypass the deliberate 40% travel distance.
    if (distance.abs() < width * .4) {
      return;
    }
    if (distance < 0) {
      widget.onNextEpisode?.call();
    } else {
      widget.onPreviousEpisode?.call();
    }
  }

  void _doubleTap(double width) {
    final seconds = _tapX < width * .25
        ? -10
        : _tapX >= width * .75
        ? 10
        : 0;
    if (seconds == 0) {
      final toggle = widget.onTogglePlayback;
      if (toggle == null) return;
      _centerActionIcon = widget.playing ? Icons.pause : Icons.play_arrow;
      toggle();
    } else {
      final seek = widget.onSeekBy;
      if (seek == null) return; // Live streams have no seekable timeline.
      seek(Duration(seconds: seconds));
    }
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
      onTap: widget.onTap,
      child: GestureDetector(
        key: const Key('player-touch-surface'),
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTap: widget.onTap,
        onDoubleTapDown: (details) => _tapX = details.localPosition.dx,
        onDoubleTap: () => _doubleTap(box.maxWidth),
        onHorizontalDragStart:
            widget.onNextEpisode != null || widget.onPreviousEpisode != null
            ? (_) => _dragDistance = 0
            : null,
        onHorizontalDragUpdate:
            widget.onNextEpisode != null || widget.onPreviousEpisode != null
            ? (details) => _dragDistance += details.delta.dx
            : null,
        onHorizontalDragEnd:
            widget.onNextEpisode != null || widget.onPreviousEpisode != null
            ? (_) => _endHorizontalDrag(box.maxWidth)
            : null,
        onHorizontalDragCancel: () => _dragDistance = 0,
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
                            alignment: Alignment(
                              _feedback! < 0
                                  ? -.75
                                  : _feedback! > 0
                                  ? .75
                                  : 0,
                              0,
                            ),
                            child: DecoratedBox(
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(0x99000000),
                              ),
                              child: SizedBox.square(
                                dimension: 76,
                                child: Icon(
                                  _feedback == 0
                                      ? _centerActionIcon
                                      : _feedback! < 0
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

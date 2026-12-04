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
    this.nextEpisodePreview,
    this.previousEpisodePreview,
    this.onSwipeActivityChanged,
    this.showTransitionLoadingIndicator = true,
  });

  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onTogglePlayback;
  final bool playing;
  final Future<void> Function()? onNextEpisode, onPreviousEpisode;
  final Widget? nextEpisodePreview, previousEpisodePreview;
  final ValueChanged<bool>? onSwipeActivityChanged;
  final bool showTransitionLoadingIndicator;
  final ValueChanged<Duration>? onSeekBy;

  @override
  State<PlayerTouchSurface> createState() => _PlayerTouchSurfaceState();
}

class _PlayerTouchSurfaceState extends State<PlayerTouchSurface>
    with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(
    vsync: this,
    value: 0,
    lowerBound: -1,
    upperBound: 1,
    duration: const Duration(milliseconds: 260),
  );
  double _tapX = 0;
  int? _feedback;
  IconData? _centerActionIcon;
  Timer? _feedbackTimer;
  double _dragDistance = 0;
  bool _swiping = false, _settling = false, _awaitingEpisode = false;
  bool _pointerCancelled = false;
  double _previewOpacity = 1;
  Widget? _incomingPreview;

  bool get _canSwipe =>
      !_settling &&
      (widget.onNextEpisode != null || widget.onPreviousEpisode != null);

  void _startHorizontalDrag(DragStartDetails _) {
    if (!_canSwipe) return;
    _slide.stop();
    _dragDistance = 0;
    setState(() {
      _swiping = true;
      _previewOpacity = 1;
    });
    widget.onSwipeActivityChanged?.call(true);
  }

  void _updateHorizontalDrag(DragUpdateDetails details, double width) {
    if (!_swiping || width <= 0) return;
    _dragDistance += details.delta.dx;
    final next = _dragDistance < 0;
    final allowed = next
        ? widget.onNextEpisode != null
        : widget.onPreviousEpisode != null;
    _incomingPreview = next
        ? widget.nextEpisodePreview
        : widget.previousEpisodePreview;
    _slide.value = allowed ? (_dragDistance / width).clamp(-1.0, 1.0) : 0;
  }

  Future<void> _settleSlide(double target) async {
    if (MediaQuery.disableAnimationsOf(context)) {
      _slide.value = target;
      return;
    }
    await _slide
        .animateTo(
          target,
          duration: Duration(
            milliseconds: (260 * (_slide.value - target).abs()).round().clamp(
              100,
              260,
            ),
          ),
          curve: Curves.easeOutCubic,
        )
        .orCancel;
  }

  Future<void> _endHorizontalDrag(
    double width, {
    bool cancelled = false,
  }) async {
    if (!_swiping || _settling) return;
    setState(() {
      _swiping = false;
      _settling = true;
    });
    final distance = _dragDistance;
    _dragDistance = 0;
    final navigate = distance < 0
        ? widget.onNextEpisode
        : widget.onPreviousEpisode;
    // Fast short swipes must not bypass the deliberate 40% travel distance.
    final commit =
        !cancelled &&
        !_pointerCancelled &&
        distance.abs() >= width * .4 &&
        navigate != null;
    try {
      await _settleSlide(commit ? (distance < 0 ? -1 : 1) : 0);
      if (!mounted || !commit) return;
      setState(() => _awaitingEpisode = true);
      await navigate();
      if (!mounted) return;
      setState(() {
        _awaitingEpisode = false;
        _previewOpacity = 0;
      });
      if (_incomingPreview != null &&
          !MediaQuery.disableAnimationsOf(context)) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    } on TickerCanceled {
      // Leaving the player disposes the transition without navigating again.
    } finally {
      if (mounted) {
        setState(() {
          _slide.value = 0;
          _incomingPreview = null;
          _awaitingEpisode = false;
          _settling = false;
        });
        widget.onSwipeActivityChanged?.call(false);
      }
    }
  }

  void _doubleTap(double width) {
    if (_settling || _swiping) return;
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
    _slide.dispose();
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
      child: Listener(
        onPointerDown: (_) => _pointerCancelled = false,
        onPointerCancel: (_) => _pointerCancelled = true,
        child: GestureDetector(
          key: const Key('player-touch-surface'),
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onTap: _settling || _swiping ? null : widget.onTap,
          onDoubleTapDown: (details) => _tapX = details.localPosition.dx,
          onDoubleTap: () => _doubleTap(box.maxWidth),
          onHorizontalDragStart: _canSwipe ? _startHorizontalDrag : null,
          onHorizontalDragUpdate: _canSwipe
              ? (details) => _updateHorizontalDrag(details, box.maxWidth)
              : null,
          onHorizontalDragEnd: _canSwipe
              ? (_) => unawaited(_endHorizontalDrag(box.maxWidth))
              : null,
          onHorizontalDragCancel: _canSwipe
              ? () =>
                    unawaited(_endHorizontalDrag(box.maxWidth, cancelled: true))
              : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: ClipRect(
                  child: AnimatedBuilder(
                    animation: _slide,
                    child: widget.child,
                    builder: (context, child) {
                      final fraction = _slide.value, progress = fraction.abs();
                      // Reveal the centered rear card first. Only after that
                      // reveal does it lift towards the viewer and take over.
                      final lift = Curves.easeOutCubic.transform(
                        ((progress - .25) / .75).clamp(0.0, 1.0),
                      );
                      final outgoingProgress = progress <= .4
                          ? progress
                          : .4 +
                                .6 *
                                    Curves.easeOutCubic.transform(
                                      ((progress - .4) / .6).clamp(0.0, 1.0),
                                    );
                      final layers = <Widget>[
                        Transform.translate(
                          key: const Key('episode-outgoing-video'),
                          offset: Offset(
                            fraction.sign * outgoingProgress * box.maxWidth,
                            0,
                          ),
                          child: child,
                        ),
                        if (progress > 0 && _incomingPreview != null)
                          IgnorePointer(
                            key: const Key('episode-incoming-layer'),
                            child: ExcludeSemantics(
                              child: AnimatedOpacity(
                                opacity: _previewOpacity,
                                duration:
                                    MediaQuery.disableAnimationsOf(context)
                                    ? Duration.zero
                                    : const Duration(milliseconds: 150),
                                child: Transform.translate(
                                  key: const Key('episode-incoming-preview'),
                                  offset: Offset(0, 12 * (1 - lift)),
                                  child: Transform.scale(
                                    key: const Key('episode-preview-depth'),
                                    scale: .5 + .5 * lift,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        _incomingPreview!,
                                        Positioned.fill(
                                          child: ColoredBox(
                                            key: const Key(
                                              'episode-preview-shade',
                                            ),
                                            color: Colors.black.withValues(
                                              alpha: .28 * (1 - lift),
                                            ),
                                          ),
                                        ),
                                        if (_awaitingEpisode &&
                                            widget
                                                .showTransitionLoadingIndicator)
                                          const Center(
                                            child: CircularProgressIndicator(),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ];
                      return Stack(
                        key: const Key('episode-swipe-layers'),
                        fit: StackFit.expand,
                        // Re-evaluate depth from the current finger position.
                        // The stable keys preserve the native video while the
                        // preview moves in front, or returns behind on reversal.
                        children: progress < .4
                            ? layers.reversed.toList()
                            : layers,
                      );
                    },
                  ),
                ),
              ),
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
    ),
  );
}

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';

String? expansiveArtwork(Map<String, dynamic> title) {
  final value = title['rail_cover'] ?? title['landscape_cover'];
  if (value is! String || value.trim().isEmpty) return null;
  if (title['drive_source'] == true ||
      RegExp(r'/art/expansive(?:46|47)/').hasMatch(value)) {
    return value;
  }
  return null;
}

/// Reveals the sides of one centered image without changing the card height.
/// Grid previews use an overlay so neighboring cells never change position.
class ExpansiveCover extends StatefulWidget {
  const ExpansiveCover({
    super.key,
    required this.width,
    required this.artworkHeight,
    required this.artwork,
    required this.onActivate,
    required this.builder,
    this.overlay = false,
  });

  final double width, artworkHeight;
  final String? artwork;
  final bool overlay;
  final VoidCallback onActivate;
  final Widget Function(String? artwork) builder;

  @override
  State<ExpansiveCover> createState() => _ExpansiveCoverState();
}

class _ExpansiveCoverState extends State<ExpansiveCover>
    with SingleTickerProviderStateMixin {
  static final expandAction = CustomSemanticsAction(
    label: 'Expandir ou recolher capa',
  );
  final anchor = GlobalKey();
  final portal = OverlayPortalController();
  late final AnimationController animation;
  late final CurvedAnimation progress;
  bool hovered = false, focused = false, held = false, accessible = false;
  bool expanded = false;

  @override
  void initState() {
    super.initState();
    animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 230),
    )..addStatusListener(animationStatus);
    progress = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
  }

  bool get reduceMotion => MediaQuery.disableAnimationsOf(context);
  double get expandedWidth => math.max(
    widget.width,
    math.min(
      widget.artworkHeight * 16 / 9,
      MediaQuery.sizeOf(context).width - 24,
    ),
  );

  @override
  void didUpdateWidget(ExpansiveCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artwork != widget.artwork) {
      hovered = focused = held = accessible = expanded = false;
      animation.value = 0;
      if (portal.isShowing) portal.hide();
    }
  }

  void animationStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.dismissed && !expanded && portal.isShowing) {
      portal.hide();
    }
    if (status == AnimationStatus.completed && expanded && !widget.overlay) {
      final box = anchor.currentContext?.findRenderObject();
      final scrollable = Scrollable.maybeOf(context, axis: Axis.horizontal);
      if (box != null && scrollable != null) {
        scrollable.position.ensureVisible(
          box,
          alignment: .5,
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 140),
          curve: Curves.easeOut,
        );
      }
    }
  }

  void updateExpansion() {
    final next = hovered || focused || held || accessible;
    if (next == expanded) return;
    setState(() => expanded = next);
    if (widget.overlay && next && !portal.isShowing) portal.show();
    if (reduceMotion) {
      animation.value = next ? 1 : 0;
    } else if (next) {
      animation.forward();
    } else {
      animation.reverse();
    }
  }

  Widget preview(BuildContext context) {
    final render = anchor.currentContext?.findRenderObject();
    if (render is! RenderBox || !render.hasSize) {
      return const SizedBox.shrink();
    }
    final rect = render.localToGlobal(Offset.zero) & render.size;
    final viewport = MediaQuery.sizeOf(context);
    final destination = (rect.center.dx - expandedWidth / 2).clamp(
      12.0,
      math.max(12.0, viewport.width - expandedWidth - 12),
    );
    return AnimatedBuilder(
      animation: progress,
      builder: (context, _) {
        final width =
            widget.width + (expandedWidth - widget.width) * progress.value;
        return Positioned(
          left: rect.left + (destination - rect.left) * progress.value,
          top: rect.top,
          width: width,
          height: rect.height,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Material(
                color: const Color(0xff0c1015),
                elevation: 10 * progress.value,
                borderRadius: BorderRadius.circular(7),
                clipBehavior: Clip.antiAlias,
                child: widget.builder(widget.artwork),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.artwork == null) {
      return SizedBox(width: widget.width, child: widget.builder(null));
    }
    final card = AnimatedBuilder(
      animation: progress,
      builder: (context, _) => SizedBox(
        key: anchor,
        width: widget.overlay
            ? widget.width
            : widget.width + (expandedWidth - widget.width) * progress.value,
        child: widget.builder(widget.artwork),
      ),
    );
    return Semantics(
      hint:
          'Mantenha pressionado para expandir a capa. Toque para abrir o título.',
      customSemanticsActions: {
        expandAction: () {
          accessible = !accessible;
          updateExpansion();
        },
      },
      child: Focus(
        onFocusChange: (value) {
          focused = value;
          updateExpansion();
        },
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.space)) {
            widget.onActivate();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: MouseRegion(
          onEnter: (_) {
            hovered = true;
            updateExpansion();
          },
          onExit: (_) {
            hovered = false;
            updateExpansion();
          },
          child: GestureDetector(
            onLongPressStart: (_) {
              held = true;
              updateExpansion();
            },
            onLongPressEnd: (_) {
              held = false;
              updateExpansion();
            },
            onLongPressCancel: () {
              held = false;
              updateExpansion();
            },
            child: widget.overlay
                ? OverlayPortal(
                    controller: portal,
                    overlayChildBuilder: preview,
                    child: card,
                  )
                : card,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    progress.dispose();
    animation.dispose();
    super.dispose();
  }
}

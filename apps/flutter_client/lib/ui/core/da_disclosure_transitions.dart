import 'package:flutter/widgets.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'da_motion_tokens.dart';
import 'da_spring.dart';
import 'da_tokens.dart';

/// A zero-duration AnimatedSize may notify itself during layout. Bypass it
/// entirely and keep the content (including active text inputs) mounted.
class DaAnimatedSize extends StatefulWidget {
  const DaAnimatedSize({
    super.key,
    required this.duration,
    required this.curve,
    required this.alignment,
    required this.child,
  });

  final Duration duration;
  final Curve curve;
  final AlignmentGeometry alignment;
  final Widget child;

  @override
  State<DaAnimatedSize> createState() => _DaAnimatedSizeState();
}

class _DaAnimatedSizeState extends State<DaAnimatedSize> {
  final _slot = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final content = KeyedSubtree(key: _slot, child: widget.child);
    if (DaMotion.resolve(context, widget.duration) == Duration.zero) {
      return content;
    }
    return AnimatedSize(
      duration: widget.duration,
      curve: widget.curve,
      alignment: widget.alignment,
      child: content,
    );
  }
}

/// Unified Native disclosure chevron driven by [DaMotion.springSnappy].
class DaDisclosureChevron extends StatelessWidget {
  const DaDisclosureChevron({
    super.key,
    required this.expanded,
    this.collapsedTurns = 0.0,
    this.expandedTurns = 0.25,
    this.color,
    this.size = 16,
    this.icon,
  });

  final bool expanded;
  final double collapsedTurns;
  final double expandedTurns;
  final Color? color;
  final double size;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final reduced = DaMotion.isReduced(context);
    return AnimatedRotation(
      turns: expanded ? expandedTurns : collapsedTurns,
      duration: reduced ? Duration.zero : DaMotion.snappyDuration,
      curve: DaMotion.snappyCurve,
      child: Icon(
        icon ?? LucideIcons.chevronRight,
        size: size,
        color: color ?? context.da.ink3,
      ),
    );
  }
}

/// Smooth Native disclosure reveal driven by [DaSpringController] with
/// [DaMotion.springFluid], combining clipped height reveal (`Clip.hardEdge`),
/// optional fade for pure-Flutter bodies, and dynamic inner [DaAnimatedSize]
/// growth while open.
class DaAnimatedDisclosure extends StatefulWidget {
  const DaAnimatedDisclosure({
    super.key,
    required this.expanded,
    required this.child,
    this.duration = DaMotion.fluidDuration,
    this.curve = DaMotion.fluidCurve,
    this.alignment = AlignmentDirectional.topStart,
    this.fade = true,
    this.maintainState = false,
  });

  final bool expanded;
  final Widget? child;
  final Duration duration;
  final Curve curve;
  final AlignmentGeometry alignment;
  final bool fade;
  final bool maintainState;

  @override
  State<DaAnimatedDisclosure> createState() => _DaAnimatedDisclosureState();
}

class _DaAnimatedDisclosureState extends State<DaAnimatedDisclosure>
    with SingleTickerProviderStateMixin {
  late final DaSpringController _spring;
  Widget? _cachedChild;

  @override
  void initState() {
    super.initState();
    _spring = DaSpringController(
      vsync: this,
      value: widget.expanded ? 1.0 : 0.0,
      lowerBound: 0.0,
      upperBound: 1.0,
    )..addStatusListener(_handleStatus);
    if (widget.expanded || widget.maintainState) {
      _cachedChild = widget.child;
    }
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        !_spring.isAnimating &&
        _spring.value <= 0.001 &&
        !widget.expanded &&
        !widget.maintainState &&
        _cachedChild != null) {
      setState(() => _cachedChild = null);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (DaMotion.isReduced(context)) {
      _spring.jumpTo(widget.expanded ? 1.0 : 0.0);
      if (!widget.expanded && !widget.maintainState) {
        _cachedChild = null;
      }
    }
  }

  @override
  void didUpdateWidget(DaAnimatedDisclosure oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expanded || widget.child != null) {
      _cachedChild = widget.child;
    }
    if (oldWidget.expanded == widget.expanded) return;
    final reduced = DaMotion.isReduced(context);
    _spring.animateToSpring(
      widget.expanded ? 1.0 : 0.0,
      spring: DaMotion.springFluid,
      reduced: reduced,
    );
    if (reduced && !widget.expanded && !widget.maintainState) {
      _cachedChild = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeChild = widget.expanded
        ? (widget.child ?? _cachedChild)
        : _cachedChild;

    if (activeChild == null) {
      return const SizedBox.shrink();
    }
    if (!widget.expanded && !_spring.isAnimating && _spring.value <= 0.001) {
      return widget.maintainState
          ? Offstage(offstage: true, child: activeChild)
          : const SizedBox.shrink();
    }

    Widget content = DaAnimatedSize(
      duration: widget.duration,
      curve: widget.curve,
      alignment: widget.alignment,
      child: activeChild,
    );

    if (widget.fade) {
      content = FadeTransition(opacity: _spring, child: content);
    }

    return IgnorePointer(
      ignoring: !widget.expanded,
      child: ExcludeSemantics(
        excluding: !widget.expanded,
        child: ExcludeFocus(
          excluding: !widget.expanded,
          child: ClipRect(
            clipBehavior: Clip.hardEdge,
            child: AnimatedBuilder(
              animation: _spring,
              child: content,
              builder: (context, child) => Align(
                alignment: widget.alignment,
                heightFactor: _spring.value.clamp(0.0, 1.0),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _spring.removeStatusListener(_handleStatus);
    _spring.dispose();
    super.dispose();
  }
}

/// Drives the visible fraction of a drawer or sheet with [DaMotion.springFluid],
/// supporting mid-flight reversals and gesture release-velocity handoff.
class DaPanelTransition extends StatefulWidget {
  const DaPanelTransition({
    super.key,
    required this.open,
    required this.builder,
    this.child,
    this.onHidden,
  });

  final bool open;
  final ValueWidgetBuilder<double> builder;
  final Widget? child;
  final VoidCallback? onHidden;

  @override
  State<DaPanelTransition> createState() => _DaPanelTransitionState();
}

class _DaPanelTransitionState extends State<DaPanelTransition>
    with SingleTickerProviderStateMixin {
  late final DaSpringController _spring = DaSpringController(
    vsync: this,
    value: widget.open ? 1.0 : 0.0,
    lowerBound: 0.0,
    upperBound: 1.0,
  )..addStatusListener(_handleStatus);

  bool _dragging = false;
  double _pendingVelocity = 0.0;

  double get progress => _spring.value;

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        !_spring.isAnimating &&
        _spring.value <= 0.001) {
      _notifyHidden();
    }
  }

  /// The finger takes over the current reveal, even during a return trip.
  void beginDrag(DragStartDetails _) {
    if (!widget.open) return;
    _dragging = true;
    _pendingVelocity = 0.0;
    _spring.stop();
  }

  void dragBy(double fraction) {
    if (_dragging && widget.open) {
      _spring.jumpTo((progress + fraction).clamp(0.0, 1.0));
    }
  }

  void endDrag({VoidCallback? dismiss, double velocity = 0.0}) {
    if (!_dragging || !widget.open) return;
    _dragging = false;
    if (dismiss == null) {
      _pendingVelocity = 0.0;
      _settle(velocity: velocity);
      return;
    }
    _pendingVelocity = velocity;
    dismiss();
    // The host can decline dismissal. Wait for its next build so a real
    // close never animates towards open, even for a single frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.open && !_dragging) {
        final v = _pendingVelocity;
        _pendingVelocity = 0.0;
        _settle(velocity: v);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _notifyHidden() {
    if (widget.open || widget.onHidden == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.open && _spring.value <= 0.001) {
        widget.onHidden?.call();
      }
    });
  }

  void _settle({double velocity = 0.0}) {
    final target = widget.open ? 1.0 : 0.0;
    final reduced = DaMotion.isReduced(context);
    _spring.animateToSpring(
      target,
      spring: DaMotion.springFluid,
      velocity: velocity,
      reduced: reduced,
    );
    if (!widget.open && !_spring.isAnimating && _spring.value <= 0.001) {
      _notifyHidden();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (DaMotion.isReduced(context)) {
      _pendingVelocity = 0.0;
      _settle();
    }
  }

  @override
  void didUpdateWidget(DaPanelTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open == oldWidget.open) return;
    _dragging = false;
    final releaseVelocity = _pendingVelocity;
    _pendingVelocity = 0.0;
    if (!widget.open && !_spring.isAnimating && _spring.value <= 0.001) {
      _notifyHidden();
    }
    _settle(velocity: releaseVelocity);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _spring,
    child: widget.child,
    builder: (context, child) =>
        widget.builder(context, _spring.value.clamp(0.0, 1.0), child),
  );

  @override
  void dispose() {
    _spring.removeStatusListener(_handleStatus);
    _spring.dispose();
    super.dispose();
  }
}

/// A drag surface inside [DaPanelTransition]. The surface and scrim follow
/// the same position during direct manipulation, cancellation, and velocity
/// handoff into [DaMotion.springFluid].
class DaPanelDragHandle extends StatelessWidget {
  const DaPanelDragHandle({
    super.key,
    required this.extent,
    required this.onDismiss,
    required this.child,
    this.direction = AxisDirection.down,
    this.dismissVelocity = 360,
    this.dismissDistance,
    this.onTap,
    this.behavior = HitTestBehavior.opaque,
  });

  final double extent;
  final VoidCallback onDismiss;
  final Widget child;
  final AxisDirection direction;
  final double dismissVelocity;
  final double? dismissDistance;
  final VoidCallback? onTap;
  final HitTestBehavior behavior;

  @override
  Widget build(BuildContext context) {
    final panel = context.findAncestorStateOfType<_DaPanelTransitionState>()!;
    final sign = axisDirectionIsReversed(direction) ? -1.0 : 1.0;
    final horizontal = axisDirectionToAxis(direction) == Axis.horizontal;
    void update(DragUpdateDetails details) {
      if (extent > 0) panel.dragBy(-sign * details.primaryDelta! / extent);
    }

    void end(DragEndDetails details) {
      final rawVelocity = details.primaryVelocity ?? 0.0;
      final normalizedVelocity = extent > 0
          ? (-sign * rawVelocity) / extent
          : 0.0;
      final distance = extent * (1 - panel.progress);
      final threshold = dismissDistance ?? (extent * 0.18).clamp(72.0, 140.0);
      final dismiss =
          sign * rawVelocity > dismissVelocity || distance >= threshold;
      panel.endDrag(
        dismiss: dismiss ? onDismiss : null,
        velocity: normalizedVelocity,
      );
    }

    return Listener(
      onPointerCancel: (_) => panel.endDrag(),
      child: GestureDetector(
        behavior: behavior,
        onTap: onTap,
        onHorizontalDragStart: horizontal ? panel.beginDrag : null,
        onHorizontalDragUpdate: horizontal ? update : null,
        onHorizontalDragEnd: horizontal ? end : null,
        onHorizontalDragCancel: horizontal ? panel.endDrag : null,
        onVerticalDragStart: horizontal ? null : panel.beginDrag,
        onVerticalDragUpdate: horizontal ? null : update,
        onVerticalDragEnd: horizontal ? null : end,
        onVerticalDragCancel: horizontal ? null : panel.endDrag,
        child: child,
      ),
    );
  }
}

/// Smooth horizontal reveal ([DaMotion.springFluid]) for pure-Flutter right
/// floating cards, combining width reveal, subtle slide (`14px`), and opacity
/// fade. Retains the last non-null [child] only during closing.
class DaAnimatedSideCard extends StatefulWidget {
  const DaAnimatedSideCard({
    super.key,
    required this.open,
    required this.width,
    required this.child,
  });

  final bool open;
  final double width;
  final Widget? child;

  @override
  State<DaAnimatedSideCard> createState() => _DaAnimatedSideCardState();
}

class _DaAnimatedSideCardState extends State<DaAnimatedSideCard> {
  Widget? _cachedChild;

  @override
  void initState() {
    super.initState();
    if (widget.open) _cachedChild = widget.child;
  }

  @override
  void didUpdateWidget(DaAnimatedSideCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open && widget.child != null) {
      _cachedChild = widget.child;
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeChild = widget.open
        ? (widget.child ?? _cachedChild)
        : _cachedChild;
    return DaPanelTransition(
      open: widget.open && activeChild != null,
      onHidden: () {
        if (mounted && !widget.open && _cachedChild != null) {
          setState(() => _cachedChild = null);
        }
      },
      child: activeChild,
      builder: (context, progress, child) {
        if (child == null || progress <= 0.001) {
          return const SizedBox.shrink();
        }
        final t = progress.clamp(0.0, 1.0);
        return IgnorePointer(
          ignoring: !widget.open,
          child: ExcludeSemantics(
            excluding: !widget.open,
            child: ExcludeFocus(
              excluding: !widget.open,
              child: ClipRect(
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: widget.width * t,
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: widget.width,
                    maxWidth: widget.width,
                    child: Opacity(
                      opacity: t,
                      child: Transform.translate(
                        offset: Offset((1 - t) * 14, 0),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Stop interacting at the start of exit, independently of visual opacity.
class DaInactive extends StatelessWidget {
  const DaInactive({super.key, required this.inactive, required this.child});
  final bool inactive;
  final Widget child;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: inactive,
    child: ExcludeSemantics(
      excluding: inactive,
      child: ExcludeFocus(excluding: inactive, child: child),
    ),
  );
}

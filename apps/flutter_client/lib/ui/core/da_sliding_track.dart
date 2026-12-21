import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'da_motion_tokens.dart';
import 'da_spring.dart';

part 'da_sliding_track_render.dart';

/// Synchronously measures peer items along [axis] (`horizontal` or `vertical`)
/// and glides a single [thumb] indicator smoothly across selections via
/// [SpringSimulation] ([DaMotion.springSnappy]), with optional live gesture
/// [dragOffset] tracking, smooth presence fade/scale when entering or leaving
/// an unselected (`-1`) state, and zero post-frame measurement jump.
class DaSlidingTrack extends StatefulWidget {
  const DaSlidingTrack({
    super.key,
    required this.selectedIndex,
    required this.thumb,
    required this.children,
    this.axis = Axis.horizontal,
    this.expand = false,
    this.spacing = 0.0,
    this.dragOffset = 0.0,
    this.spring = DaMotion.springSnappy,
    this.duration = DaMotion.snappyDuration,
    this.curve = DaMotion.snappyCurve,
    this.thumbHeight,
    this.thumbHorizontalInset = 0.0,
  });

  final int selectedIndex;
  final Widget thumb;
  final List<Widget> children;
  final Axis axis;
  final bool expand;
  final double spacing;
  final double dragOffset;
  final SpringDescription spring;
  final Duration duration;
  final Curve curve;
  final double? thumbHeight;
  final double thumbHorizontalInset;

  @override
  State<DaSlidingTrack> createState() => _DaSlidingTrackState();
}

class _DaSlidingTrackState extends State<DaSlidingTrack>
    with TickerProviderStateMixin {
  late final DaSpringController _spring = DaSpringController(
    vsync: this,
    value: 1.0,
  );
  late final AnimationController _presence = AnimationController(
    vsync: this,
    value: _isValidIndex(widget.selectedIndex, widget.children.length)
        ? 1.0
        : 0.0,
    duration: DaMotion.snappyDuration,
    reverseDuration: DaMotion.fadeFast,
  )..addStatusListener(_handlePresenceStatus);
  late final CurvedAnimation _presenceCurve = CurvedAnimation(
    parent: _presence,
    curve: DaMotion.snappyCurve,
    reverseCurve: DaMotion.tactileCurve,
  );
  late int _renderedIndex = widget.selectedIndex;

  static bool _isValidIndex(int index, int length) =>
      index >= 0 && index < length;

  void _handlePresenceStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        !_isValidIndex(widget.selectedIndex, widget.children.length) &&
        mounted) {
      setState(() => _renderedIndex = -1);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (DaMotion.isReduced(context)) {
      _spring.jumpTo(1.0);
      final valid = _isValidIndex(widget.selectedIndex, widget.children.length);
      _presence.value = valid ? 1.0 : 0.0;
      _renderedIndex = valid ? widget.selectedIndex : -1;
    }
  }

  @override
  void didUpdateWidget(DaSlidingTrack oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reduced = DaMotion.isReduced(context);
    final nextValid = _isValidIndex(
      widget.selectedIndex,
      widget.children.length,
    );
    final prevRenderedValid = _isValidIndex(
      _renderedIndex,
      widget.children.length,
    );

    if (nextValid) {
      final indexChanged = _renderedIndex != widget.selectedIndex;
      _renderedIndex = widget.selectedIndex;
      if (reduced) {
        _spring.jumpTo(1.0);
        _presence.value = 1.0;
      } else if (prevRenderedValid && indexChanged && _presence.value > 0.0) {
        _spring.jumpTo(0.0);
        _spring.animateToSpring(1.0, spring: widget.spring);
        if (_presence.value < 1.0) _presence.forward();
      } else if (!prevRenderedValid || _presence.value < 1.0) {
        _spring.jumpTo(1.0);
        _presence.forward();
      }
    } else if (reduced || !prevRenderedValid) {
      _spring.jumpTo(1.0);
      _presence.value = 0.0;
      _renderedIndex = -1;
    } else {
      // Retain last valid index while fading/scaling the thumb out smoothly.
      _presence.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final animatedThumb = FadeTransition(
      opacity: _presenceCurve,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.96, end: 1.0).animate(_presenceCurve),
        child: widget.thumb,
      ),
    );
    return _DaSlidingTrackRenderWidget(
      selectedIndex: _renderedIndex,
      axis: widget.axis,
      expand: widget.expand,
      spacing: widget.spacing,
      dragOffset: widget.dragOffset,
      animation: _spring,
      textDirection: textDirection,
      thumbHeight: widget.thumbHeight,
      thumbHorizontalInset: widget.thumbHorizontalInset,
      children: <Widget>[animatedThumb, ...widget.children],
    );
  }

  @override
  void dispose() {
    _presence.removeStatusListener(_handlePresenceStatus);
    _presenceCurve.dispose();
    _presence.dispose();
    _spring.dispose();
    super.dispose();
  }
}

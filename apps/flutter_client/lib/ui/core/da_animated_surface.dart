import 'dart:ui' show ColorSpace, clampDouble, lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'da_motion_tokens.dart';

/// Interpolates between [a] and [b] using CSS Color 4 premultiplied-alpha
/// channels so alpha-blended composition over any backdrop stays linear
/// without dark or bright mid-transition flashes.
Color? daLerpColorPremultiplied(Color? a, Color? b, double t) {
  if (a == null && b == null) return null;
  if (t == 0.0) return a;
  if (t == 1.0) return b;
  if (a == b) return a;

  if (a == null || a.a == 0.0) {
    if (b == null || b.a == 0.0) {
      return t < 0.5 ? a : b;
    }
    return b.withValues(alpha: clampDouble(b.a * t, 0.0, 1.0));
  }
  if (b == null || b.a == 0.0) {
    return a.withValues(alpha: clampDouble(a.a * (1.0 - t), 0.0, 1.0));
  }

  final ColorSpace resultSpace;
  if (a.colorSpace == b.colorSpace) {
    resultSpace = a.colorSpace;
  } else if (a.colorSpace == ColorSpace.displayP3 ||
      b.colorSpace == ColorSpace.displayP3) {
    resultSpace = ColorSpace.displayP3;
  } else {
    resultSpace = ColorSpace.sRGB;
  }

  final ca = a.colorSpace == resultSpace
      ? a
      : a.withValues(colorSpace: resultSpace);
  final cb = b.colorSpace == resultSpace
      ? b
      : b.withValues(colorSpace: resultSpace);

  final outA = clampDouble(lerpDouble(ca.a, cb.a, t)!, 0.0, 1.0);
  if (outA <= 0.0) {
    return Color.from(
      alpha: 0.0,
      red: 0.0,
      green: 0.0,
      blue: 0.0,
      colorSpace: resultSpace,
    );
  }

  final pmR = lerpDouble(ca.r * ca.a, cb.r * cb.a, t)!;
  final pmG = lerpDouble(ca.g * ca.a, cb.g * cb.a, t)!;
  final pmB = lerpDouble(ca.b * ca.a, cb.b * cb.a, t)!;
  return Color.from(
    alpha: outA,
    red: clampDouble(pmR / outA, 0.0, 1.0),
    green: clampDouble(pmG / outA, 0.0, 1.0),
    blue: clampDouble(pmB / outA, 0.0, 1.0),
    colorSpace: resultSpace,
  );
}

BorderSide _lerpBorderSidePremultiplied(
  BorderSide a,
  BorderSide b,
  double t,
) {
  final lerped = BorderSide.lerp(a, b, t);
  if (a.style == BorderStyle.solid && b.style == BorderStyle.solid) {
    return lerped.copyWith(
      color: daLerpColorPremultiplied(a.color, b.color, t),
    );
  }
  return lerped;
}

BoxBorder? _lerpBoxBorderPremultiplied(BoxBorder? a, BoxBorder? b, double t) {
  if (a == null || b == null) {
    return BoxBorder.lerp(a, b, t);
  }
  if (a is Border && b is Border) {
    return Border(
      top: _lerpBorderSidePremultiplied(a.top, b.top, t),
      right: _lerpBorderSidePremultiplied(a.right, b.right, t),
      bottom: _lerpBorderSidePremultiplied(a.bottom, b.bottom, t),
      left: _lerpBorderSidePremultiplied(a.left, b.left, t),
    );
  }
  if (a is BorderDirectional && b is BorderDirectional) {
    return BorderDirectional(
      top: _lerpBorderSidePremultiplied(a.top, b.top, t),
      start: _lerpBorderSidePremultiplied(a.start, b.start, t),
      end: _lerpBorderSidePremultiplied(a.end, b.end, t),
      bottom: _lerpBorderSidePremultiplied(a.bottom, b.bottom, t),
    );
  }
  return BoxBorder.lerp(a, b, t);
}

/// Interpolates [BoxDecoration] values with premultiplied-alpha colors for
/// both background [BoxDecoration.color] and solid [BoxBorder] sides.
class DaBoxDecorationTween extends Tween<BoxDecoration?> {
  DaBoxDecorationTween({super.begin, super.end});

  @override
  BoxDecoration? lerp(double t) {
    if (identical(begin, end)) return begin;
    if (begin == null || end == null) {
      return BoxDecoration.lerp(begin, end, t);
    }
    if (t == 0.0) return begin;
    if (t == 1.0) return end;
    return BoxDecoration(
      color: daLerpColorPremultiplied(begin!.color, end!.color, t),
      image: DecorationImage.lerp(begin!.image, end!.image, t),
      border: _lerpBoxBorderPremultiplied(begin!.border, end!.border, t),
      borderRadius: BorderRadiusGeometry.lerp(
        begin!.borderRadius,
        end!.borderRadius,
        t,
      ),
      boxShadow: BoxShadow.lerpList(begin!.boxShadow, end!.boxShadow, t),
      gradient: Gradient.lerp(begin!.gradient, end!.gradient, t),
      backgroundBlendMode: t < 0.5
          ? begin!.backgroundBlendMode
          : end!.backgroundBlendMode,
      shape: t < 0.5 ? begin!.shape : end!.shape,
    );
  }
}

/// Drop-in replacement for `AnimatedContainer` that uses
/// [DaBoxDecorationTween] so transitions between opaque fills, translucent
/// hover tints, and `Colors.transparent` avoid mid-transition flashes.
class DaAnimatedSurface extends ImplicitlyAnimatedWidget {
  DaAnimatedSurface({
    super.key,
    required super.duration,
    super.curve = DaMotion.snappyCurve,
    super.onEnd,
    this.alignment,
    this.padding,
    Color? color,
    BoxDecoration? decoration,
    double? width,
    double? height,
    BoxConstraints? constraints,
    this.margin,
    this.clipBehavior = Clip.none,
    this.child,
  }) : assert(
         color == null || decoration == null,
         'Cannot provide both a color and a decoration',
       ),
       decoration =
           decoration ?? (color != null ? BoxDecoration(color: color) : null),
       constraints = (width != null || height != null)
           ? constraints?.tighten(width: width, height: height) ??
                 BoxConstraints.tightFor(width: width, height: height)
           : constraints;

  final AlignmentGeometry? alignment;
  final EdgeInsetsGeometry? padding;
  final BoxDecoration? decoration;
  final BoxConstraints? constraints;
  final EdgeInsetsGeometry? margin;
  final Clip clipBehavior;
  final Widget? child;

  @override
  AnimatedWidgetBaseState<DaAnimatedSurface> createState() =>
      _DaAnimatedSurfaceState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(
      DiagnosticsProperty<AlignmentGeometry>(
        'alignment',
        alignment,
        defaultValue: null,
      ),
    );
    properties.add(
      DiagnosticsProperty<EdgeInsetsGeometry>(
        'padding',
        padding,
        defaultValue: null,
      ),
    );
    properties.add(
      DiagnosticsProperty<BoxDecoration>(
        'decoration',
        decoration,
        defaultValue: null,
      ),
    );
    properties.add(
      DiagnosticsProperty<BoxConstraints>(
        'constraints',
        constraints,
        defaultValue: null,
      ),
    );
    properties.add(
      DiagnosticsProperty<EdgeInsetsGeometry>(
        'margin',
        margin,
        defaultValue: null,
      ),
    );
    properties.add(
      DiagnosticsProperty<Clip>(
        'clipBehavior',
        clipBehavior,
        defaultValue: Clip.none,
      ),
    );
  }
}

class _DaAnimatedSurfaceState
    extends AnimatedWidgetBaseState<DaAnimatedSurface> {
  AlignmentGeometryTween? _alignment;
  EdgeInsetsGeometryTween? _padding;
  DaBoxDecorationTween? _decoration;
  BoxConstraintsTween? _constraints;
  EdgeInsetsGeometryTween? _margin;

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) {
    _alignment =
        visitor(
              _alignment,
              widget.alignment,
              (dynamic value) =>
                  AlignmentGeometryTween(begin: value as AlignmentGeometry?),
            )
            as AlignmentGeometryTween?;
    _padding =
        visitor(
              _padding,
              widget.padding,
              (dynamic value) =>
                  EdgeInsetsGeometryTween(begin: value as EdgeInsetsGeometry?),
            )
            as EdgeInsetsGeometryTween?;
    _decoration =
        visitor(
              _decoration,
              widget.decoration,
              (dynamic value) =>
                  DaBoxDecorationTween(begin: value as BoxDecoration?),
            )
            as DaBoxDecorationTween?;
    _constraints =
        visitor(
              _constraints,
              widget.constraints,
              (dynamic value) =>
                  BoxConstraintsTween(begin: value as BoxConstraints?),
            )
            as BoxConstraintsTween?;
    _margin =
        visitor(
              _margin,
              widget.margin,
              (dynamic value) =>
                  EdgeInsetsGeometryTween(begin: value as EdgeInsetsGeometry?),
            )
            as EdgeInsetsGeometryTween?;
  }

  @override
  Widget build(BuildContext context) {
    final animation = this.animation;
    return Container(
      alignment: _alignment?.evaluate(animation),
      padding: _padding?.evaluate(animation),
      decoration: _decoration?.evaluate(animation),
      constraints: _constraints?.evaluate(animation),
      margin: _margin?.evaluate(animation),
      clipBehavior: widget.clipBehavior,
      child: widget.child,
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(
      DiagnosticsProperty<AlignmentGeometryTween>(
        'alignment',
        _alignment,
        showName: false,
        defaultValue: null,
      ),
    );
    properties.add(
      DiagnosticsProperty<EdgeInsetsGeometryTween>(
        'padding',
        _padding,
        showName: false,
        defaultValue: null,
      ),
    );
    properties.add(
      DiagnosticsProperty<DaBoxDecorationTween>(
        'bg',
        _decoration,
        defaultValue: null,
      ),
    );
    properties.add(
      DiagnosticsProperty<BoxConstraintsTween>(
        'constraints',
        _constraints,
        showName: false,
        defaultValue: null,
      ),
    );
    properties.add(
      DiagnosticsProperty<EdgeInsetsGeometryTween>(
        'margin',
        _margin,
        showName: false,
        defaultValue: null,
      ),
    );
  }
}

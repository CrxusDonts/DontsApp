import 'dart:ui' as ui;

// Shares Flutter Material semantics/tooltips with workspace controls.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'da_motion.dart';
import 'da_tokens.dart';

/// Four-tier Native glass / reading surface materials (`DESIGN.md` §2 & §4).
enum DaGlassMaterial {
  /// Standard frosted glass (`0.72` light / `0.68` dark) for panels & tiles.
  glass,

  /// Clearer hero glass (`0.50` light / `0.46` dark) for first scenic panel.
  clear,

  /// Slightly denser chrome (`0.82` light / `0.88` dark) for floating nav bars
  /// and circular toolbar buttons over scrolling content.
  chrome,

  /// Approach A high-legibility reading surface (`0.92` tint, never blurred).
  /// Safe over embedded `WKWebView` / `AppKitView` / `AndroidViewSurface`.
  reading,
}

/// Native floating frosted-glass panel with continuous 24/26/28/full corners,
/// 0.5px top-lit white gradient rim, soft panel shadow,
/// optional [BackdropFilter] blur, and high-contrast solid fallback.
///
/// Platform view guardrail:
/// - Never set [enableBlur] to `true` on overlays/popovers that can cover
///   `EditorView` (`WKWebView` / `AndroidViewSurface`). Use
///   [DaGlassPanel.reading] (which always disables blur) instead.
class DaGlassPanel extends StatelessWidget {
  const DaGlassPanel({
    super.key,
    required this.child,
    this.material = DaGlassMaterial.glass,
    this.radius,
    this.borderRadius,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.constraints,
    this.enableBlur = true,
    this.blurSigma,
    this.showShadow = true,
    this.shadows,
    this.showRim = true,
    this.color,
    this.solid = false,
  });

  const DaGlassPanel.clear({
    super.key,
    required this.child,
    this.radius,
    this.borderRadius,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.constraints,
    this.enableBlur = true,
    this.blurSigma,
    this.showShadow = true,
    this.shadows,
    this.showRim = true,
    this.color,
    this.solid = false,
  }) : material = DaGlassMaterial.clear;

  const DaGlassPanel.chrome({
    super.key,
    required this.child,
    this.radius,
    this.borderRadius,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.constraints,
    this.enableBlur = true,
    this.blurSigma,
    this.showShadow = true,
    this.shadows,
    this.showRim = true,
    this.color,
    this.solid = false,
  }) : material = DaGlassMaterial.chrome;

  /// Approach A reading sheet / WebView-safe overlay (`0.92`, zero blur).
  const DaGlassPanel.reading({
    super.key,
    required this.child,
    this.radius,
    this.borderRadius,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.constraints,
    this.showShadow = true,
    this.shadows,
    this.showRim = true,
    this.color,
    this.solid = false,
  }) : material = DaGlassMaterial.reading,
       enableBlur = false,
       blurSigma = null;

  final Widget child;
  final DaGlassMaterial material;
  final double? radius;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final BoxConstraints? constraints;
  final bool enableBlur;
  final double? blurSigma;
  final bool showShadow;
  final List<BoxShadow>? shadows;
  final bool showRim;
  final Color? color;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final resolvedRadius =
        borderRadius ??
        BorderRadius.circular(
          radius ??
              (material == DaGlassMaterial.reading
                  ? da.radiusHeroPanel
                  : da.radiusPanel),
        );
    final useSolid = solid || highContrast;
    final shouldBlur =
        enableBlur && !useSolid && material != DaGlassMaterial.reading;
    final effectiveSigma =
        blurSigma ??
        (material == DaGlassMaterial.chrome ? da.blurChrome : da.blurGlass);

    final fillColor =
        color ??
        switch (material) {
          DaGlassMaterial.glass =>
            useSolid
                ? da.glassSolid
                : shouldBlur
                ? da.glass
                : da.glassFallback,
          DaGlassMaterial.clear =>
            useSolid
                ? da.glassClearSolid
                : shouldBlur
                ? da.glassClear
                : da.glassFallback,
          DaGlassMaterial.chrome =>
            useSolid
                ? da.glassSolid
                : shouldBlur
                ? da.glassChrome
                : da.glassFallback,
          DaGlassMaterial.reading =>
            useSolid ? da.readingSurfaceSolid : da.readingSurface,
        };

    final effectiveShadows = !showShadow || highContrast
        ? const <BoxShadow>[]
        : (shadows ?? da.shadowGlass);
    final rimStrokeWidth = highContrast ? 1.0 : 0.5;
    final rimPainter = showRim
        ? _DaGlassRimPainter(
            borderRadius: resolvedRadius,
            topColor: highContrast ? da.hairline : da.rimTop,
            bottomColor: highContrast ? da.hairline : da.rimBottom,
            strokeWidth: rimStrokeWidth,
          )
        : null;

    if (material == DaGlassMaterial.reading) {
      // Paint the reading-sheet rim behind/around the clipped surface rather
      // than with foregroundPainter: on macOS, any Flutter PictureLayer
      // painted after an embedded PlatformViewLayer (AppKitView / WKWebView)
      // adds the full sheet rect to FlutterMutatorView's hit-test ignore
      // region and blocks clicks and scrolling inside EditorView.
      final innerRadius = showRim
          ? _insetBorderRadius(resolvedRadius, rimStrokeWidth)
          : resolvedRadius;
      Widget content = ClipRRect(
        borderRadius: innerRadius,
        child: DecoratedBox(
          decoration: BoxDecoration(color: fillColor),
          child: padding == null
              ? child
              : Padding(padding: padding!, child: child),
        ),
      );
      if (rimPainter != null) {
        content = CustomPaint(
          painter: rimPainter,
          child: Padding(
            padding: EdgeInsets.all(rimStrokeWidth),
            child: content,
          ),
        );
      }
      return Container(
        margin: margin,
        width: width,
        height: height,
        constraints: constraints,
        decoration: BoxDecoration(
          borderRadius: resolvedRadius,
          boxShadow: effectiveShadows,
        ),
        child: content,
      );
    }

    Widget surface = DecoratedBox(
      decoration: BoxDecoration(color: fillColor),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );

    if (rimPainter != null) {
      surface = CustomPaint(foregroundPainter: rimPainter, child: surface);
    }

    if (shouldBlur) {
      surface = BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: effectiveSigma,
          sigmaY: effectiveSigma,
        ),
        child: surface,
      );
    }

    return Container(
      margin: margin,
      width: width,
      height: height,
      constraints: constraints,
      decoration: BoxDecoration(
        borderRadius: resolvedRadius,
        boxShadow: effectiveShadows,
      ),
      child: ClipRRect(borderRadius: resolvedRadius, child: surface),
    );
  }
}

/// Floating full-capsule glass container (for context switchers, tab bars, and
/// floating pills).
class DaGlassCapsule extends StatelessWidget {
  const DaGlassCapsule({
    super.key,
    required this.child,
    this.material = DaGlassMaterial.chrome,
    this.padding,
    this.margin,
    this.height,
    this.constraints,
    this.enableBlur = true,
    this.showShadow = true,
    this.shadows,
    this.color,
  });

  final Widget child;
  final DaGlassMaterial material;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? height;
  final BoxConstraints? constraints;
  final bool enableBlur;
  final bool showShadow;
  final List<BoxShadow>? shadows;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return DaGlassPanel(
      material: material,
      borderRadius: context.da.borderRadiusFull,
      padding: padding,
      margin: margin,
      height: height,
      constraints: constraints,
      enableBlur: enableBlur,
      showShadow: showShadow,
      shadows: shadows,
      color: color,
      child: child,
    );
  }
}

/// Approach A 28px static reading sheet (`0.92` light / `0.96` dark or solid `#FBFBFA`/`#20252D`),
/// always free of [BackdropFilter] and dynamic clip animations so embedded
/// `WKWebView` / `AppKitView` / `AndroidViewSurface` editors stay flicker-free.
class DaReadingSheet extends StatelessWidget {
  const DaReadingSheet({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.solid = false,
    this.showShadow = true,
    this.radius,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final bool solid;
  final bool showShadow;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return DaGlassPanel.reading(
      radius: radius ?? da.radiusHeroPanel,
      padding: padding,
      margin: margin,
      solid: solid,
      showShadow: showShadow,
      child: child,
    );
  }
}

/// Floating circular glass action button (40px desktop / 44px mobile / 62px
/// detached bottom action) with Native press feedback (`scale 0.97` +
/// `opacity 0.7`) and optional [glow] primary fill (`#F2C97A` + `#111113` ink).
class DaGlassCircleButton extends StatefulWidget {
  const DaGlassCircleButton({
    super.key,
    required this.onPressed,
    this.icon,
    this.child,
    this.tooltip,
    this.semanticLabel,
    this.size = 40,
    this.iconSize = 18,
    this.iconColor,
    this.material = DaGlassMaterial.chrome,
    this.selected = false,
    this.glow = false,
    this.enableBlur = true,
    this.showShadow = true,
  }) : assert(
         icon != null || child != null,
         'Either icon or child must be provided.',
       );

  final VoidCallback? onPressed;
  final IconData? icon;
  final Widget? child;
  final String? tooltip;
  final String? semanticLabel;
  final double size;
  final double iconSize;
  final Color? iconColor;
  final DaGlassMaterial material;
  final bool selected;
  final bool glow;
  final bool enableBlur;
  final bool showShadow;

  @override
  State<DaGlassCircleButton> createState() => _DaGlassCircleButtonState();
}

class _DaGlassCircleButtonState extends State<DaGlassCircleButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final enabled = widget.onPressed != null;

    final Color? customFill = widget.glow
        ? (!enabled
              ? da.well
              : _hovered
              ? da.glowHover
              : da.glow)
        : !enabled
        ? da.well
        : null;

    final fg = !enabled
        ? da.ink3
        : widget.glow
        ? da.onGlow
        : widget.iconColor ?? (widget.selected ? da.amber : da.ink);

    final circle = DaGlassPanel(
      material: widget.material,
      borderRadius: da.borderRadiusFull,
      width: widget.size,
      height: widget.size,
      color: customFill,
      enableBlur: widget.enableBlur && !widget.glow && enabled,
      showShadow: widget.showShadow,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: (!widget.glow && _hovered && enabled)
              ? da.hover
              : Colors.transparent,
          shape: BoxShape.circle,
          border: _focused ? Border.all(color: da.amber, width: 1.5) : null,
        ),
        child: Center(
          child:
              widget.child ??
              Icon(widget.icon, size: widget.iconSize, color: fg),
        ),
      ),
    );

    Widget interactive = Semantics(
      button: true,
      enabled: enabled,
      selected: widget.selected,
      label: widget.semanticLabel ?? widget.tooltip,
      child: Focus(
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: (_, event) {
          if (enabled &&
              event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.space)) {
            widget.onPressed?.call();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: DaPressFeedback(
          variant: DaPressVariant.capsule,
          enabled: enabled,
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onTap: widget.onPressed,
          onHoverChanged: (hovered) => setState(() => _hovered = hovered),
          child: circle,
        ),
      ),
    );

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      interactive = Tooltip(message: widget.tooltip!, child: interactive);
    }

    return interactive;
  }
}

BorderRadius _insetBorderRadius(BorderRadius radius, double inset) {
  Radius shrink(Radius r) => Radius.elliptical(
    (r.x - inset).clamp(0.0, double.infinity),
    (r.y - inset).clamp(0.0, double.infinity),
  );
  return BorderRadius.only(
    topLeft: shrink(radius.topLeft),
    topRight: shrink(radius.topRight),
    bottomLeft: shrink(radius.bottomLeft),
    bottomRight: shrink(radius.bottomRight),
  );
}

class _DaGlassRimPainter extends CustomPainter {
  const _DaGlassRimPainter({
    required this.borderRadius,
    required this.topColor,
    required this.bottomColor,
    required this.strokeWidth,
  });

  final BorderRadius borderRadius;
  final Color topColor;
  final Color bottomColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final inset = strokeWidth / 2;
    final rect = Rect.fromLTWH(
      inset,
      inset,
      (size.width - strokeWidth).clamp(0.0, size.width),
      (size.height - strokeWidth).clamp(0.0, size.height),
    );
    final rrect = borderRadius.toRRect(rect);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = ui.Gradient.linear(
        Offset(0, rect.top),
        Offset(0, rect.bottom),
        <Color>[topColor, bottomColor],
      );
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _DaGlassRimPainter oldDelegate) {
    return oldDelegate.borderRadius != borderRadius ||
        oldDelegate.topColor != topColor ||
        oldDelegate.bottomColor != bottomColor ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

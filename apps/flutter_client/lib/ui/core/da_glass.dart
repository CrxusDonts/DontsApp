// Shares Flutter Material semantics/tooltips with workspace controls.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'da_motion.dart';
import 'da_tokens.dart';

/// Surface roles used by existing panels, toolbars and the embedded editor.
enum DaGlassMaterial { glass, clear, chrome, reading }

/// Soft surfaces paint *behind* their content. A foreground painter over an
/// AppKitView makes FlutterMutatorView ignore clicks into WKWebView on macOS.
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
    this.showShadow = true,
    this.shadows,
    this.showRim = true,
    this.color,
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
    this.showShadow = true,
    this.shadows,
    this.showRim = true,
    this.color,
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
    this.showShadow = true,
    this.shadows,
    this.showRim = true,
    this.color,
  }) : material = DaGlassMaterial.chrome;

  /// Opaque surface suitable for embedded platform views.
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
  }) : material = DaGlassMaterial.reading;

  final Widget child;
  final DaGlassMaterial material;
  final double? radius;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final BoxConstraints? constraints;
  final bool showShadow;
  final List<BoxShadow>? shadows;
  final bool showRim;
  final Color? color;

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
    final fill =
        color ??
        switch (material) {
          DaGlassMaterial.reading => da.readingSurface,
          DaGlassMaterial.chrome => da.glassChrome,
          DaGlassMaterial.clear || DaGlassMaterial.glass => da.surface,
        };
    final edge = showRim ? (highContrast ? 1.5 : 1.0) : 0.0;
    final rim = highContrast ? da.ink : da.hairline;
    final content = padding == null
        ? child
        : Padding(padding: padding!, child: child);
    // Preserve the full hit area of controls. Only the reading sheet needs an
    // inset clip: its platform view draws an opaque background of its own.
    final inset = material == DaGlassMaterial.reading ? edge : 0.0;
    return Container(
      margin: margin,
      width: width,
      height: height,
      constraints: constraints,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: resolvedRadius,
        boxShadow: showShadow && !highContrast
            ? (shadows ?? da.shadowGlass)
            : null,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: resolvedRadius,
          border: showRim ? Border.all(color: rim, width: edge) : null,
        ),
        child: Padding(
          padding: EdgeInsets.all(inset),
          child: ClipRRect(
            borderRadius: _insetBorderRadius(resolvedRadius, inset),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// Shared toolbar surface with a generous corner around its inner controls.
class DaGlassCapsule extends StatelessWidget {
  const DaGlassCapsule({
    super.key,
    required this.child,
    this.material = DaGlassMaterial.chrome,
    this.padding,
    this.margin,
    this.height,
    this.constraints,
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
  final bool showShadow;
  final List<BoxShadow>? shadows;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return DaGlassPanel(
      material: material,
      borderRadius: context.da.borderRadiusPanel,
      padding: padding,
      margin: margin,
      height: height,
      constraints: constraints,
      showShadow: showShadow,
      shadows: shadows,
      color: color,
      child: child,
    );
  }
}

/// Static reading sheet, free of [BackdropFilter] and dynamic clip animations so embedded
/// `WKWebView` / `AppKitView` / `AndroidViewSurface` editors stay flicker-free.
class DaReadingSheet extends StatelessWidget {
  const DaReadingSheet({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.showShadow = true,
    this.radius,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final bool showShadow;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return DaGlassPanel.reading(
      radius: radius ?? da.radiusHeroPanel,
      padding: padding,
      margin: margin,
      showShadow: showShadow,
      child: child,
    );
  }
}

/// Detached action or avatar. Use DaIconButton for inline toolbar controls.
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
  final bool showShadow;

  @override
  State<DaGlassCircleButton> createState() => _DaGlassCircleButtonState();
}

class _DaGlassCircleButtonState extends State<DaGlassCircleButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final enabled = widget.onPressed != null;

    final Color? customFill = widget.glow
        ? (!enabled
              ? da.well
              : _hovered
              ? da.actionHover
              : da.action)
        : !enabled
        ? da.well
        : null;

    final fg = !enabled
        ? da.ink3
        : widget.glow
        ? da.onAction
        : widget.iconColor ?? (widget.selected ? da.accentFg : da.ink2);

    final circle = DaGlassPanel(
      material: widget.material,
      borderRadius: da.borderRadiusFull,
      width: widget.size,
      height: widget.size,
      color: customFill,
      showShadow: widget.showShadow,
      showRim: !widget.glow || !enabled,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: (!widget.glow && _hovered && enabled)
              ? da.hover
              : Colors.transparent,
          shape: BoxShape.circle,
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
      child: DaPressFeedback(
        focusRadius: da.borderRadiusFull,
        focusColor: widget.glow ? da.onAction : null,
        variant: DaPressVariant.capsule,
        enabled: enabled,
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onTap: widget.onPressed,
        onHoverChanged: (hovered) => setState(() => _hovered = hovered),
        child: circle,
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

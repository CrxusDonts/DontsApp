import 'dart:math' as math;
import 'dart:ui' as ui;

// Shares Flutter Material Scaffold for convenience atmosphere shell.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'da_tokens.dart';

/// Atmospheric sky/glow variants from `DESIGN.md` §4.
enum DaAtmosphereVariant {
  /// Default calm mist + localized top-right glow for writing, lists, settings.
  quiet,

  /// Tall sky mist + localized solar glow + soft cream disc for Home & Login.
  scenic,

  /// Warm evening dusk mist + broader glow for milestone/celebratory receipts.
  warmScenic,
}

/// Paints the Native atmospheric canvas (`#F6F6F4` / `#141A22` + cool sky mist
/// top-left + localized warm amber glow top-right) behind [child] or as a
/// standalone full-bleed background layer.
///
/// Always degrades to flat [DaTokens.canvas] when
/// [MediaQuery.highContrastOf] is active.
class DaAtmosphereBackdrop extends StatelessWidget {
  const DaAtmosphereBackdrop({
    super.key,
    this.variant = DaAtmosphereVariant.quiet,
    this.child,
  });

  final DaAtmosphereVariant variant;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final backdrop = IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _DaAtmospherePainter(
              tokens: da,
              variant: variant,
              highContrast: highContrast,
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
    if (child == null) return backdrop;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Positioned.fill(child: backdrop),
        child!,
      ],
    );
  }
}

/// Convenience [Scaffold] with [DaAtmosphereBackdrop] painted edge-to-edge
/// behind [SafeArea] and status/navigation insets.
class DaAtmosphereScaffold extends StatelessWidget {
  const DaAtmosphereScaffold({
    super.key,
    this.variant = DaAtmosphereVariant.quiet,
    required this.body,
    this.resizeToAvoidBottomInset,
  });

  final DaAtmosphereVariant variant;
  final Widget body;
  final bool? resizeToAvoidBottomInset;

  @override
  Widget build(BuildContext context) {
    return DaAtmosphereBackdrop(
      variant: variant,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: resizeToAvoidBottomInset,
        body: body,
      ),
    );
  }
}

class _DaAtmospherePainter extends CustomPainter {
  const _DaAtmospherePainter({
    required this.tokens,
    required this.variant,
    required this.highContrast,
  });

  final DaTokens tokens;
  final DaAtmosphereVariant variant;
  final bool highContrast;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final fullRect = Offset.zero & size;
    final dark = tokens.brightness == Brightness.dark;

    // 1. Base warm-white / midnight canvas
    canvas.drawRect(fullRect, Paint()..color = tokens.canvas);
    if (highContrast) return;

    // 2. Vertical sky mist gradient (cool top-left stays visible)
    switch (variant) {
      case DaAtmosphereVariant.quiet:
        final mistHeight = dark ? 470.0 : 330.0;
        final mistRect = Rect.fromLTWH(0, 0, size.width, mistHeight);
        final mistAlpha = dark ? 1.0 : 0.90;
        canvas.drawRect(
          mistRect,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset.zero,
              Offset(0, mistHeight),
              <Color>[
                tokens.mist.withValues(alpha: mistAlpha),
                tokens.mist.withValues(alpha: 0),
              ],
            ),
        );
      case DaAtmosphereVariant.scenic:
        const mistHeight = 580.0;
        final mistRect = Rect.fromLTWH(0, 0, size.width, mistHeight);
        final midColor = dark
            ? const Color(0xFF222E3E)
            : const Color(0xFFF3EFE8);
        canvas.drawRect(
          mistRect,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset.zero,
              const Offset(0, mistHeight),
              <Color>[tokens.mist, midColor, tokens.canvas],
              <double>[0.0, 0.56, dark ? 1.0 : 0.82],
            ),
        );
      case DaAtmosphereVariant.warmScenic:
        const mistHeight = 540.0;
        final mistRect = Rect.fromLTWH(0, 0, size.width, mistHeight);
        final midColor = dark
            ? const Color(0xFF292932)
            : const Color(0xFFF3EFE8);
        canvas.drawRect(
          mistRect,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset.zero,
              const Offset(0, mistHeight),
              <Color>[tokens.dusk, midColor, tokens.canvas],
              const <double>[0.0, 0.63, 1.0],
            ),
        );
    }

    final skyGlow = dark ? const Color(0xFFEA9E64) : tokens.glow;
    // 3. Localized warm amber glow near top-right (+ soft cream disc on scenic)
    switch (variant) {
      case DaAtmosphereVariant.quiet:
        final center = Offset(size.width * 0.92, dark ? 60 : 85);
        final radius = dark ? math.min(size.width * 0.75, 450.0) : 250.0;
        final glowPaint = Paint()
          ..shader = ui.Gradient.radial(center, radius, <Color>[
            skyGlow.withValues(alpha: dark ? 0.28 : 0.34),
            skyGlow.withValues(alpha: 0),
          ]);
        canvas.drawCircle(center, radius, glowPaint);
      case DaAtmosphereVariant.scenic:
        final center = Offset(size.width * 0.80, 175);
        final radius = dark
            ? math.min(size.width * 0.56, 480.0)
            : math.max(1.0, math.min(size.width * 0.5, 420.0));
        final glowPaint = Paint()
          ..shader = ui.Gradient.radial(
            center,
            radius,
            <Color>[
              skyGlow.withValues(alpha: dark ? 0.32 : 0.55),
              skyGlow.withValues(alpha: dark ? 0.12 : 0.16),
              skyGlow.withValues(alpha: 0),
            ],
            const <double>[0.0, 0.33, 1.0],
          );
        canvas.drawCircle(center, radius, glowPaint);
        _drawScenicDisc(canvas, center, dark: dark);
      case DaAtmosphereVariant.warmScenic:
        final center = Offset(size.width * 0.80, 300);
        final radius = math.max(1.0, math.min(size.width * 0.78, 620.0));
        final glowPaint = Paint()
          ..shader = ui.Gradient.radial(
            center,
            radius,
            <Color>[
              skyGlow.withValues(alpha: dark ? 0.34 : 0.85),
              skyGlow.withValues(alpha: dark ? 0.14 : 0.36),
              skyGlow.withValues(alpha: 0),
            ],
            const <double>[0.0, 0.38, 1.0],
          );
        canvas.drawCircle(center, radius, glowPaint);
        _drawScenicDisc(canvas, center, dark: dark);
    }
  }

  void _drawScenicDisc(Canvas canvas, Offset center, {required bool dark}) {
    final discPaint = Paint()
      ..color = dark
          ? tokens.glow.withValues(alpha: 0.22)
          : const Color(0xFFFFFBF0).withValues(alpha: 0.92)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, dark ? 9 : 5);
    canvas.drawCircle(center, 15, discPaint);
  }

  @override
  bool shouldRepaint(covariant _DaAtmospherePainter oldDelegate) {
    return oldDelegate.variant != variant ||
        oldDelegate.highContrast != highContrast ||
        oldDelegate.tokens.brightness != tokens.brightness ||
        oldDelegate.tokens.canvas != tokens.canvas ||
        oldDelegate.tokens.mist != tokens.mist ||
        oldDelegate.tokens.glow != tokens.glow ||
        oldDelegate.tokens.dusk != tokens.dusk;
  }
}

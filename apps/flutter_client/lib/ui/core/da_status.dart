import 'package:flutter/widgets.dart';

import 'da_loading.dart';
import 'da_motion.dart';
import 'da_tokens.dart';

/// Semantic tones for [DaStatusPill] and status indicators.
enum DaStatusTone { neutral, primary, success, warning, danger }

/// Small status dot that gently breathes when [breathing] is true and ambient
/// animations are allowed by [DaMotion.shouldAnimateAmbient].
///
/// Degrades to a static dot (zero running tickers) under reduced motion or
/// `DaMotion.disableContinuousAnimations = true`, keeping `pumpAndSettle()`
/// deterministic in tests.
class DaBreathingDot extends StatefulWidget {
  const DaBreathingDot({
    super.key,
    required this.color,
    this.size = 7,
    this.breathing = false,
  });

  final Color color;
  final double size;
  final bool breathing;

  @override
  State<DaBreathingDot> createState() => _DaBreathingDotState();
}

class _DaBreathingDotState extends State<DaBreathingDot>
    with TickerProviderStateMixin {
  AnimationController? _controller;
  CurvedAnimation? _curved;
  Animation<double>? _opacity;
  Animation<double>? _scale;
  bool _animating = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant DaBreathingDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.breathing != widget.breathing) {
      _syncController();
    }
  }

  void _syncController() {
    final animate = widget.breathing && DaMotion.shouldAnimateAmbient(context);
    _animating = animate;
    if (animate) {
      var controller = _controller;
      if (controller == null) {
        controller = AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 1400),
        );
        _controller = controller;
        final curved = CurvedAnimation(
          parent: controller,
          curve: Curves.easeInOut,
        );
        _curved = curved;
        _opacity = Tween<double>(begin: 0.42, end: 1.0).animate(curved);
        _scale = Tween<double>(begin: 0.85, end: 1.0).animate(curved);
      }
      if (!controller.isAnimating) {
        controller.repeat(reverse: true);
      }
    } else {
      _controller?.stop(canceled: true);
      _controller?.reset();
    }
  }

  @override
  void dispose() {
    _curved?.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dot = SizedBox.square(
      dimension: widget.size,
      child: DecoratedBox(
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      ),
    );
    final controller = _controller;
    if (!_animating || controller == null) {
      return dot;
    }
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        return Opacity(
          opacity: _opacity!.value,
          child: Transform.scale(scale: _scale!.value, child: child),
        );
      },
      child: dot,
    );
  }
}

/// Native capsule status pill (`9999px` radius + soft tinted fill) that always
/// pairs semantic color with visible [label] text.
class DaStatusPill extends StatelessWidget {
  const DaStatusPill({
    super.key,
    required this.label,
    this.tone = DaStatusTone.neutral,
    this.showDot = false,
    this.breathing = false,
    this.icon,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
  });

  final String label;
  final DaStatusTone tone;
  final bool showDot;
  final bool breathing;
  final IconData? icon;
  final EdgeInsetsGeometry padding;

  ({Color bg, Color fg, Color dot}) _palette(DaTokens da) {
    return switch (tone) {
      DaStatusTone.neutral => (bg: da.well, fg: da.ink2, dot: da.ink2),
      DaStatusTone.primary => (
        bg: da.accentSoft,
        fg: da.accentFg,
        dot: da.amber,
      ),
      DaStatusTone.success => (
        bg: da.successTint,
        fg: da.success,
        dot: da.success,
      ),
      DaStatusTone.warning => (
        bg: da.warningTint,
        fg: da.accentFg,
        dot: da.amber,
      ),
      DaStatusTone.danger => (bg: da.dangerTint, fg: da.danger, dot: da.danger),
    };
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final palette = _palette(da);

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: palette.bg,
        borderRadius: da.borderRadiusFull,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (showDot || breathing) ...<Widget>[
            if (breathing)
              DaSpinner(color: palette.dot)
            else
              DaBreathingDot(color: palette.dot),
            const SizedBox(width: 6),
          ] else if (icon != null) ...<Widget>[
            Icon(icon, size: 12, color: palette.fg),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: da.uiTextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.2,
              color: palette.fg,
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact monospace diff line-count pill (`+N` / `-N`).
class DaDiffStatPill extends StatelessWidget {
  const DaDiffStatPill({
    super.key,
    required this.label,
    required this.added,
    this.horizontalPadding = 7,
  });

  final String label;
  final bool added;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final bg = added ? da.successTint : da.dangerTint;
    final fg = added ? da.success : da.danger;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: da.borderRadiusRibbon),
      child: Text(
        label,
        style: da.monoTextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          height: 1.2,
          color: fg,
        ),
      ),
    );
  }
}

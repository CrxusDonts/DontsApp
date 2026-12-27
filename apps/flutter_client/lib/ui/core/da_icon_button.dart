// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'da_loading.dart';
import 'da_motion.dart';
import 'da_responsive.dart';
import 'da_tokens.dart';

/// Inline actions share one focus outline, selected surface and tooltip.
/// Material handles keyboard activation, hover, disabled state and touch.
class DaIconButton extends StatelessWidget {
  const DaIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.focusNode,
    this.selected = false,
    this.color,
    this.selectedColor,
    this.busy = false,
    this.animateIcon = false,
    this.size = 32,
    this.iconSize = 16,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;
  final bool selected;
  final Color? color;
  final Color? selectedColor;
  final bool busy;
  final bool animateIcon;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final extent = daControlExtent(context, size);
    final tint = selected ? selectedColor ?? da.accentFg : color ?? da.ink2;
    final iconWidget = Icon(icon, key: ValueKey(icon), size: iconSize);
    final content = busy
        ? DaSpinner(size: iconSize, color: onPressed == null ? da.ink3 : tint)
        : animateIcon && !DaMotion.isReduced(context)
        ? AnimatedSwitcher(
            duration: DaMotion.snappyDuration,
            reverseDuration: DaMotion.fadeFastOf(context),
            switchInCurve: DaMotion.snappyCurve,
            switchOutCurve: DaMotion.tactileCurve,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.82, end: 1).animate(animation),
                child: RotationTransition(
                  turns: Tween<double>(begin: -0.08, end: 0).animate(animation),
                  child: child,
                ),
              ),
            ),
            child: iconWidget,
          )
        : iconWidget;

    return DaAnimatedSurface(
      duration: DaMotion.fadeOverlayOf(context),
      curve: DaMotion.snappyCurve,
      width: extent,
      height: extent,
      decoration: BoxDecoration(
        borderRadius: da.borderRadiusRibbon,
        color: selected ? da.accentSoft : Colors.transparent,
      ),
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: IconButton(
          focusNode: focusNode,
          isSelected: selected ? true : null,
          onPressed: onPressed,
          iconSize: iconSize,
          icon: Semantics(
            label: tooltip,
            excludeSemantics: true,
            child: content,
          ),
          style:
              IconButton.styleFrom(
                fixedSize: Size.square(extent),
                minimumSize: Size.square(extent),
                maximumSize: Size.square(extent),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: da.borderRadiusRibbon,
                ),
                foregroundColor: tint,
                disabledForegroundColor: da.ink3,
                hoverColor: da.hover,
                focusColor: da.hover,
                highlightColor: da.ring,
              ).copyWith(
                side: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.focused)
                      ? BorderSide(color: da.accent, width: 1.5)
                      : BorderSide.none,
                ),
              ),
        ),
      ),
    );
  }
}

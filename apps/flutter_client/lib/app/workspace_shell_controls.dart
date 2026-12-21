// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/core/ui_core.dart';

/// Native sidebar navigation row with capsule active pill (`well` fill, amber
/// icon, semibold ink label), bare icons, amber focus ring, and zero ripple.
class WorkspaceNavItem extends StatefulWidget {
  const WorkspaceNavItem({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.selected = false,
    this.trailing,
    this.tooltip,
    this.managedSelectionBackground = false,
    this.verticalPadding = 1.5,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool selected;
  final Widget? trailing;
  final String? tooltip;
  final bool managedSelectionBackground;
  final double verticalPadding;

  @override
  State<WorkspaceNavItem> createState() => _WorkspaceNavItemState();
}

class _WorkspaceNavItemState extends State<WorkspaceNavItem> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final background = widget.selected
        ? (widget.managedSelectionBackground ? Colors.transparent : da.well)
        : _pressed || _hovered
        ? da.hover
        : Colors.transparent;
    final iconColor = widget.selected
        ? da.amber
        : _hovered
        ? da.ink
        : da.ink2;
    final labelColor = widget.selected || _hovered ? da.ink : da.ink2;

    Widget row = Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: Focus(
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.space)) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: DaPressFeedback(
          variant: DaPressVariant.row,
          onTap: widget.onTap,
          onHoverChanged: (hovered) => setState(() => _hovered = hovered),
          onPressedChanged: (pressed) => setState(() => _pressed = pressed),
          child: DaAnimatedSurface(
            duration: DaMotion.fadeOverlayOf(context),
            curve: DaMotion.snappyCurve,
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              color: background,
              borderRadius: da.borderRadiusFull,
              border: _focused ? Border.all(color: da.amber, width: 1.5) : null,
            ),
            child: Row(
              children: <Widget>[
                TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: iconColor),
                  duration: DaMotion.fadeOverlayOf(context),
                  curve: DaMotion.snappyCurve,
                  builder: (context, color, _) =>
                      Icon(widget.icon, size: 16, color: color ?? iconColor),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: labelColor),
                    duration: DaMotion.fadeOverlayOf(context),
                    curve: DaMotion.snappyCurve,
                    builder: (context, color, _) => Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: da.uiTextStyle(
                        fontSize: 13.5,
                        fontWeight: widget.selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                        height: 1.25,
                        color: color ?? labelColor,
                      ),
                    ),
                  ),
                ),
                if (widget.trailing != null) ...<Widget>[
                  const SizedBox(width: 6),
                  widget.trailing!,
                ],
              ],
            ),
          ),
        ),
      ),
    );

    if (widget.tooltip != null) {
      row = Tooltip(message: widget.tooltip!, child: row);
    }

    if (widget.verticalPadding <= 0) return row;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: widget.verticalPadding),
      child: row,
    );
  }
}

/// Compact Native circular icon button with amber selected highlight, hover
/// transition, required accessible tooltip, and no Material ripple.
class WorkspaceIconButton extends StatefulWidget {
  const WorkspaceIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.selected = false,
    this.busy = false,
    this.animateIcon = false,
    this.size = 30,
    this.iconSize = 15,
    this.color,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool selected;
  final bool busy;
  final bool animateIcon;
  final double size;
  final double iconSize;
  final Color? color;

  @override
  State<WorkspaceIconButton> createState() => _WorkspaceIconButtonState();
}

class _WorkspaceIconButtonState extends State<WorkspaceIconButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final enabled = widget.onPressed != null;
    final bg = widget.selected
        ? da.well
        : (_hovered && enabled ? da.hover : Colors.transparent);
    final fg = !enabled
        ? da.ink3
        : widget.selected
        ? da.amber
        : widget.color ?? (_hovered ? da.ink : da.ink2);

    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.tooltip,
        child: Focus(
          onFocusChange: (focused) => setState(() => _focused = focused),
          onKeyEvent: (node, event) {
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
            cursor: enabled
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onTap: widget.onPressed,
            onHoverChanged: (hovered) => setState(() => _hovered = hovered),
            child: DaAnimatedSurface(
              duration: DaMotion.fadeOverlayOf(context),
              curve: DaMotion.snappyCurve,
              width: widget.size,
              height: widget.size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: da.borderRadiusFull,
                border: _focused
                    ? Border.all(color: da.amber, width: 1.5)
                    : null,
              ),
              child: widget.busy
                  ? DaSpinner(color: fg)
                  : widget.animateIcon
                  ? AnimatedSwitcher(
                      duration: DaMotion.resolve(
                        context,
                        DaMotion.snappyDuration,
                      ),
                      reverseDuration: DaMotion.fadeFastOf(context),
                      switchInCurve: DaMotion.snappyCurve,
                      switchOutCurve: DaMotion.tactileCurve,
                      transitionBuilder: (child, animation) {
                        if (DaMotion.isReduced(context)) return child;
                        return FadeTransition(
                          opacity: animation,
                          child: ScaleTransition(
                            scale: Tween<double>(
                              begin: 0.72,
                              end: 1.0,
                            ).animate(animation),
                            child: RotationTransition(
                              turns: Tween<double>(
                                begin: -0.08,
                                end: 0.0,
                              ).animate(animation),
                              child: child,
                            ),
                          ),
                        );
                      },
                      child: Icon(
                        widget.icon,
                        key: ValueKey(widget.icon),
                        size: widget.iconSize,
                        color: fg,
                      ),
                    )
                  : Icon(widget.icon, size: widget.iconSize, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}

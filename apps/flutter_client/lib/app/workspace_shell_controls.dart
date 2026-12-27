// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../ui/core/ui_core.dart';

/// Sidebar links share the active tint and shape of the sliding indicator.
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
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final background = widget.selected
        ? (widget.managedSelectionBackground
              ? Colors.transparent
              : da.accentSoft)
        : _pressed || _hovered
        ? da.hover
        : Colors.transparent;
    final iconColor = widget.selected
        ? da.accentFg
        : _hovered
        ? da.ink
        : da.ink2;
    final labelColor = widget.selected
        ? da.accentFg
        : (_hovered ? da.ink : da.ink2);

    Widget row = Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: DaPressFeedback(
        focusRadius: da.borderRadiusRibbon,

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
            borderRadius: da.borderRadiusRibbon,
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

class WorkspaceIconButton extends DaIconButton {
  const WorkspaceIconButton({
    super.key,
    required super.tooltip,
    required super.icon,
    required super.onPressed,
    super.selected,
    super.busy,
    super.animateIcon,
    super.size = 30,
    super.iconSize = 15,
    super.color,
  });
}

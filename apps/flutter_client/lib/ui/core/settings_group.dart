// Shares Flutter Material Ink/Divider semantics with workspace pages.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'da_glass.dart';
import 'da_motion.dart';
import 'da_tokens.dart';

/// Native page section title + muted subtitle header.
class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader({
    super.key,
    required this.title,
    this.description,
    this.trailing,
  });

  final String title;
  final String? description;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: da.uiTextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    letterSpacing: -0.35,
                    color: da.fg,
                  ),
                ),
                if (description != null) ...<Widget>[
                  const SizedBox(height: 5),
                  Text(
                    description!,
                    style: da.uiTextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: da.fgMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 12),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Group related preference rows in a single outlined panel.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    this.title,
    this.trailing,
    this.footer,
    required this.children,
    this.margin = const EdgeInsets.only(bottom: 14),
  });

  /// Optional 15px/w600 `ink2` section label above the panel.
  final String? title;

  /// Optional widget aligned to the right of [title].
  final Widget? trailing;

  /// Optional muted caption rendered below the panel.
  final String? footer;

  /// Rows rendered inside the group; 0.5px hairlines are inserted between items
  /// with no trailing divider after the final row.
  final List<Widget> children;

  /// Outer spacing around the group. Defaults to `14px` bottom gap.
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final visibleChildren = children;

    return Padding(
      padding: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (title != null || trailing != null)
            Padding(
              padding: const EdgeInsets.only(left: 18, right: 18, bottom: 8),
              child: Row(
                children: <Widget>[
                  if (title != null)
                    Expanded(
                      child: Text(
                        title!,
                        style: da.uiTextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                          color: da.ink2,
                        ),
                      ),
                    ),
                  ?trailing,
                ],
              ),
            ),
          DaGlassPanel(
            radius: da.radiusPanel,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (var i = 0; i < visibleChildren.length; i++) ...<Widget>[
                  visibleChildren[i],
                  if (i < visibleChildren.length - 1)
                    Divider(
                      height: 0.5,
                      thickness: 0.5,
                      indent: 18,
                      color: da.hairline,
                    ),
                ],
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.only(left: 18, right: 18, top: 8),
              child: Text(
                footer!,
                style: da.uiTextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: da.ink2,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Single row inside a [SettingsGroup]: system-UI title + optional description
/// on the left, control on the right, and optional inline [expandedChild].
class SettingsRow extends StatefulWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.description,
    this.descriptionMaxLines = 2,
    this.leading,
    this.trailing,
    this.expandedChild,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
  });

  final String title;
  final String? description;
  final int? descriptionMaxLines;
  final Widget? leading;
  final Widget? trailing;
  final Widget? expandedChild;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  State<SettingsRow> createState() => _SettingsRowState();
}

class _SettingsRowState extends State<SettingsRow> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final interactive = widget.onTap != null;

    final labelColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          widget.title,
          style: da.uiTextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            height: 1.35,
            color: da.ink,
          ),
        ),
        if (widget.description != null) ...<Widget>[
          const SizedBox(height: 2),
          Text(
            widget.description!,
            maxLines: widget.descriptionMaxLines,
            overflow: widget.descriptionMaxLines != null
                ? TextOverflow.ellipsis
                : null,
            style: da.uiTextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w400,
              height: 1.4,
              color: da.ink2,
            ),
          ),
        ],
      ],
    );

    final keepInlineTrailing =
        widget.trailing is Switch || widget.trailing is ShadSwitch;

    Widget rowContent = Padding(
      padding: widget.padding,
      child: widget.trailing == null || keepInlineTrailing
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                if (widget.leading != null) ...<Widget>[
                  widget.leading!,
                  const SizedBox(width: 12),
                ],
                Expanded(child: labelColumn),
                if (widget.trailing != null) ...<Widget>[
                  const SizedBox(width: 12),
                  widget.trailing!,
                ],
              ],
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final stackTrailing =
                    constraints.hasBoundedWidth && constraints.maxWidth < 420;
                if (!stackTrailing) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      if (widget.leading != null) ...<Widget>[
                        widget.leading!,
                        const SizedBox(width: 12),
                      ],
                      Expanded(child: labelColumn),
                      const SizedBox(width: 12),
                      widget.trailing!,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        if (widget.leading != null) ...<Widget>[
                          widget.leading!,
                          const SizedBox(width: 12),
                        ],
                        Expanded(child: labelColumn),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: widget.trailing!,
                    ),
                  ],
                );
              },
            ),
    );

    if (interactive) {
      rowContent = DaPressFeedback(
        focusRadius: da.borderRadiusRibbon,

        variant: DaPressVariant.row,
        onTap: widget.onTap,
        onHoverChanged: (hovered) => setState(() => _hovered = hovered),
        onPressedChanged: (pressed) => setState(() => _pressed = pressed),
        child: DaAnimatedSurface(
          duration: DaMotion.fadeOverlayOf(context),
          curve: DaMotion.snappyCurve,
          decoration: BoxDecoration(
            color: _hovered || _pressed ? da.hover : Colors.transparent,
          ),
          child: rowContent,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        rowContent,
        DaAnimatedDisclosure(
          expanded: widget.expandedChild != null,
          child: widget.expandedChild == null
              ? null
              : Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: da.well.withValues(alpha: 0.55),
                    border: Border(
                      top: BorderSide(color: da.hairline, width: 0.5),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                  child: widget.expandedChild,
                ),
        ),
      ],
    );
  }
}

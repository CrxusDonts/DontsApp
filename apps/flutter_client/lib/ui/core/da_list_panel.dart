// Shares Flutter Material Divider/Semantics with workspace pages.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'da_glass.dart';
import 'da_motion.dart';
import 'da_tokens.dart';

export 'da_panel_tiles.dart';

/// Visual state for a [DaListRow]. At most one row per list should be [current].
enum DaListRowState { normal, current, inactive }

/// Native 26px floating glass list panel (`DESIGN.md` §4).
///
/// Renders optional 15pt/w600 `ink2` section [title] above the panel, wraps
/// [children] with 4pt vertical padding, and separates rows with 0.5pt
/// [DaTokens.hairline] dividers inset by [dividerIndent] (default `60.0`).
class DaListPanel extends StatelessWidget {
  const DaListPanel({
    super.key,
    required this.children,
    this.title,
    this.trailing,
    this.footer,
    this.material = DaGlassMaterial.glass,
    this.enableBlur = true,
    this.dividerIndent = 60.0,
    this.showDividers = true,
    this.margin = EdgeInsets.zero,
    this.padding = const EdgeInsets.symmetric(vertical: 4),
  });

  final List<Widget> children;
  final String? title;
  final Widget? trailing;
  final String? footer;
  final DaGlassMaterial material;
  final bool enableBlur;
  final double dividerIndent;
  final bool showDividers;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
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
            material: material,
            radius: da.radiusPanel,
            enableBlur: enableBlur,
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (var i = 0; i < children.length; i++) ...<Widget>[
                  children[i],
                  if (showDividers && i < children.length - 1)
                    Divider(
                      height: 0.5,
                      thickness: 0.5,
                      indent: dividerIndent,
                      endIndent: 0,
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
                  fontSize: 13,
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

/// Native list row (54pt single-line / 66pt with [subtitle]), bare 18pt icon in
/// a 30pt leading column, 12pt gap, tabular trailing value, optional chevron,
/// and optional [isCurrent] amber highlight.
class DaListRow extends StatefulWidget {
  const DaListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.trailingText,
    this.trailing,
    this.showChevron = false,
    this.isCurrent = false,
    this.state,
    this.dense = false,
    this.onTap,
    this.padding,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? leading;
  final String? trailingText;
  final Widget? trailing;
  final bool showChevron;
  final bool isCurrent;
  final DaListRowState? state;
  final bool dense;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;

  @override
  State<DaListRow> createState() => _DaListRowState();
}

class _DaListRowState extends State<DaListRow> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  DaListRowState get _resolvedState =>
      widget.state ??
      (widget.isCurrent ? DaListRowState.current : DaListRowState.normal);

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final state = _resolvedState;
    final interactive = widget.onTap != null;
    final hasSubtitle = widget.subtitle != null && widget.subtitle!.isNotEmpty;
    final minHeight = widget.dense
        ? (hasSubtitle ? 54.0 : 44.0)
        : (hasSubtitle ? 66.0 : 54.0);

    final iconColor = switch (state) {
      DaListRowState.current => da.amber,
      DaListRowState.inactive => da.ink3,
      DaListRowState.normal => da.ink2,
    };
    final titleColor = state == DaListRowState.inactive ? da.ink2 : da.ink;
    final subtitleColor = state == DaListRowState.current ? da.amber : da.ink2;
    final trailingColor = state == DaListRowState.current ? da.ink : da.ink2;

    final Widget? leadingSlot = widget.leading != null
        ? SizedBox(width: 30, child: Center(child: widget.leading))
        : widget.icon != null
        ? SizedBox(
            width: 30,
            child: Center(
              child: Icon(
                widget.icon,
                size: widget.dense ? 16 : 18,
                color: iconColor,
              ),
            ),
          )
        : null;

    Widget row = AnimatedContainer(
      duration: DaMotion.overlayOf(context),
      curve: DaMotion.curve,
      constraints: BoxConstraints(minHeight: minHeight),
      padding:
          widget.padding ??
          const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      decoration: BoxDecoration(
        color: interactive && (_hovered || _pressed)
            ? da.hover
            : Colors.transparent,
        border: _focused ? Border.all(color: da.amber, width: 1.5) : null,
      ),
      child: Row(
        children: <Widget>[
          if (leadingSlot != null) ...<Widget>[
            leadingSlot,
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: da.uiTextStyle(
                    fontSize: widget.dense ? 15 : 17,
                    fontWeight: state == DaListRowState.current
                        ? FontWeight.w600
                        : FontWeight.w400,
                    height: 1.3,
                    color: titleColor,
                  ),
                ),
                if (hasSubtitle) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    widget.subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(
                      fontSize: widget.dense ? 13 : 15,
                      fontWeight: FontWeight.w400,
                      height: 1.3,
                      color: subtitleColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (widget.trailing != null ||
              widget.trailingText != null ||
              widget.showChevron) ...<Widget>[
            const SizedBox(width: 10),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (widget.trailing != null)
                  widget.trailing!
                else if (widget.trailingText != null)
                  Text(
                    widget.trailingText!,
                    style: da.tabularTextStyle(
                      fontSize: widget.dense ? 14 : 17,
                      fontWeight: state == DaListRowState.current
                          ? FontWeight.w600
                          : FontWeight.w400,
                      height: 1.3,
                      color: trailingColor,
                    ),
                  ),
                if (widget.showChevron) ...<Widget>[
                  if (widget.trailing != null || widget.trailingText != null)
                    const SizedBox(width: 8),
                  Icon(LucideIcons.chevronRight, size: 14, color: da.ink3),
                ],
              ],
            ),
          ],
        ],
      ),
    );

    if (!interactive) return row;

    return Semantics(
      button: true,
      selected: state == DaListRowState.current,
      child: Focus(
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.space)) {
            widget.onTap?.call();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: widget.onTap,
            child: DaMotion.isReduced(context)
                ? row
                : AnimatedScale(
                    scale: _pressed ? 0.985 : 1.0,
                    duration: DaMotion.pressOf(context),
                    curve: DaMotion.curve,
                    child: AnimatedOpacity(
                      opacity: _pressed ? 0.78 : 1.0,
                      duration: DaMotion.pressOf(context),
                      curve: DaMotion.curve,
                      child: row,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

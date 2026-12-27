// Shares Flutter Material Colors/Semantics with workspace pages.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'da_figure.dart';
import 'da_glass.dart';
import 'da_motion.dart';
import 'da_tokens.dart';

/// Single-row shortcut with a leading icon and disclosure.
class DaSingleRowPanel extends StatefulWidget {
  const DaSingleRowPanel({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.showChevron = true,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final bool showChevron;
  final VoidCallback? onTap;

  @override
  State<DaSingleRowPanel> createState() => _DaSingleRowPanelState();
}

class _DaSingleRowPanelState extends State<DaSingleRowPanel> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final interactive = widget.onTap != null;
    final panel = DaGlassPanel(
      radius: da.radiusTile,
      constraints: const BoxConstraints(minHeight: 72),
      child: DaAnimatedSurface(
        duration: DaMotion.fadeOverlayOf(context),
        curve: DaMotion.snappyCurve,
        decoration: BoxDecoration(
          color: interactive && (_hovered || _pressed)
              ? da.hover
              : Colors.transparent,
          borderRadius: da.borderRadiusTile,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            children: <Widget>[
              if (widget.icon != null) ...<Widget>[
                SizedBox(
                  width: 30,
                  child: Center(
                    child: Icon(widget.icon, size: 22, color: da.accentFg),
                  ),
                ),
                const SizedBox(width: 14),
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
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                        color: da.ink,
                      ),
                    ),
                    if (widget.subtitle != null &&
                        widget.subtitle!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: da.uiTextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w400,
                          height: 1.3,
                          color: da.ink2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.trailing != null) ...<Widget>[
                const SizedBox(width: 8),
                widget.trailing!,
              ],
              if (widget.showChevron) ...<Widget>[
                const SizedBox(width: 8),
                Icon(LucideIcons.chevronRight, size: 15, color: da.ink3),
              ],
            ],
          ),
        ),
      ),
    );

    if (!interactive) return panel;

    return Semantics(
      button: true,
      child: DaPressFeedback(
        focusRadius: da.borderRadiusTile,

        variant: DaPressVariant.row,
        onTap: widget.onTap,
        onHoverChanged: (hovered) => setState(() => _hovered = hovered),
        onPressedChanged: (pressed) => setState(() => _pressed = pressed),
        child: panel,
      ),
    );
  }
}

/// Summary tile with a label, a [DaFigure] and an optional note.
class DaStatTile extends StatelessWidget {
  const DaStatTile({
    super.key,
    required this.label,
    this.value,
    this.unit,
    this.unitPrefix = false,
    this.parts,
    this.note,
    this.material = DaGlassMaterial.glass,
  });

  final String label;
  final String? value;
  final String? unit;
  final bool unitPrefix;
  final List<DaFigurePart>? parts;
  final String? note;
  final DaGlassMaterial material;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return DaGlassPanel(
      material: material,
      radius: da.radiusTile,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: da.uiTextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              height: 1.3,
              color: da.ink2,
            ),
          ),
          const SizedBox(height: 6),
          DaFigure(
            size: DaFigureSize.tile,
            value: value,
            unit: unit,
            unitPrefix: unitPrefix,
            parts: parts,
          ),
          if (note != null && note!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              note!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: da.uiTextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w400,
                height: 1.3,
                color: da.ink2,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Label/value column item for [DaStamps].
@immutable
class DaStampItem {
  const DaStampItem({required this.label, required this.value});

  final String label;
  final String value;
}

/// Native 3-column summary stamps at the foot of a chart/summary panel:
/// left-aligned first, centered middle, right-aligned last (`13pt ink2` label +
/// `17pt/w600 ink` tabular value).
class DaStamps extends StatelessWidget {
  const DaStamps({super.key, required this.items});

  final List<DaStampItem> items;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Row(
      children: <Widget>[
        for (var i = 0; i < items.length; i++)
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: items.length >= 3 && i == items.length - 1
                  ? CrossAxisAlignment.end
                  : items.length >= 3 && i > 0
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  items[i].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: da.uiTextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    height: 1.25,
                    color: da.ink2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  items[i].value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: da.tabularTextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                    color: da.ink,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

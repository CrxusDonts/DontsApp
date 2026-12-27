// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'document_ui_helpers.dart';

class AllDocumentsSkeletonList extends StatelessWidget {
  const AllDocumentsSkeletonList({super.key});

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return DaSkeleton(
      enabled: true,
      child: DaGlassPanel(
        radius: da.radiusPanel,
        child: Column(
          children: [
            for (var i = 0; i < 5; i++)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: i < 4
                    ? BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: da.hairline, width: 0.5),
                        ),
                      )
                    : null,
                child: Row(
                  children: [
                    Icon(LucideIcons.fileText, size: 17, color: da.ink2),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('文档标题占位文本', style: da.uiTextStyle(fontSize: 14)),
                          const SizedBox(height: 4),
                          Text(
                            '个人空间 / 路径占位',
                            style: da.uiTextStyle(
                              fontSize: 12.5,
                              color: da.ink2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '2026-01-01',
                      style: da.tabularTextStyle(
                        fontSize: 12,
                        color: da.fgMuted,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class AllDocumentsListRow extends StatefulWidget {
  const AllDocumentsListRow({
    super.key,
    required this.item,
    required this.docPath,
    required this.compact,
    required this.isSelected,
    required this.showBottomBorder,
    required this.onToggleSelected,
    required this.onOpen,
    this.onPeek,
  });

  final Map<String, dynamic> item;
  final String docPath;
  final bool compact;
  final bool isSelected;
  final bool showBottomBorder;
  final ValueChanged<bool> onToggleSelected;
  final VoidCallback onOpen;
  final VoidCallback? onPeek;

  @override
  State<AllDocumentsListRow> createState() => _AllDocumentsListRowState();
}

class _AllDocumentsListRowState extends State<AllDocumentsListRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final id = widget.item['id'] as String;
    final title = widget.item['title'] as String? ?? '';
    final displayTitle = title.isEmpty ? '无标题' : title;
    final date = DateTime.tryParse(widget.item['updatedAt'] as String? ?? '')
        ?.toLocal();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DaPressFeedback(
          focusRadius: context.da.borderRadiusRibbon,
          variant: DaPressVariant.row,
          onTap: widget.onOpen,
          onHoverChanged: (hovered) => setState(() => _hovered = hovered),
          child: DaAnimatedSurface(
            duration: DaMotion.fadeFastOf(context),
            curve: DaMotion.snappyCurve,
            color: widget.isSelected
                ? da.well
                : (_hovered ? da.hover : Colors.transparent),
            padding: EdgeInsets.symmetric(
              horizontal: widget.compact ? 16 : 14,
              vertical: widget.compact ? 13 : 11,
            ),
            child: Row(
              children: [
                if (!widget.compact) ...[
                  Semantics(
                    label: '选择$displayTitle',
                    checked: widget.isSelected,
                    child: ShadCheckbox(
                      key: ValueKey('all-docs-check-$id'),
                      value: widget.isSelected,
                      onChanged: widget.onToggleSelected,
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                SizedBox(
                  width: 28,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Icon(
                      LucideIcons.fileText,
                      size: 17,
                      color: widget.isSelected ? da.accentFg : da.ink2,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: da.uiTextStyle(
                          fontWeight: FontWeight.w500,
                          fontSize: widget.compact ? 15 : 14,
                          color: da.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.docPath,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: da.uiTextStyle(fontSize: 12.5, color: da.ink2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (date != null) ...[
                  Text(
                    daFormatIsoDate(date),
                    style: da.tabularTextStyle(fontSize: 12, color: da.fgMuted),
                  ),
                  if (!widget.compact && widget.onPeek != null)
                    const SizedBox(width: 6),
                ],
                if (!widget.compact && widget.onPeek != null)
                  DocumentIconButton(
                    tooltip: '预览 $displayTitle',
                    icon: LucideIcons.eye,
                    size: 28,
                    iconSize: 15,
                    onPressed: widget.onPeek,
                  ),
              ],
            ),
          ),
        ),
        if (widget.showBottomBorder)
          Padding(
            padding: EdgeInsets.only(left: widget.compact ? 60 : 14),
            child: Divider(height: 0.5, thickness: 0.5, color: da.hairline),
          ),
      ],
    );
  }
}

class AllDocumentsGridCard extends StatefulWidget {
  const AllDocumentsGridCard({
    super.key,
    required this.doc,
    required this.docPath,
    required this.compact,
    required this.isSelected,
    required this.onToggleSelected,
    required this.onOpen,
    this.onPeek,
  });

  final Map<String, dynamic> doc;
  final String docPath;
  final bool compact;
  final bool isSelected;
  final ValueChanged<bool> onToggleSelected;
  final VoidCallback onOpen;
  final VoidCallback? onPeek;

  @override
  State<AllDocumentsGridCard> createState() => _AllDocumentsGridCardState();
}

class _AllDocumentsGridCardState extends State<AllDocumentsGridCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final id = '${widget.doc['id']}';
    final title = '${widget.doc['title'] ?? ''}';
    final displayTitle = title.isEmpty ? '无标题页面' : title;
    final updatedAt = widget.doc['updatedAt'] as String?;
    final date = updatedAt == null ? null : DateTime.tryParse(updatedAt);

    return DaPressFeedback(
      focusRadius: context.da.borderRadiusRibbon,
      variant: DaPressVariant.capsule,
      onTap: widget.onOpen,
      onHoverChanged: (hovered) => setState(() => _hovered = hovered),
      child: DaAnimatedSurface(
        duration: DaMotion.fadeFastOf(context),
        curve: DaMotion.snappyCurve,
        color: widget.isSelected
            ? da.well
            : (_hovered ? da.hover : Colors.transparent),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (!widget.compact) ...[
                  Semantics(
                    label: '选择$displayTitle',
                    checked: widget.isSelected,
                    child: ShadCheckbox(
                      key: ValueKey('all-docs-check-$id'),
                      value: widget.isSelected,
                      onChanged: widget.onToggleSelected,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Icon(
                  LucideIcons.fileText,
                  size: 16,
                  color: widget.isSelected ? da.accentFg : da.ink2,
                ),
                const Spacer(),
                if (!widget.compact && widget.onPeek != null)
                  DocumentIconButton(
                    tooltip: '预览 $displayTitle',
                    icon: LucideIcons.eye,
                    size: 26,
                    iconSize: 14,
                    onPressed: widget.onPeek,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: da.uiTextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 15,
                height: 1.35,
                color: da.ink,
              ),
            ),
            if (widget.docPath.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                widget.docPath,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: da.uiTextStyle(fontSize: 12.5, color: da.ink2),
              ),
            ],
            if (date != null) ...[
              const SizedBox(height: 10),
              Text(
                daFormatIsoDate(date),
                style: da.tabularTextStyle(fontSize: 11.5, color: da.fgMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

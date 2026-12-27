// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'document_ui_helpers.dart';

class AllDocumentsToolbar extends StatelessWidget {
  const AllDocumentsToolbar({
    super.key,
    required this.compact,
    required this.filter,
    required this.byTitle,
    required this.grid,
    required this.tags,
    required this.tagId,
    required this.tagsUnavailable,
    required this.onFilterChanged,
    required this.onByTitleChanged,
    required this.onGridChanged,
    required this.onSelectTag,
    required this.onRetryTags,
  });

  final bool compact;
  final TextEditingController filter;
  final bool byTitle;
  final bool grid;
  final List<dynamic> tags;
  final String? tagId;
  final bool tagsUnavailable;
  final VoidCallback onFilterChanged;
  final ValueChanged<bool> onByTitleChanged;
  final ValueChanged<bool> onGridChanged;
  final ValueChanged<String?> onSelectTag;
  final VoidCallback onRetryTags;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    Widget filterInput() => ShadInput(
      key: const ValueKey('all-docs-filter'),
      controller: filter,
      onChanged: (_) => onFilterChanged(),
      placeholder: const Text('按标题或路径筛选…'),
      decoration: ShadDecoration(
        color: da.glass,
        shadows: da.shadowGlass,
        border: ShadBorder.all(
          radius: da.borderRadiusControl,
          color: da.rimFlat,
          width: 0.5,
        ),
        focusedBorder: ShadBorder.all(
          radius: da.borderRadiusControl,
          color: da.accentFg,
          width: 1,
        ),
      ),
      leading: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Icon(LucideIcons.search, size: 14, color: da.ink3),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (compact) ...[filterInput(), const SizedBox(height: 10)],
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (!compact) SizedBox(width: 260, child: filterInput()),
            DocumentSegmentedToggle<bool>(
              value: byTitle,
              options: const [
                (value: false, label: '最近更新', enabled: true),
                (value: true, label: '按标题', enabled: true),
              ],
              onChanged: onByTitleChanged,
            ),
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: da.well,
                borderRadius: da.borderRadiusTile,
              ),
              child: DaSlidingTrack(
                key: const ValueKey('all-docs-view-mode-track'),
                selectedIndex: grid ? 1 : 0,
                spacing: 2,
                thumb: DecoratedBox(
                  key: const ValueKey('all-docs-view-mode-pill'),
                  decoration: BoxDecoration(
                    color: da.segmentThumb,
                    borderRadius: da.borderRadiusSegment,
                    boxShadow: da.shadowSegment,
                  ),
                ),
                children: [
                  _ViewModeSegmentButton(
                    icon: LucideIcons.list,
                    active: !grid,
                    tooltip: '列表视图',
                    onPressed: () => onGridChanged(false),
                  ),
                  _ViewModeSegmentButton(
                    icon: LucideIcons.layoutGrid,
                    active: grid,
                    tooltip: '卡片视图',
                    onPressed: () => onGridChanged(true),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _TagPill(
                  label: '全部',
                  active: tagId == null,
                  onTap: () => onSelectTag(null),
                ),
                for (final tag in tags)
                  _TagPill(
                    label: '#${tag['name']}',
                    active: tagId == tag['id'],
                    onTap: () => onSelectTag(tag['id'] as String),
                  ),
              ],
            ),
          ),
        if (tagsUnavailable)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ShadButton.ghost(
              size: ShadButtonSize.sm,
              onPressed: onRetryTags,
              child: const Text('标签暂时无法加载，点击重试'),
            ),
          ),
      ],
    );
  }
}

class AllDocumentsSelectionBar extends StatelessWidget {
  const AllDocumentsSelectionBar({
    super.key,
    required this.selectedCount,
    required this.onClear,
    this.onOpenSelected,
  });

  final int selectedCount;
  final VoidCallback onClear;
  final VoidCallback? onOpenSelected;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: DaGlassCapsule(
        material: DaGlassMaterial.chrome,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '已选择 $selectedCount 篇',
              style: da.tabularTextStyle(
                color: da.ink2,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 8),
            ShadButton.ghost(
              size: ShadButtonSize.sm,
              onPressed: onClear,
              child: const Text('清除'),
            ),
            if (onOpenSelected != null)
              daButton(
                variant: ShadButtonVariant.outline,
                size: ShadButtonSize.sm,
                onPressed: onOpenSelected,
                child: const Text('打开所选'),
              ),
          ],
        ),
      ),
    );
  }
}

class _ViewModeSegmentButton extends StatefulWidget {
  const _ViewModeSegmentButton({
    required this.icon,
    required this.active,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final bool active;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  State<_ViewModeSegmentButton> createState() => _ViewModeSegmentButtonState();
}

class _ViewModeSegmentButtonState extends State<_ViewModeSegmentButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final fg = widget.active ? da.accentFg : (_hovered ? da.ink : da.ink2);
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        selected: widget.active,
        label: widget.tooltip,
        child: DaPressFeedback(
          focusRadius: context.da.borderRadiusRibbon,
          variant: DaPressVariant.capsule,
          onTap: widget.onPressed,
          onHoverChanged: (v) => setState(() => _hovered = v),
          child: SizedBox(
            width: 30,
            height: 28,
            child: Center(
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: fg),
                duration: DaMotion.fadeOverlayOf(context),
                curve: DaMotion.snappyCurve,
                builder: (context, color, _) =>
                    Icon(widget.icon, size: 15, color: color ?? fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TagPill extends StatefulWidget {
  const _TagPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_TagPill> createState() => _TagPillState();
}

class _TagPillState extends State<_TagPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final bg = widget.active
        ? da.segmentThumb
        : (_hovered ? Color.alphaBlend(da.hover, da.well) : da.well);
    return DaPressFeedback(
      focusRadius: context.da.borderRadiusRibbon,
      variant: DaPressVariant.capsule,
      onTap: widget.onTap,
      onHoverChanged: (hovered) => setState(() => _hovered = hovered),
      child: DaAnimatedSurface(
        duration: DaMotion.fadeFastOf(context),
        curve: DaMotion.snappyCurve,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: da.borderRadiusRibbon,
          border: widget.active ? Border.all(color: da.lineStrong) : null,
          boxShadow: widget.active ? da.shadowSegment : const <BoxShadow>[],
        ),
        child: Text(
          widget.label,
          style: da.uiTextStyle(
            fontSize: 12.5,
            fontWeight: widget.active ? FontWeight.w600 : FontWeight.w500,
            color: widget.active ? da.ink : da.ink2,
          ),
        ),
      ),
    );
  }
}

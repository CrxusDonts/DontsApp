// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:dontsapp_client/ui/core/ui_core.dart';

import 'capture_repository.dart';

class CaptureSidebar extends StatelessWidget {
  const CaptureSidebar({
    super.key,
    required this.view,
    required this.kind,
    required this.tag,
    required this.counts,
    required this.tags,
    required this.onView,
    required this.onKind,
    required this.onTag,
  });

  static const _views = [
    ('all', '全部收集', LucideIcons.inbox, 'total'),
    ('pinned', '星标置顶', LucideIcons.star, 'pinned'),
    ('random', '随便看看', LucideIcons.shuffle, null),
    ('archived', '已归档', LucideIcons.archive, 'archived'),
    ('trashed', '收集回收站', LucideIcons.trash2, 'trashed'),
  ];

  static const _kinds = [
    ('note', '想法', LucideIcons.stickyNote),
    ('link', '链接', LucideIcons.link2),
    ('quote', '摘录', LucideIcons.quote),
    ('image', '图片', LucideIcons.image),
  ];

  final String view, kind, tag;
  final Map<String, int> counts;
  final List<CaptureTagSummary> tags;
  final ValueChanged<String>? onView, onKind, onTag;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final selectedViewIndex = _views.indexWhere((entry) => entry.$1 == view);
    return Material(
      color: Colors.transparent,
      child: DaScrollFade(
        child: CustomScrollView(
          key: const PageStorageKey('capture-sidebar-scroll'),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionLabel(context, '视图筛选'),
                    DaSlidingTrack(
                      key: const ValueKey('capture-sidebar-views-track'),
                      axis: Axis.vertical,
                      spacing: 2,
                      selectedIndex: selectedViewIndex,
                      thumb: DecoratedBox(
                        key: const ValueKey('capture-sidebar-views-pill'),
                        decoration: BoxDecoration(
                          color: da.accentSoft,
                          borderRadius: da.borderRadiusRibbon,
                        ),
                      ),
                      children: [
                        for (final (id, label, icon, countKey) in _views)
                          _SidebarRow(
                            key: ValueKey('capture-filter-view-$id'),
                            icon: icon,
                            label: label,
                            selected: view == id,
                            managedSelectionBackground: true,
                            count: counts[countKey],
                            onTap: onView == null ? null : () => onView!(id),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _sectionLabel(context, '类型'),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: LayoutBuilder(
                        builder: (context, bounds) {
                          const gap = 4.0;
                          final minCell =
                              27 +
                              2 * MediaQuery.textScalerOf(context).scale(12);
                          final columns =
                              ((bounds.maxWidth + gap) / (minCell + gap))
                                  .floor();
                          return DaReflowGrid(
                            crossAxisCount: columns >= 4
                                ? 4
                                : columns >= 2
                                ? 2
                                : 1,
                            crossAxisSpacing: gap,
                            mainAxisSpacing: gap,
                            children: [
                              for (final (id, label, icon) in _kinds)
                                _KindPill(
                                  key: ValueKey('capture-filter-kind-$id'),
                                  icon: icon,
                                  label: label,
                                  selected: kind == id,
                                  onTap: onKind == null
                                      ? null
                                      : () => onKind!(kind == id ? '' : id),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: _sectionLabel(context, '标签')),
                        if (tag.isNotEmpty)
                          DaIconButton(
                            tooltip: '清除标签筛选',
                            icon: LucideIcons.x,
                            size: 26,
                            iconSize: 14,
                            onPressed: onTag == null ? null : () => onTag!(''),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (tags.isEmpty && tag.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
                  child: Text(
                    '卡片的 #标签 会显示在这里',
                    style: da.uiTextStyle(
                      fontSize: 12,
                      color: da.ink2,
                      height: 1.5,
                    ),
                  ),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
              sliver: SliverList.builder(
                itemCount: tags.length,
                itemBuilder: (context, index) {
                  final item = tags[index];
                  final selected = item.name.toLowerCase() == tag.toLowerCase();
                  return _SidebarRow(
                    key: ValueKey('capture-filter-tag-${item.name}'),
                    icon: LucideIcons.hash,
                    label: item.name,
                    selected: selected,
                    count: item.count,
                    onTap: onTag == null
                        ? null
                        : () => onTag!(selected ? '' : item.name),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String value) {
    final da = context.da;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
      child: Text(
        value,
        style: da.uiTextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
          color: da.ink3,
        ),
      ),
    );
  }
}

class _SidebarRow extends StatefulWidget {
  const _SidebarRow({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.count,
    required this.onTap,
    this.managedSelectionBackground = false,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final int? count;
  final VoidCallback? onTap;
  final bool managedSelectionBackground;

  @override
  State<_SidebarRow> createState() => _SidebarRowState();
}

class _SidebarRowState extends State<_SidebarRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final enabled = widget.onTap != null;
    final bg = widget.selected
        ? (widget.managedSelectionBackground
              ? Colors.transparent
              : da.accentSoft)
        : _hovered && enabled
        ? da.hover
        : Colors.transparent;
    final fg = widget.selected
        ? da.ink
        : enabled
        ? da.ink
        : da.ink3;
    final iconColor = widget.selected
        ? da.accentFg
        : enabled
        ? da.ink2
        : da.ink3;

    final row = Semantics(
      button: true,
      selected: widget.selected,
      enabled: enabled,
      child: DaPressFeedback(
        focusRadius: context.da.borderRadiusRibbon,
        variant: DaPressVariant.row,
        enabled: enabled,
        onHoverChanged: (v) => setState(() => _hovered = v),
        onTap: widget.onTap,
        child: DaAnimatedSurface(
          duration: DaMotion.fadeFastOf(context),
          curve: DaMotion.snappyCurve,
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: da.borderRadiusRibbon,
          ),
          child: Row(
            children: [
              TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: iconColor),
                duration: DaMotion.fadeOverlayOf(context),
                curve: DaMotion.snappyCurve,
                builder: (context, color, _) =>
                    Icon(widget.icon, size: 15, color: color ?? iconColor),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: da.uiTextStyle(
                    fontSize: 13.5,
                    fontWeight: widget.selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                    height: 1.25,
                    color: fg,
                  ),
                ),
              ),
              if (widget.count case final value? when value > 0) ...[
                const SizedBox(width: 6),
                Text(
                  value > 999 ? '999+' : '$value',
                  style: da.tabularTextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: widget.selected ? da.ink : da.ink3,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (widget.managedSelectionBackground) return row;
    return Padding(padding: const EdgeInsets.only(bottom: 2), child: row);
  }
}

class _KindPill extends StatefulWidget {
  const _KindPill({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<_KindPill> createState() => _KindPillState();
}

class _KindPillState extends State<_KindPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final enabled = widget.onTap != null;
    final bg = widget.selected
        ? da.segmentThumb
        : _hovered && enabled
        ? Color.alphaBlend(da.hover, da.well)
        : da.well;
    final fg = widget.selected ? da.ink : da.ink2;

    return Semantics(
      button: true,
      selected: widget.selected,
      enabled: enabled,
      child: DaPressFeedback(
        focusRadius: context.da.borderRadiusRibbon,
        enabled: enabled,
        onHoverChanged: (v) => setState(() => _hovered = v),
        onTap: widget.onTap,
        child: DaAnimatedSurface(
          duration: DaMotion.fadeFastOf(context),
          curve: DaMotion.snappyCurve,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: da.borderRadiusRibbon,
            border: widget.selected
                ? Border.all(color: da.rimFlat, width: 0.5)
                : null,
            boxShadow: widget.selected ? da.shadowSegment : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                widget.icon,
                size: 13,
                color: widget.selected ? da.accentFg : da.ink2,
              ),
              const SizedBox(width: 4),
              Text(
                widget.label,
                style: da.uiTextStyle(
                  fontSize: 12,
                  fontWeight: widget.selected
                      ? FontWeight.w600
                      : FontWeight.w500,
                  height: 1.2,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:dontsapp_client/ui/core/ui_core.dart';

import 'capture_inbox_controller.dart';
import 'capture_inbox_views.dart';
import 'capture_models.dart';
import 'capture_widgets.dart';

/// Shared single-choice view switcher and filter trigger on mobile, or desktop
/// view/kind/tag controls.
class CaptureFilterToolbar extends StatelessWidget {
  const CaptureFilterToolbar({
    super.key,
    required this.inbox,
    required this.viewportMode,
    required this.sidebarVisible,
    required this.masonry,
    required this.onChangeLayout,
    this.onCreate,
    this.onOpenMobileFilterSheet,
  });

  final CaptureInboxController inbox;
  final CaptureViewportMode viewportMode;
  final bool sidebarVisible;
  final bool masonry;
  final ValueChanged<bool> onChangeLayout;
  final VoidCallback? onCreate;
  final VoidCallback? onOpenMobileFilterSheet;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    if (viewportMode.isTouchLayout) {
      const mobileViews = <(String, String)>[
        ('all', '全部'),
        ('pinned', '星标'),
        ('random', '随便看看'),
        ('archived', '归档'),
      ];
      final activeQuery = inbox.appliedSearch;
      final activeTag = inbox.tagFilter.text.trim();
      final activeKind = inbox.kind;
      final count = [
        activeQuery,
        activeKind,
        activeTag,
      ].where((v) => v.isNotEmpty).length;
      final horizontalPad = viewportMode == CaptureViewportMode.foldableWide
          ? const EdgeInsets.fromLTRB(12, 2, 10, 2)
          : const EdgeInsets.fromLTRB(16, 2, 12, 2);

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            key: const ValueKey('capture-mobile-filter-row'),
            constraints: const BoxConstraints(minHeight: 54),
            child: Padding(
              padding: horizontalPad,
              child: Row(
                children: [
                  Expanded(
                    child: DaHorizontalStrip(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            DaSegmentedControl<String>(
                              semanticLabel: '收集箱视图筛选',
                              value: inbox.view,
                              compact: true,
                              itemPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                              options: [
                                for (final (value, label) in mobileViews)
                                  DaSegmentedOption(
                                    key: ValueKey('capture-mobile-view-$value'),
                                    value: value,
                                    label: label,
                                  ),
                              ],
                              onChanged: (view) => inbox.setFilters(
                                view: view,
                                clearSelection: true,
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (inbox.view == 'trashed') ...[
                              CaptureTagChip(
                                label: '回收站',
                                prefix: '',
                                active: true,
                                deleteTooltip: '退出回收站视图',
                                onDelete: () => inbox.setFilters(
                                  view: 'all',
                                  clearSelection: true,
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (inbox.view == 'random') ...[
                    _MobileRandomRefreshPill(
                      loading: inbox.loading,
                      onTap: () => inbox.applySearch(refresh: true),
                    ),
                    const SizedBox(width: 6),
                  ],
                  _MobileFilterTriggerButton(
                    count: count,
                    onPressed: onOpenMobileFilterSheet,
                  ),
                  if (onCreate != null) ...[
                    const SizedBox(width: 6),
                    DaGlassCircleButton(
                      key: const ValueKey('mobile-quick-capture-fab'),
                      icon: LucideIcons.plus,
                      tooltip: '随手记',
                      glow: true,
                      size: 44,
                      iconSize: 18,
                      onPressed: onCreate,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (count > 0)
            Padding(
              padding: horizontalPad,
              child: Wrap(
                runSpacing: 4,
                children: [
                  if (activeQuery.isNotEmpty) ...[
                    CaptureTagChip(
                      key: const ValueKey('capture-mobile-active-query-chip'),
                      label: _truncateQuery(activeQuery),
                      prefix: '',
                      active: true,
                      deleteTooltip: '清除关键词筛选',
                      onDelete: () => inbox.clearSearch(requestFocus: false),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (activeKind.isNotEmpty) ...[
                    CaptureTagChip(
                      key: const ValueKey('capture-mobile-active-kind-chip'),
                      label: captureFilterKindLabel(activeKind),
                      prefix: '',
                      active: true,
                      deleteTooltip: '清除类型筛选',
                      onDelete: () => inbox.setFilters(kind: ''),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (activeTag.isNotEmpty)
                    CaptureTagChip(
                      key: const ValueKey('capture-mobile-active-tag-chip'),
                      label: activeTag,
                      active: true,
                      deleteTooltip: '清除标签筛选',
                      onDelete: () => inbox.setFilters(tag: ''),
                    ),
                ],
              ),
            ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: CaptureInboxList.contentWidth(masonry),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 500;
              final layout = SizedBox(
                height: 32,
                child: DaSegmentedControl<bool>(
                  compact: true,
                  value: masonry,
                  semanticLabel: '布局视图',
                  options: [
                    DaSegmentedOption(
                      value: true,
                      label: '瀑布流',
                      icon: compact ? null : LucideIcons.layoutGrid,
                    ),
                    DaSegmentedOption(
                      value: false,
                      label: '时间流',
                      icon: compact ? null : LucideIcons.list,
                    ),
                  ],
                  onChanged: onChangeLayout,
                ),
              );
              final search = CaptureInboxSearchField(controller: inbox);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (constraints.maxWidth < 320) ...[
                    search,
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerRight, child: layout),
                  ] else
                    Row(
                      spacing: 12,
                      children: [
                        Expanded(child: search),
                        layout,
                      ],
                    ),
                  if (!sidebarVisible) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        DaSelect<String>(
                          key: const ValueKey('capture-view-select'),
                          variant: DaSelectVariant.glass,
                          expanded: false,
                          minWidth: 96,
                          value: inbox.view,
                          semanticLabel: '收集视图筛选',
                          options: const <DaSelectOption<String>>[
                            DaSelectOption<String>(value: 'all', label: '全部'),
                            DaSelectOption<String>(
                              value: 'pinned',
                              label: '置顶',
                            ),
                            DaSelectOption<String>(
                              value: 'random',
                              label: '随便看看',
                            ),
                            DaSelectOption<String>(
                              value: 'archived',
                              label: '归档',
                            ),
                            DaSelectOption<String>(
                              value: 'trashed',
                              label: '回收站',
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              inbox.setFilters(view: v, clearSelection: true);
                            }
                          },
                        ),
                        DaSelect<String>(
                          key: const ValueKey('capture-kind-select'),
                          variant: DaSelectVariant.glass,
                          expanded: false,
                          minWidth: 104,
                          value: inbox.kind,
                          semanticLabel: '收集类型筛选',
                          options: const <DaSelectOption<String>>[
                            DaSelectOption<String>(value: '', label: '所有类型'),
                            DaSelectOption<String>(value: 'note', label: '文字'),
                            DaSelectOption<String>(value: 'link', label: '链接'),
                            DaSelectOption<String>(value: 'quote', label: '引用'),
                            DaSelectOption<String>(value: 'image', label: '图片'),
                          ],
                          onChanged: (v) => inbox.setFilters(kind: v ?? ''),
                        ),
                        SizedBox(
                          width: 136,
                          child: TextField(
                            controller: inbox.tagFilter,
                            onSubmitted: (_) =>
                                inbox.applySearch(refresh: true),
                            style: da.uiTextStyle(
                              fontSize: 12.5,
                              color: da.ink,
                            ),
                            decoration: InputDecoration(
                              hintText: '标签',
                              isDense: true,
                              filled: true,
                              fillColor: da.glass,
                              border: OutlineInputBorder(
                                borderRadius: da.borderRadiusControl,
                                borderSide: BorderSide(
                                  color: da.rimFlat,
                                  width: 0.5,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: da.borderRadiusControl,
                                borderSide: BorderSide(
                                  color: da.rimFlat,
                                  width: 0.5,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: da.borderRadiusControl,
                                borderSide: BorderSide(
                                  color: da.accentFg,
                                  width: 1,
                                ),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  static String _truncateQuery(String query) {
    final runes = query.runes;
    if (runes.length <= 12) return '“$query”';
    return '“${String.fromCharCodes(runes.take(12))}…”';
  }
}

class _MobileRandomRefreshPill extends StatelessWidget {
  const _MobileRandomRefreshPill({required this.loading, required this.onTap});

  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Semantics(
      button: true,
      enabled: !loading,
      label: '换一批',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: loading ? null : onTap,
        child: Container(
          key: const ValueKey('capture-mobile-random-refresh'),
          height: 44,
          padding: EdgeInsets.symmetric(
            horizontal: MediaQuery.sizeOf(context).width < 360 ? 5 : 10,
          ),
          decoration: BoxDecoration(
            color: da.well,
            borderRadius: da.borderRadiusControl,
            border: Border.all(color: da.rimFlat, width: 0.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.shuffle,
                size: 13,
                color: loading ? da.ink3 : da.ink2,
              ),
              const SizedBox(width: 4),
              Text(
                '换一批',
                style: da.uiTextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  height: 1.2,
                  color: loading ? da.ink3 : da.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MobileFilterTriggerButton extends StatelessWidget {
  const _MobileFilterTriggerButton({
    required this.count,
    required this.onPressed,
  });

  final int count;
  bool get hasActiveFilter => count > 0;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Tooltip(
      message: '筛选',
      child: Semantics(
        button: true,
        label: hasActiveFilter ? '筛选（已启用 $count 项）' : '筛选',
        child: GestureDetector(
          key: const ValueKey('capture-mobile-filter-button'),
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Center(
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: hasActiveFilter ? da.accentSoft : da.glassChrome,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: hasActiveFilter
                            ? da.accentFg.withValues(alpha: 0.4)
                            : da.rimFlat,
                        width: 0.5,
                      ),
                    ),
                    child: Icon(
                      LucideIcons.slidersHorizontal,
                      size: 16,
                      color: hasActiveFilter ? da.accentFg : da.ink2,
                    ),
                  ),
                ),
                if (hasActiveFilter)
                  Positioned(
                    top: -2,
                    right: -2,
                    child: Container(
                      key: const ValueKey('capture-mobile-filter-active-dot'),
                      width: 16,
                      height: 16,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: da.accentFg,
                        shape: BoxShape.circle,
                        border: Border.all(color: da.canvas, width: 1),
                      ),
                      child: ExcludeSemantics(
                        child: Text(
                          '$count',
                          style: da.uiTextStyle(
                            fontSize: 10,
                            height: 1,
                            color: da.onAction,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

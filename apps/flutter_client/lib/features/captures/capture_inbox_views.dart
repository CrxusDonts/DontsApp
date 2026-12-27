// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:dontsapp_client/ui/core/ui_core.dart';

import 'capture_inbox_controller.dart';
import 'capture_repository.dart';
import 'capture_widgets.dart';

class CaptureInboxSearchField extends StatelessWidget {
  const CaptureInboxSearchField({super.key, required this.controller});

  final CaptureInboxController controller;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      onKeyEvent: controller.searchKeys,
      child: DaSearchField(
        controller: controller.search,
        hint: '搜索标题、正文或标签…',
        focusNode: controller.searchFocus,
        onClear: controller.clearSearch,
        onSubmitted: (_) => controller.applySearch(),
        leadingAction: (
          label: '应用筛选',
          onPressed: () => controller.applySearch(refresh: true),
        ),
        errorText: (text) =>
            text.trim().runes.length >
                CaptureInboxController.maxSearchCodePoints
            ? '搜索最多 ${CaptureInboxController.maxSearchCodePoints} 字。'
            : null,
      ),
    );
  }
}

class CaptureInboxList extends StatelessWidget {
  const CaptureInboxList({
    super.key,
    required this.controller,
    required this.masonry,
    required this.reserveBottomSpace,
    required this.buildCard,
    this.compactGrouped = false,
    this.masonryColumns,
    this.horizontalPadding = 16.0,
    this.onRefresh,
  });

  final CaptureInboxController controller;
  final bool masonry;
  final bool reserveBottomSpace;
  final Widget Function(Map<String, dynamic>) buildCard;
  final bool compactGrouped;
  final int? masonryColumns;
  final double horizontalPadding;

  static double contentWidth(bool masonry) => masonry ? 1080 : 760;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    return LayoutBuilder(
      key: const ValueKey('capture-list'),
      builder: (context, constraints) {
        final width = (constraints.maxWidth - horizontalPadding * 2)
            .clamp(0.0, contentWidth(masonry))
            .toDouble();
        final inset = (constraints.maxWidth - width) / 2;
        final bottomPadding = (reserveBottomSpace ? 76.0 : 20.0) + safeBottom;
        final scrollView = CustomScrollView(
          key: const PageStorageKey('capture-card-scroll'),
          physics: onRefresh != null
              ? const AlwaysScrollableScrollPhysics()
              : null,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(inset, 8, inset, bottomPadding),
              sliver: _captureCards(context, width),
            ),
            if (controller.hasNextPage)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(bottom: 24 + safeBottom),
                  child: Center(
                    child: CaptureActionButton(
                      label: '加载更多',
                      busyLabel: '正在加载更多卡片',
                      busy: controller.loading,
                      onPressed: controller.loading
                          ? null
                          : () => controller.load(more: true),
                    ),
                  ),
                ),
              ),
          ],
        );
        if (onRefresh == null) return scrollView;
        return RefreshIndicator(onRefresh: onRefresh!, child: scrollView);
      },
    );
  }

  Widget _captureCards(BuildContext context, double width) {
    final items = controller.items;
    final da = context.da;
    if (items.isEmpty) {
      if (controller.loading) {
        return SliverToBoxAdapter(
          child: Semantics(
            label: '正在加载收集卡片',
            liveRegion: true,
            excludeSemantics: true,
            child: CaptureLoadingSkeleton(
              masonry: compactGrouped ? false : masonry,
              width: width,
            ),
          ),
        );
      }
      if (controller.listError case final error?) {
        return SliverToBoxAdapter(
          child: DaGlassPanel(
            radius: da.radiusPanel,
            child: DaEmptyState(
              title: '加载收集卡片失败',
              description: error,
              action: CaptureActionButton(
                label: '重试',
                onPressed: controller.load,
              ),
            ),
          ),
        );
      }
      final (icon, title, description) = switch (controller.view) {
        _ when controller.hasActiveFilter => (
          LucideIcons.search,
          '没有匹配的收集',
          '试试其他关键词、类型或标签。',
        ),
        'pinned' => (LucideIcons.star, '还没有星标置顶', '在卡片菜单中选择「置顶」即可。'),
        'random' => (LucideIcons.shuffle, '暂无可供回顾的收集', '先收集几条想法或网页，再来随机回顾。'),
        'archived' => (LucideIcons.archive, '归档列表是空的', '在卡片菜单中选择「归档」即可移到这里。'),
        'trashed' => (LucideIcons.trash2, '收集回收站是空的', '可以在这里恢复或永久删除卡片。'),
        _ => (LucideIcons.inbox, '收集箱还是空的', '记录文字、链接或文件，稍后再整理。'),
      };
      return SliverToBoxAdapter(
        child: DaGlassPanel(
          radius: da.radiusPanel,
          child: DaEmptyState(
            icon: icon,
            title: title,
            description: description,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 56),
          ),
        ),
      );
    }

    if (compactGrouped) {
      final now = DateTime.now();
      final groups = <(String, List<Map<String, dynamic>>)>[];
      for (final item in items) {
        final card = Map<String, dynamic>.from(item as Map);
        final label = captureTimeGroup('${card['createdAt'] ?? ''}', now);
        if (groups.isEmpty || groups.last.$1 != label) {
          groups.add((label, <Map<String, dynamic>>[card]));
        } else {
          groups.last.$2.add(card);
        }
      }
      return SliverList.builder(
        itemCount: groups.length,
        itemBuilder: (context, index) {
          final (label, cards) = groups[index];
          return Padding(
            padding: EdgeInsets.only(top: index == 0 ? 4 : 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: Semantics(
                    header: true,
                    child: Text(
                      label,
                      style: da.uiTextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: da.ink2,
                      ),
                    ),
                  ),
                ),
                DaGlassPanel(
                  radius: da.radiusPanel,
                  child: DaReflowColumn(
                    spacing: 0,
                    children: [
                      for (var i = 0; i < cards.length; i++)
                        Column(
                          key: ValueKey('grouped-card-${cards[i]['id']}'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            buildCard(cards[i]),
                            if (i + 1 < cards.length)
                              Padding(
                                padding: const EdgeInsets.only(left: 60),
                                child: Divider(
                                  height: 0.5,
                                  thickness: 0.5,
                                  color: da.hairline,
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
    }

    if (masonry) {
      final cols =
          masonryColumns ?? (width >= 840 ? 3 : (width >= 540 ? 2 : 1));
      if (items.length <= 80) {
        return SliverToBoxAdapter(
          child: DaReflowGrid(
            crossAxisCount: cols,
            crossAxisSpacing: 12,
            mainAxisSpacing: 2,
            masonry: true,
            children: [
              for (final item in items)
                KeyedSubtree(
                  key: ValueKey('capture-masonry-${(item as Map)['id']}'),
                  child: buildCard(Map<String, dynamic>.from(item)),
                ),
            ],
          ),
        );
      }
      return SliverMasonryGrid.count(
        crossAxisCount: cols,
        crossAxisSpacing: 12,
        mainAxisSpacing: 2,
        childCount: items.length,
        itemBuilder: (context, index) =>
            buildCard(Map<String, dynamic>.from(items[index] as Map)),
      );
    }

    final now = DateTime.now();
    final rows = <(String?, Map<String, dynamic>)>[];
    String? previous;
    for (final item in items) {
      final card = Map<String, dynamic>.from(item as Map);
      final label = captureTimeGroup('${card['createdAt'] ?? ''}', now);
      rows.add((label == previous ? null : label, card));
      previous = label;
    }

    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final (label, card) = rows[index];
        final tile = buildCard(card);
        if (label == null) return tile;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
              child: Semantics(
                header: true,
                child: Text(
                  label,
                  style: da.uiTextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: da.ink2,
                  ),
                ),
              ),
            ),
            tile,
          ],
        );
      },
    );
  }
}

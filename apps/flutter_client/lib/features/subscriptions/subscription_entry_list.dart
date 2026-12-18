import 'dart:math' as math;

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'subscription_models.dart';

class SubscriptionEntryList extends StatefulWidget {
  const SubscriptionEntryList({
    super.key,
    required this.range,
    required this.entries,
    required this.selected,
    required this.showMore,
    required this.loadMore,
    required this.onOpen,
    this.onToggleRead,
    this.onToggleStar,
    this.loadingMore = false,
    this.onRefresh,
  });

  final Object range;
  final List<SubscriptionEntry> entries;
  final String? selected;
  final bool showMore;
  final bool loadingMore;
  final AsyncCallback loadMore;
  final ValueChanged<String> onOpen;
  final ValueChanged<SubscriptionEntry>? onToggleRead;
  final ValueChanged<SubscriptionEntry>? onToggleStar;
  final AsyncCallback? onRefresh;

  @override
  State<SubscriptionEntryList> createState() => _SubscriptionEntryListState();
}

class _SubscriptionEntryListState extends State<SubscriptionEntryList> {
  final _scroll = ScrollController();
  final _rows = <String, GlobalKey>{};
  double _tail = 0;
  int _revision = 0;

  @override
  void didUpdateWidget(covariant SubscriptionEntryList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.range != widget.range) {
      _tail = 0;
      final revision = ++_revision;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && revision == _revision && _scroll.hasClients) {
          _scroll.jumpTo(0);
        }
      });
      return;
    }
    final ids = [for (final row in widget.entries) row.id];
    if (listEquals(ids, [for (final row in oldWidget.entries) row.id])) return;
    final anchor = _captureAnchor(oldWidget.entries, ids.toSet());
    if (anchor == null) return;
    _restoreAnchor(anchor, ++_revision);
  }

  ({String id, double top})? _captureAnchor(
    List<SubscriptionEntry> previous,
    Set<String> next,
  ) {
    if (!_scroll.hasClients ||
        !_scroll.position.hasContentDimensions ||
        _scroll.offset < 1) {
      return null;
    }
    double? originalTop;
    for (final entry in previous) {
      final object = _rows[entry.id]?.currentContext?.findRenderObject();
      if (object is! RenderBox || !object.attached || !object.hasSize) continue;
      final viewport = RenderAbstractViewport.maybeOf(object);
      if (viewport == null) continue;
      final top = viewport.getOffsetToReveal(object, 0).offset - _scroll.offset;
      if (top + object.size.height <= 0 ||
          top >= _scroll.position.viewportDimension) {
        continue;
      }
      originalTop ??= top;
      if (next.contains(entry.id)) return (id: entry.id, top: originalTop);
    }
    return null;
  }

  void _restoreAnchor(({String id, double top}) anchor, int revision) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision != _revision || !_scroll.hasClients) return;
      final object = _rows[anchor.id]?.currentContext?.findRenderObject();
      if (object is! RenderBox || !object.attached || !object.hasSize) return;
      final viewport = RenderAbstractViewport.maybeOf(object);
      if (viewport == null) return;
      final target = math.max(
        0.0,
        viewport.getOffsetToReveal(object, 0).offset - anchor.top,
      );
      final max = _scroll.position.maxScrollExtent;
      if (target > max + 1) {
        setState(() => _tail += target - max);
        _restoreAnchor(anchor, revision);
        return;
      }
      if ((_scroll.offset - target).abs() > 0.5) {
        _scroll.jumpTo(target.clamp(0, max));
      }
    });
  }

  bool _onScroll(ScrollNotification event) {
    if (event.depth != 0 || event is! ScrollUpdateNotification) return false;
    if (widget.showMore &&
        !widget.loadingMore &&
        event.metrics.extentAfter < 180) {
      widget.loadMore();
    }
    if (_tail > 0 && event.metrics.extentAfter > _tail + 1 && mounted) {
      setState(() => _tail = 0);
    }
    return false;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final entries = widget.entries;
    final indices = {for (var i = 0; i < entries.length; i++) entries[i].id: i};
    _rows.removeWhere((id, _) => !indices.containsKey(id));
    final list = NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: ListView.builder(
        key: const ValueKey('subscription-entry-list'),
        controller: _scroll,
        scrollCacheExtent: const ScrollCacheExtent.pixels(640),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        itemCount: entries.length + 1,
        findChildIndexCallback: (key) =>
            key is ValueKey<String> ? indices[key.value] : null,
        itemBuilder: (context, index) {
          if (index == entries.length) {
            return Column(
              children: [
                if (widget.loadingMore)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: DaLoadingStatus(
                      '正在加载更多…',
                      style: da.uiTextStyle(fontSize: 12.5, color: da.ink2),
                    ),
                  )
                else if (widget.showMore)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: ShadButton.ghost(
                      size: ShadButtonSize.sm,
                      onPressed: widget.loadMore,
                      child: const Text('加载更多'),
                    ),
                  ),
                SizedBox(height: _tail),
              ],
            );
          }
          final entry = entries[index];
          return KeyedSubtree(
            key: ValueKey(entry.id),
            child: _EntryRow(
              key: _rows.putIfAbsent(entry.id, GlobalKey.new),
              entry: entry,
              selected: widget.selected == entry.id,
              onTap: () => widget.onOpen(entry.id),
              onToggleRead: widget.onToggleRead == null
                  ? null
                  : () => widget.onToggleRead!(entry),
              onToggleStar: widget.onToggleStar == null
                  ? null
                  : () => widget.onToggleStar!(entry),
            ),
          );
        },
      ),
    );
    final refresh = widget.onRefresh;
    return refresh == null
        ? list
        : RefreshIndicator(onRefresh: refresh, child: list);
  }
}

class SubscriptionEntryListSkeleton extends StatelessWidget {
  const SubscriptionEntryListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return DaSkeleton(
      enabled: true,
      child: ListView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        itemCount: 6,
        itemBuilder: (context, index) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '订阅来源名称占位',
                      style: da.uiTextStyle(fontSize: 12, color: da.ink2),
                    ),
                  ),
                  Text(
                    '12:30',
                    style: da.tabularTextStyle(fontSize: 12, color: da.ink2),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '订阅文章标题占位文本内容长度展示',
                maxLines: 2,
                style: da.uiTextStyle(
                  fontSize: 15,
                  height: 1.28,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '文章摘要内容占位一行展示文本。',
                maxLines: 1,
                style: da.uiTextStyle(fontSize: 13, color: da.ink2),
              ),
              const SizedBox(height: 12),
              Container(height: 0.5, color: da.hairline),
            ],
          ),
        ),
      ),
    );
  }
}

class _EntryRow extends StatefulWidget {
  const _EntryRow({
    super.key,
    required this.entry,
    required this.selected,
    required this.onTap,
    this.onToggleRead,
    this.onToggleStar,
  });
  final SubscriptionEntry entry;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onToggleRead;
  final VoidCallback? onToggleStar;

  @override
  State<_EntryRow> createState() => _EntryRowState();
}

class _EntryRowState extends State<_EntryRow> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final entry = widget.entry;
    final selected = widget.selected;
    final reduced = DaMotion.isReduced(context);
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
    final time = subscriptionTime(entry);
    final bg = selected
        ? da.well
        : (_pressed || _hovered ? da.hover : Colors.transparent);

    return Semantics(
      selected: selected,
      button: true,
      label: [
        entry.title,
        entry.sourceTitle,
        time,
        entry.read ? '已读' : '未读',
        if (entry.starred) '已加星标',
        if (entry.preview.isNotEmpty) entry.preview,
      ].join('，'),
      excludeSemantics: true,
      onTap: widget.onTap,
      child: Focus(
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.space)) {
            widget.onTap();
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
            child: AnimatedScale(
              scale: _pressed && !reduced ? 0.985 : 1.0,
              duration: DaMotion.pressOf(context),
              curve: DaMotion.curve,
              child: DaAnimatedSurface(
                duration: DaMotion.overlayOf(context),
                curve: DaMotion.curve,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: da.borderRadiusRibbon,
                  border: _focused
                      ? Border.all(color: da.amber, width: 1.5)
                      : null,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) => Row(
                        children: [
                          if (!entry.read) ...[
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: da.amber,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              entry.sourceTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: da.uiTextStyle(
                                fontSize: 12,
                                color: da.ink2,
                              ),
                            ),
                          ),
                          if (entry.contentKind ==
                                  SubscriptionContentKind.summary ||
                              entry.contentKind ==
                                  SubscriptionContentKind.link) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: da.well,
                                borderRadius: da.borderRadiusFull,
                              ),
                              child: Text(
                                entry.contentKind ==
                                        SubscriptionContentKind.summary
                                    ? '摘要'
                                    : '链接',
                                style: da.uiTextStyle(
                                  fontSize: 10.5,
                                  color: da.ink2,
                                ),
                              ),
                            ),
                          ],
                          if (entry.captureId != null) ...[
                            const SizedBox(width: 4),
                            Icon(
                              LucideIcons.inbox,
                              size: 12,
                              color: entry.captureTrashed ? da.ink3 : da.ink2,
                            ),
                          ],
                          if (entry.starred) ...[
                            const SizedBox(width: 4),
                            Icon(LucideIcons.star, size: 14, color: da.amber),
                          ],
                          const SizedBox(width: 4),
                          if (_hovered &&
                              (widget.onToggleRead != null ||
                                  widget.onToggleStar != null)) ...[
                            if (widget.onToggleRead case final toggleRead?)
                              Tooltip(
                                message: entry.read ? '标为未读' : '标为已读',
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: toggleRead,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: Icon(
                                      entry.read
                                          ? LucideIcons.circle
                                          : LucideIcons.checkCheck,
                                      size: 14,
                                      color: da.ink2,
                                    ),
                                  ),
                                ),
                              ),
                            if (widget.onToggleStar case final toggleStar?)
                              Tooltip(
                                message: entry.starred ? '取消星标' : '加星标',
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: toggleStar,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: Icon(
                                      LucideIcons.star,
                                      size: 14,
                                      color: entry.starred ? da.amber : da.ink2,
                                    ),
                                  ),
                                ),
                              ),
                          ] else
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: constraints.maxWidth * 0.45,
                              ),
                              child: Text(
                                time,
                                textAlign: TextAlign.end,
                                maxLines: largeText ? 2 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: da.tabularTextStyle(
                                  fontSize: 12,
                                  color: da.ink2,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      entry.title,
                      maxLines: largeText
                          ? null
                          : (_looksLikeUrlTitle(entry.title) ? 2 : 3),
                      overflow: largeText ? null : TextOverflow.ellipsis,
                      style: da.uiTextStyle(
                        fontSize: 15,
                        height: 1.28,
                        fontWeight: entry.read && !selected
                            ? FontWeight.w500
                            : FontWeight.w700,
                      ),
                    ),
                    if (!largeText && entry.preview.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        entry.preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: da.uiTextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: da.ink2,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Container(
                      height: 0.5,
                      color: selected ? Colors.transparent : da.hairline,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

bool _looksLikeUrlTitle(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return false;
  return RegExp(r'^https?://', caseSensitive: false).hasMatch(trimmed) ||
      (!trimmed.contains(RegExp(r'\s')) && trimmed.contains('://'));
}

String subscriptionTime(SubscriptionEntry entry, {bool full = false}) {
  final found = entry.publishedAt == null;
  final date = entry.publishedAt ?? entry.discoveredAt;
  final now = DateTime.now();
  final sameYear = now.year == date.year;
  final time = daFormatTimeHm(date);
  final days = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(date.year, date.month, date.day)).inDays;
  final formatted = switch (days) {
    0 => full ? '今天 $time' : time,
    1 => full ? '昨天 $time' : '昨天',
    _ when full || !sameYear => daFormatIsoDate(date),
    _ => '${date.month}月${date.day}日',
  };
  return found ? '$formatted · 发现' : formatted;
}

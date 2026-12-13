import 'dart:math' as math;

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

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
    this.onRefresh,
  });

  final Object range;
  final List<SubscriptionEntry> entries;
  final String? selected;
  final bool showMore;
  final AsyncCallback loadMore;
  final ValueChanged<String> onOpen;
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
        event.metrics.extentAfter < 180 &&
        event.dragDetails != null) {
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
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
        itemCount: entries.length + 1,
        findChildIndexCallback: (key) =>
            key is ValueKey<String> ? indices[key.value] : null,
        itemBuilder: (context, index) {
          if (index == entries.length) {
            return Column(
              children: [
                if (widget.showMore)
                  TextButton(
                    onPressed: widget.loadMore,
                    child: const Text('加载更多'),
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

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    super.key,
    required this.entry,
    required this.selected,
    required this.onTap,
  });
  final SubscriptionEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
    final time = subscriptionTime(entry);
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
      onTap: onTap,
      child: Material(
        color: selected ? da.well : Colors.transparent,
        borderRadius: BorderRadius.circular(17),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(17),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (context, constraints) => Row(
                    children: [
                      if (!entry.read) ...[
                        Icon(Icons.circle, size: 6, color: da.ink2),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          entry.sourceTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: da.uiTextStyle(fontSize: 12, color: da.ink2),
                        ),
                      ),
                      if (entry.starred) ...[
                        Icon(Icons.star_rounded, size: 15, color: da.amber),
                        const SizedBox(width: 5),
                      ],
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth * 0.5,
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
                const SizedBox(height: 6),
                Text(
                  entry.title,
                  maxLines: largeText ? null : 3,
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
                  const SizedBox(height: 5),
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
                const SizedBox(height: 14),
                if (!selected)
                  Divider(height: 1, thickness: 0.5, color: da.hairline),
              ],
            ),
          ),
        ),
      ),
    );
  }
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

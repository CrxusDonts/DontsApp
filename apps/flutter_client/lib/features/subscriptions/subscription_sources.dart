// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'subscription_models.dart';

class SubscriptionSources extends StatefulWidget {
  const SubscriptionSources({
    super.key,
    required this.overview,
    required this.selected,
    required this.onSelect,
    this.collapsible = true,
  });

  final SubscriptionOverview overview;
  final SubscriptionScope selected;
  final ValueChanged<SubscriptionScope> onSelect;
  final bool collapsible;

  @override
  State<SubscriptionSources> createState() => _SubscriptionSourcesState();
}

class _SubscriptionSourcesState extends State<SubscriptionSources> {
  final _collapsed = <String>{};

  @override
  Widget build(BuildContext context) {
    final overview = widget.overview;
    final active = overview.sources.where((source) => source.active);
    final hasArchived = overview.sources.any((source) => !source.active);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _item(
          context,
          '全部来源',
          LucideIcons.layers,
          allSubscriptionSources,
          count: overview.unread(allSubscriptionSources),
        ),
        for (final group in overview.groups) ...[
          _item(
            context,
            group.name,
            LucideIcons.folder,
            (groupId: group.id, sourceId: null, archived: false),
            count: overview.unread((
              groupId: group.id,
              sourceId: null,
              archived: false,
            )),
            groupId: group.id,
          ),
          if (!_collapsed.contains(group.id))
            for (final source in active.where(
              (source) => source.groupId == group.id,
            ))
              _source(context, source, indent: true),
        ],
        for (final source in active.where((source) => source.groupId == null))
          _source(context, source),
        if (hasArchived) ...[
          const Divider(height: 16),
          _item(
            context,
            '已退订',
            LucideIcons.archive,
            archivedSubscriptionSources,
          ),
          if (widget.selected.archived || !widget.collapsible)
            for (final source in overview.sources.where(
              (source) => !source.active,
            ))
              _source(context, source, indent: true),
        ],
      ],
    );
  }

  Widget _source(
    BuildContext context,
    SubscriptionSource source, {
    bool indent = false,
  }) => _item(
    context,
    source.title,
    LucideIcons.rss,
    source.scope,
    count: source.unreadCount,
    indent: indent,
    detail: source.refreshing ? '正在更新' : source.lastError,
  );

  Widget _item(
    BuildContext context,
    String title,
    IconData icon,
    SubscriptionScope scope, {
    int? count,
    String? groupId,
    String? detail,
    bool indent = false,
  }) {
    final da = context.da;
    final selected = scope == widget.selected;
    final border = da.borderRadiusFull;
    return Row(
      children: [
        if (indent) const SizedBox(width: 17),
        Expanded(
          child: Semantics(
            selected: selected,
            button: true,
            child: Material(
              color: selected ? da.well : Colors.transparent,
              borderRadius: border,
              child: InkWell(
                onTap: () => widget.onSelect(scope),
                borderRadius: border,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        icon,
                        size: 15,
                        color: selected ? da.amber : da.ink2,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: da.uiTextStyle(
                            fontSize: 13,
                            color: selected ? da.ink : da.ink2,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (detail != null)
                        Tooltip(
                          message: detail,
                          child: Icon(
                            LucideIcons.info,
                            size: 14,
                            color: da.amber,
                          ),
                        ),
                      if (count != null && count > 0) ...[
                        const SizedBox(width: 4),
                        Text(
                          '$count',
                          style: da.tabularTextStyle(
                            fontSize: 12,
                            color: da.ink2,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (groupId != null && widget.collapsible)
          IconButton(
            tooltip: _collapsed.contains(groupId) ? '展开$title' : '收起$title',
            onPressed: () => setState(() {
              if (!_collapsed.remove(groupId)) _collapsed.add(groupId);
            }),
            icon: Icon(
              _collapsed.contains(groupId)
                  ? LucideIcons.chevronRight
                  : LucideIcons.chevronDown,
              size: 14,
              color: da.ink2,
            ),
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }
}

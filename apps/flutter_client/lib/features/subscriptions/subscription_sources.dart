// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    final da = context.da;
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
          DaAnimatedDisclosure(
            expanded: !widget.collapsible || !_collapsed.contains(group.id),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final source in active.where(
                  (source) => source.groupId == group.id,
                ))
                  _source(context, source, indent: true),
              ],
            ),
          ),
        ],
        for (final source in active.where((source) => source.groupId == null))
          _source(context, source),
        if (hasArchived) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Container(height: 0.5, color: da.hairline),
          ),
          _item(
            context,
            '已退订',
            LucideIcons.archive,
            archivedSubscriptionSources,
          ),
          DaAnimatedDisclosure(
            expanded: widget.selected.archived || !widget.collapsible,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final source in overview.sources.where(
                  (source) => !source.active,
                ))
                  _source(context, source, indent: true),
              ],
            ),
          ),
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
    refreshing: source.refreshing,
    errorDetail: source.lastError,
  );

  Widget _item(
    BuildContext context,
    String title,
    IconData icon,
    SubscriptionScope scope, {
    int? count,
    String? groupId,
    bool refreshing = false,
    String? errorDetail,
    bool indent = false,
  }) {
    final collapsed = groupId != null && _collapsed.contains(groupId);
    return _SourceNavRow(
      title: title,
      icon: icon,
      selected: scope == widget.selected,
      count: count,
      indent: indent,
      refreshing: refreshing,
      errorDetail: errorDetail,
      collapsibleGroup: groupId != null && widget.collapsible,
      collapsed: collapsed,
      onTap: () => widget.onSelect(scope),
      onToggleCollapse: groupId == null
          ? null
          : () => setState(() {
              if (!_collapsed.remove(groupId)) _collapsed.add(groupId);
            }),
    );
  }
}

class _SourceNavRow extends StatefulWidget {
  const _SourceNavRow({
    required this.title,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.count,
    this.indent = false,
    this.refreshing = false,
    this.errorDetail,
    this.collapsibleGroup = false,
    this.collapsed = false,
    this.onToggleCollapse,
  });

  final String title;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final int? count;
  final bool indent;
  final bool refreshing;
  final String? errorDetail;
  final bool collapsibleGroup;
  final bool collapsed;
  final VoidCallback? onToggleCollapse;

  @override
  State<_SourceNavRow> createState() => _SourceNavRowState();
}

class _SourceNavRowState extends State<_SourceNavRow> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final reduced = DaMotion.isReduced(context);
    final bg = widget.selected
        ? da.well
        : (_pressed || _hovered ? da.hover : Colors.transparent);
    final iconColor = widget.selected
        ? da.amber
        : (_hovered ? da.ink : da.ink2);
    final labelColor = widget.selected || _hovered ? da.ink : da.ink2;

    return Padding(
      padding: EdgeInsets.only(left: widget.indent ? 16 : 0, top: 2, bottom: 2),
      child: Semantics(
        selected: widget.selected,
        button: true,
        expanded: widget.collapsibleGroup ? !widget.collapsed : null,
        label: widget.title,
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
                  padding: EdgeInsets.fromLTRB(
                    widget.collapsibleGroup ? 4 : 12,
                    8,
                    12,
                    8,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: da.borderRadiusFull,
                    border: _focused
                        ? Border.all(color: da.amber, width: 1.5)
                        : null,
                  ),
                  child: Row(
                    children: [
                      if (widget.collapsibleGroup)
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: Tooltip(
                            message: widget.collapsed
                                ? '展开${widget.title}'
                                : '收起${widget.title}',
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: widget.onToggleCollapse,
                              child: Center(
                                child: AnimatedRotation(
                                  turns: widget.collapsed ? 0 : 0.25,
                                  duration: DaMotion.viewOf(context),
                                  curve: DaMotion.easeOut,
                                  child: Icon(
                                    LucideIcons.chevronRight,
                                    size: 13,
                                    color: da.ink3,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Icon(widget.icon, size: 15, color: iconColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: da.uiTextStyle(
                            fontSize: 13,
                            color: labelColor,
                            fontWeight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (widget.refreshing) ...[
                        const SizedBox(width: 4),
                        Tooltip(
                          message: '正在更新',
                          child: DaSpinner(size: 13, color: da.amber),
                        ),
                      ] else if (widget.errorDetail case final err?) ...[
                        const SizedBox(width: 4),
                        Tooltip(
                          message: err,
                          child: Icon(
                            LucideIcons.circleAlert,
                            size: 14,
                            color: da.danger,
                          ),
                        ),
                      ],
                      if (widget.count != null && widget.count! > 0) ...[
                        const SizedBox(width: 4),
                        Text(
                          '${widget.count}',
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
      ),
    );
  }
}

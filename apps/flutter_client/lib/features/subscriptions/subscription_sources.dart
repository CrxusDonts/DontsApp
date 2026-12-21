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
    final active = overview.sources.where((source) => source.active).toList();
    final archived = overview.sources
        .where((source) => !source.active)
        .toList();
    final children = <Widget>[];
    var selectedIndex = -1;

    void addScopeRow(
      SubscriptionScope scope,
      Widget row, {
      bool visible = true,
    }) {
      if (visible && scope == widget.selected) {
        selectedIndex = children.length;
      }
      children.add(row);
    }

    addScopeRow(
      allSubscriptionSources,
      _item(
        context,
        '全部来源',
        LucideIcons.layers,
        allSubscriptionSources,
        count: overview.unread(allSubscriptionSources),
      ),
    );
    for (final group in overview.groups) {
      final groupScope = (groupId: group.id, sourceId: null, archived: false);
      final groupExpanded =
          !widget.collapsible || !_collapsed.contains(group.id);
      addScopeRow(
        groupScope,
        _item(
          context,
          group.name,
          LucideIcons.folder,
          groupScope,
          count: overview.unread(groupScope),
          groupId: group.id,
        ),
      );
      for (final source in active.where((s) => s.groupId == group.id)) {
        addScopeRow(
          source.scope,
          DaAnimatedDisclosure(
            key: ValueKey('sub-source-disclosure-${source.id}'),
            expanded: groupExpanded,
            child: _source(context, source, indent: true),
          ),
          visible: groupExpanded,
        );
      }
    }
    for (final source in active.where((source) => source.groupId == null)) {
      addScopeRow(source.scope, _source(context, source));
    }
    if (archived.isNotEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Container(height: 0.5, color: da.hairline),
        ),
      );
      addScopeRow(
        archivedSubscriptionSources,
        _item(context, '已退订', LucideIcons.archive, archivedSubscriptionSources),
      );
      final archivedExpanded = widget.selected.archived || !widget.collapsible;
      for (final source in archived) {
        addScopeRow(
          source.scope,
          DaAnimatedDisclosure(
            key: ValueKey('sub-archived-disclosure-${source.id}'),
            expanded: archivedExpanded,
            child: _source(context, source, indent: true),
          ),
          visible: archivedExpanded,
        );
      }
    }

    return DaSlidingTrack(
      key: const ValueKey('subscription-sources-track'),
      axis: Axis.vertical,
      selectedIndex: selectedIndex,
      thumb: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: DecoratedBox(
          key: const ValueKey('subscription-sources-pill'),
          decoration: BoxDecoration(
            color: da.well,
            borderRadius: da.borderRadiusFull,
          ),
        ),
      ),
      children: children,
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
      managedSelectionBackground: true,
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
    this.managedSelectionBackground = false,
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
  final bool managedSelectionBackground;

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
    final bg = widget.selected
        ? (widget.managedSelectionBackground ? Colors.transparent : da.well)
        : (_pressed || _hovered ? da.hover : Colors.transparent);
    final iconColor = widget.selected
        ? da.amber
        : (_hovered ? da.ink : da.ink2);
    final labelColor = widget.selected || _hovered ? da.ink : da.ink2;
    final overlayDuration = DaMotion.fadeOverlayOf(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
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
          child: DaPressFeedback(
            variant: DaPressVariant.row,
            onTap: widget.onTap,
            onHoverChanged: (v) => setState(() => _hovered = v),
            onPressedChanged: (v) => setState(() => _pressed = v),
            child: DaAnimatedSurface(
              duration: overlayDuration,
              curve: DaMotion.snappyCurve,
              padding: EdgeInsets.fromLTRB(
                widget.indent
                    ? 28
                    : widget.collapsibleGroup
                    ? 4
                    : 12,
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
                            child: DaDisclosureChevron(
                              expanded: !widget.collapsed,
                              size: 13,
                              color: da.ink3,
                            ),
                          ),
                        ),
                      ),
                    ),
                  TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: iconColor),
                    duration: overlayDuration,
                    curve: DaMotion.snappyCurve,
                    builder: (context, color, _) =>
                        Icon(widget.icon, size: 15, color: color ?? iconColor),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TweenAnimationBuilder<Color?>(
                      tween: ColorTween(end: labelColor),
                      duration: overlayDuration,
                      curve: DaMotion.snappyCurve,
                      builder: (context, color, _) => Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: da.uiTextStyle(
                          fontSize: 13,
                          color: color ?? labelColor,
                          fontWeight: widget.selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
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
                      style: da.tabularTextStyle(fontSize: 12, color: da.ink2),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

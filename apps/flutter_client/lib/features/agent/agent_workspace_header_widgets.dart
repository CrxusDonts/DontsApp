// Shares Flutter Material primitives with the workbench.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_status_tag.dart';
import 'agent_delegated_tasks.dart';
import 'agent_ui_kit.dart';
import 'agent_workspace_selection.dart';

class AgentWorkspaceProposalStatusPill extends StatelessWidget {
  const AgentWorkspaceProposalStatusPill({super.key, required this.status});

  final Object? status;

  @override
  Widget build(BuildContext context) {
    final meta = agentProposalStatusMeta(status);
    return AgentStatusTag(
      label: meta.label,
      tone: meta.tone,
      showDot: status == 'pending',
    );
  }
}

class AgentWorkspaceHeaderSegmentedTabs extends StatelessWidget {
  const AgentWorkspaceHeaderSegmentedTabs({
    super.key,
    required this.tabs,
    required this.resolvedTab,
    required this.onSelectTab,
    this.hideInactiveCounts = false,
  });

  final List<({AgentWorkspaceTab tab, String label, int count})> tabs;
  final AgentWorkspaceTab resolvedTab;
  final ValueChanged<AgentWorkspaceTab> onSelectTab;
  final bool hideInactiveCounts;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final selectedIndex = tabs.indexWhere((entry) => entry.tab == resolvedTab);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: da.well,
        borderRadius: da.borderRadiusTile,
      ),
      child: DaSlidingTrack(
        selectedIndex: selectedIndex,
        thumb: DecoratedBox(
          decoration: BoxDecoration(
            color: da.segmentThumb,
            borderRadius: da.borderRadiusSegment,
            boxShadow: da.shadowSegment,
          ),
        ),
        children: [
          for (final entry in tabs)
            _HeaderSegmentedTabItem(
              key: ValueKey('agent-canvas-tab-${entry.tab.name}'),
              label: entry.label,
              count:
                  entry.tab == AgentWorkspaceTab.subagents &&
                      (!hideInactiveCounts || entry.tab == resolvedTab)
                  ? entry.count
                  : 0,
              selected: entry.tab == resolvedTab,
              onTap: () => onSelectTab(entry.tab),
            ),
        ],
      ),
    );
  }
}

class _HeaderSegmentedTabItem extends StatefulWidget {
  const _HeaderSegmentedTabItem({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_HeaderSegmentedTabItem> createState() =>
      _HeaderSegmentedTabItemState();
}

class _HeaderSegmentedTabItemState extends State<_HeaderSegmentedTabItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final fg = widget.selected
        ? da.fg
        : _hovered
        ? da.fg
        : da.fgMuted;
    return Semantics(
      button: true,
      selected: widget.selected,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: DaAnimatedSurface(
            duration: DaMotion.fadeOverlayOf(context),
            curve: DaMotion.snappyCurve,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: !widget.selected && _hovered
                  ? da.hover
                  : Colors.transparent,
              borderRadius: da.borderRadiusSegment,
            ),
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: fg),
              duration: DaMotion.resolve(context, DaMotion.snappyDuration),
              curve: DaMotion.snappyCurve,
              builder: (context, animatedColor, _) {
                final resolvedFg = animatedColor ?? fg;
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.label,
                      style: da.uiTextStyle(
                        fontSize: 11.5,
                        fontWeight: widget.selected
                            ? FontWeight.w500
                            : FontWeight.w400,
                        color: resolvedFg,
                      ),
                    ),
                    if (widget.count > 0) ...[
                      const SizedBox(width: 3),
                      Text(
                        '(${widget.count})',
                        style: da.monoTextStyle(
                          fontSize: 10.5,
                          color: widget.selected ? da.fgMuted : da.fgFaint,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class AgentWorkspaceSubagentBatchStrip extends StatelessWidget {
  const AgentWorkspaceSubagentBatchStrip({
    super.key,
    required this.tasks,
    required this.activeId,
    required this.onSelect,
    this.onLocateTask,
  });

  final List<Map<String, dynamic>> tasks;
  final String? activeId;
  final ValueChanged<String> onSelect;
  final VoidCallback? onLocateTask;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Container(
      decoration: BoxDecoration(
        color: da.glassClear,
        border: Border(top: BorderSide(color: da.hairline, width: 0.5)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < tasks.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    _SubagentBatchChip(
                      key: ValueKey('agent-subagent-chip-${tasks[i]['id']}'),
                      index: i + 1,
                      task: tasks[i],
                      selected: tasks[i]['id'] == activeId,
                      onTap: () => onSelect('${tasks[i]['id']}'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (onLocateTask != null) ...[
            const SizedBox(width: 8),
            daButton(
              variant: ShadButtonVariant.ghost,
              key: const ValueKey('agent-subagent-locate-button'),
              size: ShadButtonSize.sm,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              onPressed: onLocateTask,
              leading: Icon(
                LucideIcons.locateFixed,
                size: 13,
                color: da.fgMuted,
              ),
              child: Text(
                '定位到对话',
                style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SubagentBatchChip extends StatefulWidget {
  const _SubagentBatchChip({
    super.key,
    required this.index,
    required this.task,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final Map<String, dynamic> task;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SubagentBatchChip> createState() => _SubagentBatchChipState();
}

class _SubagentBatchChipState extends State<_SubagentBatchChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final status = widget.task['status'];
    final failed = status == 'failed';
    final role = agentDelegatedRoleLabel(widget.task);
    final bg = widget.selected
        ? (failed ? da.dangerTint : da.segmentThumb)
        : _hovered
        ? da.hover
        : Colors.transparent;
    final borderColor = widget.selected
        ? (failed ? da.danger.withValues(alpha: 0.4) : da.rimFlat)
        : Colors.transparent;
    final fg = widget.selected ? (failed ? da.danger : da.fg) : da.fgMuted;

    return Semantics(
      button: true,
      selected: widget.selected,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: da.borderRadiusRibbon,
              border: Border.all(color: borderColor, width: 0.5),
              boxShadow: widget.selected && !failed ? da.shadowSegment : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${widget.index}',
                  style: da.monoTextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: widget.selected && failed ? da.danger : da.fgFaint,
                  ),
                ),
                const SizedBox(width: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 112),
                  child: Text(
                    role,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(
                      fontSize: 12,
                      fontWeight: widget.selected
                          ? FontWeight.w500
                          : FontWeight.w400,
                      color: fg,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                AgentWorkspaceSubagentStatusIcon(status: status),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AgentWorkspaceSubagentStatusIcon extends StatelessWidget {
  const AgentWorkspaceSubagentStatusIcon({super.key, required this.status});

  final Object? status;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return switch (status) {
      'running' => DaBreathingDot(color: da.accentFg, size: 6, breathing: true),
      'succeeded' => Icon(LucideIcons.check, size: 12, color: da.success),
      'failed' => Icon(LucideIcons.x, size: 12, color: da.danger),
      'cancelled' => Icon(LucideIcons.ban, size: 11, color: da.fgFaint),
      _ => Icon(LucideIcons.circle, size: 8, color: da.fgFaint),
    };
  }
}

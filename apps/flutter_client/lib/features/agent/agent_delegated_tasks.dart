// Shares Flutter Material primitives with the task timeline.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import 'agent_delegated_task_row.dart';
import 'agent_delegated_tasks_helpers.dart';
import 'agent_soft_theme.dart';
import 'agent_timeline_read.dart';

export 'agent_delegated_tasks_helpers.dart';

/// A parent task's server-projected child jobs, rendered as a progressive
/// Native quiet timeline summary (when all succeeded) or one unified grouped
/// Native panel (when running, failed, cancelled, selected, or expanded).
class AgentDelegatedTasks extends StatefulWidget {
  const AgentDelegatedTasks({
    super.key,
    this.taskId,
    required this.tasks,
    this.selectedTaskId,
    this.cancellingIds = const <String>{},
    this.cancelErrorIds = const <String>{},
    this.collapsible = true,
    this.onSelect,
    this.onCancel,
    this.onStopBatch,
    this.onSteer,
    this.onRetry,
  });

  final String? taskId;
  final List<Map<String, dynamic>> tasks;
  final String? selectedTaskId;
  final Set<String> cancellingIds;
  final Set<String> cancelErrorIds;
  final bool collapsible;
  final ValueChanged<String>? onSelect;
  final ValueChanged<String>? onCancel;
  final VoidCallback? onStopBatch;
  final ValueChanged<Map<String, dynamic>>? onSteer;
  final ValueChanged<Map<String, dynamic>>? onRetry;

  @override
  State<AgentDelegatedTasks> createState() => _AgentDelegatedTasksState();
}

class _AgentDelegatedTasksState extends State<AgentDelegatedTasks> {
  bool? _manualOpen;
  bool _headerHovered = false;

  static bool _allSucceededFor(List<Map<String, dynamic>> tasks) =>
      tasks.isNotEmpty && tasks.every((t) => t['status'] == 'succeeded');

  static bool _hasActiveSelectionFor(
    List<Map<String, dynamic>> tasks,
    String? selectedTaskId,
  ) => selectedTaskId != null && tasks.any((t) => t['id'] == selectedTaskId);

  bool get _allSucceeded => _allSucceededFor(widget.tasks);
  bool get _hasActiveSelection =>
      _hasActiveSelectionFor(widget.tasks, widget.selectedTaskId);
  bool get _autoOpen => !_allSucceeded || _hasActiveSelection;
  bool get _expanded => !widget.collapsible ? true : (_manualOpen ?? _autoOpen);

  @override
  void didUpdateWidget(covariant AgentDelegatedTasks oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.taskId != widget.taskId) {
      _manualOpen = null;
      return;
    }
    final oldHasSelection = _hasActiveSelectionFor(
      oldWidget.tasks,
      oldWidget.selectedTaskId,
    );
    if (!oldHasSelection && _hasActiveSelection) {
      _manualOpen = null;
    }
    final oldAllSucceeded = _allSucceededFor(oldWidget.tasks);
    if (oldAllSucceeded && !_allSucceeded) {
      _manualOpen = null;
    }
  }

  void _toggleExpanded() {
    if (!widget.collapsible) return;
    const AgentTimelineRead().dispatch(context);
    setState(() {
      _manualOpen = !_expanded;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tasks.isEmpty) return const SizedBox.shrink();
    final da = context.da;
    final compact = isCompactViewport(context);
    final tasks = widget.tasks;
    final allSucceeded = _allSucceeded;
    final expanded = _expanded;

    var running = 0;
    var succeeded = 0;
    var failed = 0;
    var timeouts = 0;
    var cancelled = 0;
    for (final task in tasks) {
      switch (task['status']) {
        case 'running':
          running++;
        case 'succeeded':
          succeeded++;
        case 'failed':
          failed++;
          if (task['errorCode'] == 'timeout') timeouts++;
        case 'cancelled':
          cancelled++;
      }
    }
    final issueLabel = failed > 0
        ? (timeouts == failed ? '$timeouts 超时' : '$failed 失败')
        : null;
    final batchDuration = agentDelegatedFormatDuration(
      agentDelegatedBatchDurationMs(tasks),
    );

    final isQuietCollapsed = allSucceeded && !expanded;

    Widget headerTitle;
    if (isQuietCollapsed) {
      final titles = <String>[
        for (final task in tasks) agentDelegatedDisplayTitle(task),
      ];
      final titleList = switch (titles.length) {
        1 => titles[0],
        2 => '${titles[0]}、${titles[1]}',
        _ => '${titles[0]}、${titles[1]} 等',
      };
      headerTitle = Text(
        '${tasks.length} 个子智能体已完成 · $titleList',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: da.uiTextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w400,
          height: 1.35,
          color: _headerHovered ? da.ink : da.ink2,
        ),
      );
    } else {
      final baseStyle = da.uiTextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        height: 1.4,
        color: da.ink,
      );
      final dangerStyle = da.uiTextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 1.35,
        color: da.danger,
      );
      final spans = <InlineSpan>[];
      if (allSucceeded) {
        spans.add(TextSpan(text: '${tasks.length} 个子智能体已完成'));
      } else if (running == tasks.length) {
        spans.add(
          TextSpan(
            text: tasks.length == 1 ? '子智能体执行中' : '${tasks.length} 个子智能体并行执行中',
          ),
        );
      } else if (running > 0) {
        spans.add(TextSpan(text: '子智能体 · $succeeded/${tasks.length} 已完成'));
        if (issueLabel != null) {
          spans.add(const TextSpan(text: ' · '));
          spans.add(TextSpan(text: issueLabel, style: dangerStyle));
        }
        if (cancelled > 0) {
          spans.add(TextSpan(text: ' · $cancelled 已取消'));
        }
      } else {
        spans.add(TextSpan(text: '${tasks.length} 个子智能体'));
        if (succeeded > 0) {
          spans.add(TextSpan(text: ' · $succeeded 已完成'));
        }
        if (issueLabel != null) {
          spans.add(const TextSpan(text: ' · '));
          spans.add(TextSpan(text: issueLabel, style: dangerStyle));
        }
        if (cancelled > 0) {
          spans.add(TextSpan(text: ' · $cancelled 已取消'));
        }
      }
      headerTitle = Text.rich(
        TextSpan(style: baseStyle, children: spans),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    final showBatchDuration =
        batchDuration != null && (allSucceeded || !expanded);

    final headerContent = ConstrainedBox(
      constraints: BoxConstraints(minHeight: compact ? 44 : 32),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          children: <Widget>[
            Icon(
              allSucceeded ? LucideIcons.circleCheck : LucideIcons.gitFork,
              size: 18,
              color: allSucceeded ? da.success : da.ink2,
            ),
            const SizedBox(width: 7),
            Expanded(child: headerTitle),
            if (showBatchDuration || widget.collapsible) ...<Widget>[
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (showBatchDuration)
                    Text(
                      batchDuration,
                      style: da.tabularTextStyle(fontSize: 12, color: da.ink3),
                    ),
                  if (showBatchDuration && widget.collapsible)
                    const SizedBox(width: 6),
                  if (widget.collapsible)
                    DaDisclosureChevron(
                      expanded: expanded,
                      expandedTurns: 0.5,
                      size: 14,
                      color: da.ink3,
                      icon: LucideIcons.chevronDown,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );

    final Widget header = widget.collapsible
        ? Semantics(
            button: true,
            expanded: expanded,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _headerHovered = true),
              onExit: (_) => setState(() => _headerHovered = false),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const ValueKey('agent-delegated-toggle'),
                  borderRadius: da.borderRadiusRibbon,
                  hoverColor: da.well.withValues(alpha: 0.5),
                  onTap: _toggleExpanded,
                  child: headerContent,
                ),
              ),
            ),
          )
        : Semantics(header: true, child: headerContent);

    final rows = LayoutBuilder(
      builder: (context, constraints) {
        final narrow =
            constraints.maxWidth < (widget.onSteer == null ? 340 : 460);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (running > 0 && widget.onStopBatch != null)
              Row(
                children: [
                  Expanded(child: header),
                  TextButton(
                    key: ValueKey(
                      'agent-delegated-stop-batch-${widget.taskId}',
                    ),
                    onPressed: widget.onStopBatch,
                    child: const Text('停止整组'),
                  ),
                ],
              )
            else
              header,
            DaAnimatedDisclosure(
              expanded: expanded,
              child: !expanded
                  ? null
                  : Column(
                      children: [
                        for (final (index, task) in tasks.indexed)
                          if (task['id'] case final String id)
                            AgentDelegatedTaskRow(
                              key: ValueKey(id),
                              task: task,
                              lane: index,
                              last: index == tasks.length - 1,
                              selected: widget.selectedTaskId == id,
                              cancelling: widget.cancellingIds.contains(id),
                              cancelError: widget.cancelErrorIds.contains(id),
                              compact: compact,
                              narrow: narrow,
                              onSelect: widget.onSelect == null
                                  ? null
                                  : () => widget.onSelect!(id),
                              onCancel: widget.onCancel == null
                                  ? null
                                  : () => widget.onCancel!(id),
                              onSteer: widget.onSteer == null
                                  ? null
                                  : () => widget.onSteer!(task),
                              onRetry: widget.onRetry == null
                                  ? null
                                  : () => widget.onRetry!(task),
                            ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
    return Semantics(
      container: true,
      label: '子任务',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: isQuietCollapsed
            ? rows
            : AgentSoftPanel(
                key: const ValueKey('agent-delegated-group-panel'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: rows,
              ),
      ),
    );
  }
}

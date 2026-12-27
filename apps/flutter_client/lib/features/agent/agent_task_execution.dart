import 'dart:async';

// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/foundation.dart' show ValueListenable;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../data/api_client.dart';
import '../../ui/core/ui_core.dart';
import 'agent_controller.dart';
import 'agent_execution_details.dart';
import 'agent_execution_history.dart';
import 'agent_execution_header.dart';
import 'agent_protocol.dart';
import 'agent_task_execution_status.dart';
import 'agent_task_thinking_summary.dart';
import 'agent_timeline_read.dart';
import 'agent_ui_kit.dart';

/// One disclosure for the chronological execution rail inside a conversation.
class AgentTaskExecution extends StatefulWidget {
  const AgentTaskExecution({
    super.key,
    required this.api,
    required this.task,
    required this.historyVersion,
    required this.onOpenFile,
    this.onOpenTrace,
    this.createdSchedule = false,
    this.taskStream,
  });

  final ApiClient api;
  final Map<String, dynamic> task;
  final int historyVersion;
  final bool createdSchedule;
  final ValueChanged<String> onOpenFile;
  final VoidCallback? onOpenTrace;
  final ValueListenable<AgentTaskStreamState>? taskStream;

  @override
  State<AgentTaskExecution> createState() => _AgentTaskExecutionState();
}

class _AgentTaskExecutionState extends State<AgentTaskExecution> {
  late final _history = AgentExecutionHistory(() {
    if (mounted) setState(() {});
  });
  final _pageAnchor = GlobalKey();
  bool? _manualExpansion;
  Timer? _foldAfterCompletion;
  bool _expandedFor(Map<String, dynamic> task) =>
      _manualExpansion ??
      (agentTaskIsActive(task) ||
          (task['status'] == 'completed' && _foldAfterCompletion != null) ||
          (task['status'] == 'blocked' &&
              !const {
                'model_output_limit',
                'model_request_timeout',
                'answer_citations_unverified',
              }.contains(agentTaskBlockerCode(task))));
  bool get _expanded => _expandedFor(widget.task);
  String? _anchorId;
  bool _paging = false;
  bool _refreshAfterPaging = false;

  String get _taskId => widget.task['id'] as String;
  bool get _active => agentTaskIsActive(widget.task);

  @override
  void initState() {
    super.initState();
    if (_expanded) _load();
  }

  @override
  void didUpdateWidget(covariant AgentTaskExecution oldWidget) {
    super.didUpdateWidget(oldWidget);
    final activeChanged = agentTaskIsActive(oldWidget.task) != _active;
    if (widget.task['status'] != 'completed') {
      _foldAfterCompletion?.cancel();
      _foldAfterCompletion = null;
    } else if (activeChanged && _manualExpansion == null) {
      _foldAfterCompletion = Timer(const Duration(milliseconds: 2500), () {
        setState(() => _foldAfterCompletion = null);
        if (!_expanded) _history.cancel();
      });
    }
    if (activeChanged ||
        _expandedFor(oldWidget.task) != _expanded ||
        oldWidget.historyVersion != widget.historyVersion ||
        agentTaskApprovalsKey(oldWidget.task) !=
            agentTaskApprovalsKey(widget.task)) {
      _history.invalidate();
      if (_expanded) {
        if (_paging) {
          _refreshAfterPaging = true;
        } else {
          _load();
        }
      } else {
        _history.cancel();
      }
    }
  }

  @override
  void dispose() {
    _foldAfterCompletion?.cancel();
    _history.cancel();
    super.dispose();
  }

  Future<void> _load({String? cursor}) async {
    if (cursor != null && _paging) return;
    _paging = cursor != null;
    await _history.load(widget.api, _taskId, cursor: cursor);
    if (!mounted) return;
    _paging = false;
    if (_refreshAfterPaging) {
      _refreshAfterPaging = false;
      if (_expanded && !_history.failed) _load();
    }
  }

  double? _anchorOffset() {
    final row = _pageAnchor.currentContext?.findRenderObject();
    if (row == null || !row.attached) return null;
    return RenderAbstractViewport.maybeOf(row)
        ?.getOffsetToReveal(row, 0)
        .offset;
  }

  Future<void> _readEarlier() async {
    const AgentTimelineRead().dispatch(context);
    final before = _anchorOffset();
    final scroll = Scrollable.maybeOf(context)?.position;
    await _load(
      cursor: _history.failed ? _history.failedCursor : _history.nextCursor,
    );
    if (!mounted || before == null || scroll == null) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !_expanded || !scroll.hasPixels) return;
    final after = _anchorOffset();
    if (after != null && after != before) {
      scroll.jumpTo(
        (scroll.pixels + after - before).clamp(
          scroll.minScrollExtent,
          scroll.maxScrollExtent,
        ),
      );
    }
    setState(() => _anchorId = null);
  }

  Widget _historyControl(BuildContext context) {
    final da = context.da;
    final size = ShadTheme.of(context).buttonSizesTheme.sm;
    final paging = _paging || _history.nextCursor != null || _history.failed;
    return Padding(
      key: const ValueKey('agent-history-control'),
      padding: EdgeInsets.only(left: paging ? 22 : 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: _history.loading
            ? Container(
                height: paging ? size?.height : null,
                padding: paging ? size?.padding : null,
                child: DaLoadingStatus(
                  '正在读取…',
                  style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
                ),
              )
            : ShadButton.ghost(
                size: ShadButtonSize.sm,
                onPressed: _readEarlier,
                leading: Icon(
                  _history.failed
                      ? LucideIcons.rotateCw
                      : LucideIcons.chevronsUpDown,
                  size: 13,
                ),
                child: Text(_history.failed ? '重试读取步骤' : '展开更早步骤'),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ensureDaShadTheme(context, child: Builder(builder: _buildBody));
  }

  Widget _buildBody(BuildContext context) {
    final da = context.da;
    final rows = orderAgentTaskExecutionItems(_history, widget.task);
    final stream = widget.taskStream;
    _anchorId ??= rows.firstOrNull?['id'] as String?;

    Widget buildThinkingSlot() {
      if (stream == null) {
        final thinking = widget.task['thinkingSummary'] as String? ?? '';
        return thinking.trim().isEmpty
            ? const SizedBox.shrink()
            : AgentTaskThinkingSummary(
                summary: thinking,
                streaming: agentTaskIsThinking(widget.task),
              );
      }
      return ValueListenableBuilder<AgentTaskStreamState>(
        valueListenable: stream,
        builder: (context, live, _) {
          final thinking = live.thinkingSummary.isNotEmpty
              ? live.thinkingSummary
              : (widget.task['thinkingSummary'] as String? ?? '');
          return thinking.trim().isEmpty
              ? const SizedBox.shrink()
              : AgentTaskThinkingSummary(
                  summary: thinking,
                  streaming: agentTaskIsThinking(
                    widget.task,
                    liveAction: live.currentAction,
                    liveActivityKind: live.lastLiveActivityKind,
                    liveText: live.currentText,
                  ),
                );
        },
      );
    }

    final entries = groupAgentExecutionItems(rows);
    final stepTotal = rows.length;
    final activeIdle =
        _active &&
        rows.isEmpty &&
        daNonEmptyString(widget.task['plan']) == null &&
        daNonEmptyString(widget.task['thinkingSummary']) == null &&
        !_history.failed &&
        _history.nextCursor == null &&
        !_history.loading;
    final activeMillis = widget.task['activeMillis'];
    final durationLabel = activeMillis is int
        ? formatAgentTaskExecutionDuration(activeMillis)
        : null;
    final executionUsage = agentMap(widget.task['executionUsage']);
    final outputTokensUsed = executionUsage['outputTokensUsed'];
    final footerSummary = <String>[
      if (outputTokensUsed is int && outputTokensUsed > 0)
        '$outputTokensUsed tokens',

      ?durationLabel,
    ].join(' · ');
    final canOpenProcess =
        !_active &&
        widget.onOpenTrace != null &&
        (rows.isNotEmpty ||
            (widget.task['toolCalls'] is int &&
                (widget.task['toolCalls'] as int) > 0) ||
            (widget.task['modelRequests'] is int &&
                (widget.task['modelRequests'] as int) > 0) ||
            agentList(widget.task['delegatedTasks']).isNotEmpty ||
            agentList(widget.task['materials']).isNotEmpty);

    Widget buildHeader([AgentTaskStreamState? live]) {
      final moving = agentTaskHeaderIsMoving(
        widget.task,
        rows,
        liveAction: live?.currentAction,
        liveText: live?.currentText,
      );
      return AgentExecutionHeader(
        status: widget.task['status'],
        hasDeliveryGap:
            widget.task['status'] == 'completed' &&
            agentList(widget.task['deliveries'])
                .any(agentDeliveryNeedsAttention),
        running: _active,
        moving: moving,
        stepCount: stepTotal,
        activeMillis: activeMillis is int ? activeMillis : null,
        expanded: _expanded,
        title: DaTextShimmer(
          text: buildAgentTaskExecutionHeaderLabel(
            widget.task,
            rows,
            createdSchedule: widget.createdSchedule,
            liveAction: live?.currentAction,
            liveActivityKind: live?.lastLiveActivityKind,
            liveText: live?.currentText,
          ),
          active: moving,
          style: da.uiTextStyle(
            fontSize: 14,
            height: 1.45,
            color: moving ? da.ink2 : da.ink,
          ),
        ),
        onToggle: activeIdle
            ? null
            : () {
                const AgentTimelineRead().dispatch(context);
                setState(() => _manualExpansion = !_expanded);
                if (!_expanded) {
                  _history.cancel();
                } else if (!_history.loaded && !_history.loading) {
                  _load();
                }
              },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        stream == null || !_active
            ? buildHeader()
            : ValueListenableBuilder<AgentTaskStreamState>(
                valueListenable: stream,
                builder: (context, live, _) => buildHeader(live),
              ),
        NotificationListener<AgentTimelineRead>(
          onNotification: (_) {
            // Keep an inspected step visible when the run ends.
            _manualExpansion = true;
            return false;
          },
          child: DaAnimatedDisclosure(
            expanded: _expanded,
            // Keep the open/close spring. Prepended rows must contribute their
            // full extent in the frame that restores the reading position.
            duration: Duration.zero,
            child: _expanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      buildThinkingSlot(),
                      if (widget.task['plan'] case final String plan
                          when plan.trim().isNotEmpty)
                        AgentTaskRunPlan(plan: plan),
                      if (_history.loading ||
                          _history.failed ||
                          _history.nextCursor != null)
                        _historyControl(context),
                      if (rows.isEmpty &&
                          _history.loaded &&
                          !_active &&
                          !_history.loading &&
                          !_history.failed &&
                          _history.nextCursor == null &&
                          daNonEmptyString(widget.task['plan']) == null &&
                          daNonEmptyString(widget.task['thinkingSummary']) ==
                              null)
                        Text(
                          widget.task['toolCalls'] is int &&
                                  (widget.task['toolCalls'] as int) > 0
                              ? '详细调用记录暂未同步。'
                              : '暂无可显示的执行步骤。',
                          style: da.uiTextStyle(
                            fontSize: 12,
                            color: da.fgMuted,
                          ),
                        ),
                      if (rows.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2, bottom: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              for (final (index, entry) in entries.indexed)
                                Column(
                                  key: ValueKey(
                                    'agent-execution-item-${entry.keyId}',
                                  ),
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    SizedBox(
                                      height: 0,
                                      key:
                                          entry.items.any(
                                            (e) => e['id'] == _anchorId,
                                          )
                                          ? _pageAnchor
                                          : null,
                                    ),
                                    switch (entry) {
                                      AgentExecutionSingleEntry(:final item) =>
                                        AgentExecutionStep(
                                          api: widget.api,
                                          item: item,
                                          taskId: _taskId,
                                          historyVersion: widget.historyVersion,
                                          onOpenFile: widget.onOpenFile,
                                          isLast: index == entries.length - 1,
                                        ),
                                      AgentExecutionBatchEntry() =>
                                        AgentExecutionBatchStep(
                                          api: widget.api,
                                          batch: entry,
                                          taskId: _taskId,
                                          historyVersion: widget.historyVersion,
                                          onOpenFile: widget.onOpenFile,
                                          isLast: index == entries.length - 1,
                                        ),
                                    },
                                  ],
                                ),
                            ],
                          ),
                        ),
                      if (canOpenProcess)
                        Container(
                          margin: EdgeInsets.only(
                            left: rows.isNotEmpty ? 22 : 0,
                            top: 4,
                          ),
                          padding: const EdgeInsets.only(top: 6),
                          decoration: BoxDecoration(
                            border: Border(
                              top: BorderSide(color: da.hairline, width: 0.5),
                            ),
                          ),
                          child: Row(
                            children: [
                              if (footerSummary.isNotEmpty)
                                Expanded(
                                  child: Text(
                                    footerSummary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: da
                                        .monoTextStyle(
                                          fontSize: 11.5,
                                          color: da.fgMuted,
                                        )
                                        .copyWith(
                                          fontFeatures: const <FontFeature>[
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                  ),
                                )
                              else
                                const Spacer(),
                              daButton(
                                variant: ShadButtonVariant.ghost,
                                key: const ValueKey(
                                  'agent-execution-open-trace',
                                ),
                                size: ShadButtonSize.sm,
                                onPressed: widget.onOpenTrace,
                                trailing: Icon(
                                  LucideIcons.arrowUpRight,
                                  size: 13,
                                  color: da.fgMuted,
                                ),
                                child: Text(
                                  '过程与耗时',
                                  style: da.uiTextStyle(
                                    fontSize: 12,
                                    color: da.fgMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  )
                : null,
          ),
        ),
      ],
    );
  }
}

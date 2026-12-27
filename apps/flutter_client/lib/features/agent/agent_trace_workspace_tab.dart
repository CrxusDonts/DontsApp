import 'dart:async';

import 'package:dio/dio.dart';
// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../data/api_client.dart';
import '../../ui/core/ui_core.dart';
import 'agent_controller.dart';
import 'agent_execution_rail.dart';
import 'agent_execution_history.dart';
import 'agent_protocol.dart';
import 'agent_trace_builder.dart';
import 'agent_trace_waterfall.dart';
import 'agent_trace_waterfall_rows.dart';
import 'agent_ui_kit.dart';
import 'agent_workspace_subagents_helpers.dart';

/// Lazy-loaded `trace` tab host mounted inside [AgentWorkspace]'s 5-slot
/// [DaAnimatedIndexedStack].
///
/// Preserves loaded execution items across tab switches (never wiping back to
/// skeletons during refreshes), pauses live tickers when `!active`, and loads
/// subagent steps strictly on demand when expanded.
class AgentWorkspaceTrace extends StatefulWidget {
  const AgentWorkspaceTrace({
    super.key,
    required this.api,
    required this.controller,
    required this.task,
    required this.active,
    required this.onOpenSubagent,
    required this.onOpenFile,
  });

  final ApiClient api;
  final AgentController controller;
  final Map<String, dynamic> task;
  final bool active;
  final ValueChanged<String> onOpenSubagent;
  final ValueChanged<String> onOpenFile;

  @override
  State<AgentWorkspaceTrace> createState() => _AgentWorkspaceTraceState();
}

class _AgentWorkspaceTraceState extends State<AgentWorkspaceTrace> {
  late AgentExecutionHistory _history = _newHistory();

  AgentExecutionHistory _newHistory() => AgentExecutionHistory(() {
    if (mounted) setState(() {});
  });

  final Map<String, Map<String, dynamic>> _delegatedDetails =
      <String, Map<String, dynamic>>{};
  final Set<String> _openSubagents = <String>{};
  final Map<String, (Object?, Object?)> _requested = {};
  final Map<String, CancelToken> _subagentTokens = <String, CancelToken>{};

  String? _selectedId;
  bool _showDetail = false;
  int _lastHistoryVersion = -1;

  String get _taskId => '${widget.task['id'] ?? ''}';

  @override
  void initState() {
    super.initState();
    _lastHistoryVersion = widget.controller.executionHistoryVersion;
    if (widget.active && _taskId.isNotEmpty) {
      unawaited(_history.load(widget.api, _taskId));
    }
  }

  @override
  void didUpdateWidget(covariant AgentWorkspaceTrace oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldTaskId = '${oldWidget.task['id'] ?? ''}';
    final taskChanged =
        oldTaskId != _taskId ||
        oldWidget.task['goalRevision'] != widget.task['goalRevision'];
    final versionChanged =
        _lastHistoryVersion != widget.controller.executionHistoryVersion;

    if (taskChanged) {
      _cancelSubagentRequests();
      _selectedId = null;
      _showDetail = false;
      _delegatedDetails.clear();
      _openSubagents.clear();
      _requested.clear();
      _history.cancel();
      _history = _newHistory();
      _lastHistoryVersion = widget.controller.executionHistoryVersion;
      if (widget.active && _taskId.isNotEmpty) {
        unawaited(_history.load(widget.api, _taskId));
      }
      return;
    }

    _refreshOpenSteps();
    if ((!oldWidget.active && widget.active && !_history.loaded) ||
        (widget.active && versionChanged)) {
      _lastHistoryVersion = widget.controller.executionHistoryVersion;
      if (_taskId.isNotEmpty && !_history.loading) {
        unawaited(_history.load(widget.api, _taskId));
      }
    }
  }

  void _cancelSubagentRequests() {
    for (final token in _subagentTokens.values) {
      token.cancel();
    }
    _subagentTokens.clear();
  }

  @override
  void dispose() {
    _history.cancel();
    _cancelSubagentRequests();
    super.dispose();
  }

  void _toggleSubagent(String childId, bool open) {
    if (open) {
      setState(() => _openSubagents.add(childId));
      _refreshOpenSteps();
    } else {
      setState(() => _openSubagents.remove(childId));
    }
  }

  void _refreshOpenSteps() {
    if (!widget.active || _taskId.isEmpty || _openSubagents.isEmpty) return;
    for (final child in agentList(widget.task['delegatedTasks'])) {
      final id = child['id'];
      if (id is! String ||
          !_openSubagents.contains(id) ||
          _subagentTokens.containsKey(id)) {
        continue;
      }
      final version = (child['traceVersion'], child['status']);
      if (_requested[id] == version) continue;
      _requested[id] = version;
      unawaited(_loadSubagentSteps(id));
    }
  }

  Future<void> _loadSubagentSteps(String childId) async {
    final token = CancelToken();
    final previous = _delegatedDetails[childId];
    final afterStep = computeDelegatedAfterStep(agentList(previous?['steps']));
    setState(() => _subagentTokens[childId] = token);
    try {
      final detail = await widget.controller.delegatedTaskDetail(
        _taskId,
        childId,
        afterStep: afterStep > 0 ? afterStep : null,
        cancelToken: token,
      );
      if (!mounted || token.isCancelled) return;
      _delegatedDetails[childId] = mergeDelegatedDetailPayload(
        previous: previous,
        incoming: detail,
      ).detail;
    } catch (_) {
      if (!mounted || token.isCancelled) return;
      _openSubagents.remove(childId);
      _requested.remove(childId);
      _delegatedDetails.remove(childId);
    } finally {
      if (mounted && identical(_subagentTokens[childId], token)) {
        setState(() => _subagentTokens.remove(childId));
        // The child may have advanced while this request was in flight.
        _refreshOpenSteps();
      }
    }
  }

  void _handleSelectSpan(AgentTraceSpan span) {
    final meta = span.meta;
    if (meta is AgentTraceSubagentMeta) {
      widget.onOpenSubagent(meta.childId);
      return;
    }
    if (meta is AgentTraceSubagentStepMeta) {
      widget.onOpenSubagent(meta.childId);
      return;
    }
    setState(() {
      _selectedId = span.id == _selectedId ? null : span.id;
      _showDetail = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final mergedItems = _history.withLiveItems(
      agentList(widget.task['liveExecutionItems']),
    );
    final result = buildAgentTraceSpans(
      task: widget.task,
      executionItems: mergedItems.values.toList(),
      delegatedTasks: agentList(widget.task['delegatedTasks']),
      delegatedDetails: {
        for (final id in _openSubagents) id: ?_delegatedDetails[id],
      },
    );

    if (_history.loading && !_history.loaded && result.spans.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: AgentLoadingPlaceholder(lines: 4),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: <Widget>[
        if (_history.loading && result.spans.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DaLoadingStatus(
              '正在同步最新步骤…',
              style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
            ),
          ),
        if (_history.failed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: DaBanner(
              message: '无法读取完整执行过程。',
              tone: DaStatusTone.warning,
              rounded: true,
              margin: EdgeInsets.zero,
              trailing: ShadButton.outline(
                size: ShadButtonSize.sm,
                onPressed: () => unawaited(_history.load(widget.api, _taskId)),
                child: const Text('重试'),
              ),
            ),
          ),
        AgentTraceWaterfall(
          key: ValueKey((_taskId, widget.task['goalRevision'])),
          modelName: widget.task['modelName'] as String?,
          result: result,
          active: widget.active,
          loadingSubagentIds: _subagentTokens.keys.toSet(),
          selectedSpanId: _selectedId,
          selectedDetail: _selectedId == null
              ? null
              : _selectedDetail(context, result.spans),
          onSelectSpan: _handleSelectSpan,
          onToggleSubagent: _toggleSubagent,
        ),
        if (_history.nextCursor != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: daButton(
                variant: ShadButtonVariant.ghost,
                size: ShadButtonSize.sm,
                onPressed: _history.loading
                    ? null
                    : () => unawaited(
                        _history.load(
                          widget.api,
                          _taskId,
                          cursor: _history.nextCursor,
                        ),
                      ),
                leading: const Icon(LucideIcons.history, size: 13),
                child: const Text('加载更早执行步骤'),
              ),
            ),
          ),
      ],
    );
  }

  Widget? _selectedDetail(BuildContext context, List<AgentTraceSpan> spans) {
    for (final span in spans) {
      if (span.id == _selectedId) return _buildSelectedDetail(context, span);
      final detail = _selectedDetail(context, span.children);
      if (detail != null) return detail;
    }
    return null;
  }

  Widget _buildSelectedDetail(BuildContext context, AgentTraceSpan span) {
    final da = context.da;
    final meta = span.meta;
    final item = meta is AgentTraceExecutionItemMeta ? meta.item : null;
    final preview = daNonEmptyString(item?['preview']);
    final outputPreview = daNonEmptyString(item?['outputPreview']);
    final style = da.tabularTextStyle(fontSize: 12, color: da.ink2);
    return Container(
      key: const ValueKey('agent-trace-selected-detail'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: da.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  span.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: da.uiTextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: da.ink,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('agent-trace-close-detail'),
                tooltip: '收起详情',
                icon: Icon(LucideIcons.x, size: 15, color: da.ink2),
                onPressed: () => _handleSelectSpan(span),
              ),
            ],
          ),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              Text(
                '开始 +${formatAgentTraceSpanDuration(span.start)}',
                style: style,
              ),
              if (span.end case final end?)
                Text('结束 +${formatAgentTraceSpanDuration(end)}', style: style),
              Text(
                span.unmeasured
                    ? '耗时未记录'
                    : '耗时 ${formatAgentTraceSpanDuration(span.durationSeconds)}',
                style: style,
              ),
              if (span.tokens case final n?) Text('$n tokens', style: style),
            ],
          ),
          if (daNonEmptyString(widget.task['goal']) case final String goal
              when meta is AgentTraceTaskMeta)
            Text(goal, style: da.uiTextStyle(fontSize: 13, height: 1.5)),
          if (item != null && !_showDetail) ...[
            if (preview != null)
              Text(
                preview,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: da.monoTextStyle(fontSize: 12, color: da.ink2),
              ),
            if (outputPreview != null)
              Text(
                outputPreview,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: da.uiTextStyle(fontSize: 13, color: da.ink),
              ),
          ],
          if (meta is AgentTraceExecutionItemMeta) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (meta.workspacePath case final path?)
                  ShadButton.outline(
                    size: ShadButtonSize.sm,
                    onPressed: () => widget.onOpenFile(path),
                    leading: const Icon(LucideIcons.folderOpen, size: 13),
                    child: const Text('在文件中查看'),
                  ),
                ShadButton.ghost(
                  size: ShadButtonSize.sm,
                  onPressed: () => setState(() => _showDetail = !_showDetail),
                  child: Text(_showDetail ? '收起完整详情' : '查看完整详情'),
                ),
              ],
            ),
            if (_showDetail)
              AgentExecutionDetailLoader(
                key: ValueKey((
                  meta.itemId,
                  meta.item['revision'],
                  _lastHistoryVersion,
                )),
                api: widget.api,
                taskId: _taskId,
                item: meta.item,
                onOpenFile: widget.onOpenFile,
              ),
          ],
        ],
      ),
    );
  }
}

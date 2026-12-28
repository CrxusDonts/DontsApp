import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../ui/core/ui_core.dart';
import '../agent_compaction_status.dart';
import '../agent_execution_header.dart';
import '../agent_task_execution_status.dart';
import '../agent_task_thinking_summary.dart';
import '../agent_timeline_read.dart';
import '../agent_ui_kit.dart';
import 'local_agent_controller.dart';
import 'local_agent_details.dart';
import 'local_agent_execution_steps.dart';
import 'local_agent_report.dart';
import 'local_agent_thread.dart';

/// Cloud-aligned inline execution timeline rendered above each local assistant
/// turn: live phase shimmer, elapsed clock, streaming thinking summary,
/// batched read-tool rail, auto-compaction pill, and full history link.
class LocalTurnExecution extends StatefulWidget {
  const LocalTurnExecution({
    super.key,
    required this.controller,
    required this.thread,
    required this.active,
    required this.hasAnswer,
    this.report,
  });

  final LocalAgentController controller;
  final LocalThread thread;
  final bool active;
  final bool hasAnswer;
  final LocalTurnReport? report;

  @override
  State<LocalTurnExecution> createState() => _LocalTurnExecutionState();
}

class _LocalTurnExecutionState extends State<LocalTurnExecution> {
  bool? _manualExpansion;
  Timer? _foldAfterCompletion;

  bool get _expanded =>
      _manualExpansion ??
      (widget.active ||
          (widget.report?.status == 'completed' &&
              _foldAfterCompletion != null) ||
          (widget.report != null &&
              widget.report!.status != 'completed' &&
              widget.report!.status != 'cancelled'));

  @override
  void didUpdateWidget(covariant LocalTurnExecution oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active) {
      _foldAfterCompletion?.cancel();
      _foldAfterCompletion = null;
    } else if (oldWidget.active &&
        widget.report?.status == 'completed' &&
        _manualExpansion == null) {
      _foldAfterCompletion?.cancel();
      if (DaMotion.shouldAnimateAmbient(context)) {
        _foldAfterCompletion = Timer(const Duration(milliseconds: 2500), () {
          if (mounted) setState(() => _foldAfterCompletion = null);
        });
      } else {
        _foldAfterCompletion = null;
      }
    }
  }

  @override
  void dispose() {
    _foldAfterCompletion?.cancel();
    super.dispose();
  }

  String _activeTitle(List<LocalToolResult> steps) {
    final thread = widget.thread;
    if (thread.stopping) return '正在停止…';
    if (thread.approval case final approval?) {
      return '等待确认 · ${localToolLabel(approval.tool)}';
    }
    if (thread.isAutoCompacting) return '正在自动压缩上下文';
    final runningStep = steps
        .where((s) => s.outcome == LocalToolOutcome.running)
        .lastOrNull;
    if (runningStep != null) {
      return localActivityPhrase(runningStep.tool);
    }
    final action = thread.activity;
    if (action != null && action.isNotEmpty && action != 'model') {
      return localActivityPhrase(action);
    }
    if (thread.liveThinkingActive) return '正在思考';
    if (widget.hasAnswer) return '正在回复';
    return thread.waking ? '正在汇总子任务结果' : '正在处理';
  }

  String _completedTitle(LocalTurnReport report) {
    final base = switch (report.status) {
      'completed' =>
        report.unusedWriteScope
            ? '已生成回答 · 未改动文件'
            : widget.hasAnswer
            ? '已生成回答'
            : '处理完成',
      'cancelled' => '已停止',
      'unknown' => '结果待核实',
      _ => '执行未完成',
    };
    final duration = formatAgentTaskExecutionDuration(report.activeMillis);
    return duration == null ? base : '$base · $duration';
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final thread = widget.thread;
    final report = widget.report;
    final active = widget.active;

    final steps = active
        ? <LocalToolResult>[...thread.liveSteps, ...thread.liveEffects]
        : <LocalToolResult>[
            ...?report?.orderedSteps,
            ...?report?.effects,
          ];
    final thinking = active
        ? thread.liveThinking.toString()
        : (report?.thinkingSummary ?? '');
    final thinkingStreaming =
        active && thread.liveThinkingActive && !widget.hasAnswer;
    final autoCompacting = active && thread.isAutoCompacting;
    final completedCompactions = active
        ? thread.liveCompletedCompactions
        : (report?.completedCompactions ?? const <LocalToolResult>[]);

    final entries = groupLocalSteps(steps);
    final stepTotal = steps.length;
    final hasBody =
        thinking.trim().isNotEmpty ||
        entries.isNotEmpty ||
        (report?.children.isNotEmpty ?? false) ||
        (report?.checkShellFiles ?? false) ||
        (!active && report != null);

    final status = active
        ? (thread.awaitingApproval ? 'waiting_confirmation' : 'running')
        : (report?.status ?? 'completed');
    final moving =
        active &&
        !thread.awaitingApproval &&
        (thread.stopping ||
            steps.any((s) => s.outcome == LocalToolOutcome.running) ||
            (thread.activity != null &&
                thread.activity!.isNotEmpty &&
                thread.activity != 'model') ||
            !widget.hasAnswer);
    final headerText = active ? _activeTitle(steps) : _completedTitle(report!);

    final canOpenHistory =
        !active && widget.controller.available && thread.persisted;
    final footerSummary = report == null
        ? ''
        : <String>[
            if (report.model.isNotEmpty) report.model,
            if (report.unusedWriteScope) '本轮未执行文件修改或命令',
            if (report.usage.isNotEmpty) report.usage,
          ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AgentExecutionHeader(
          status: status,
          hasDeliveryGap: !active && (report?.needsReview ?? false),
          running: active,
          moving: moving,
          stepCount: stepTotal,
          activeMillis: active ? thread.elapsedMillis : report?.activeMillis,
          expanded: _expanded,
          title: DaTextShimmer(
            text: headerText,
            active: moving,
            style: da.uiTextStyle(
              fontSize: 14,
              height: 1.45,
              color: moving ? da.ink2 : da.ink,
            ),
          ),
          onToggle: !hasBody
              ? null
              : () {
                  const AgentTimelineRead().dispatch(context);
                  setState(() => _manualExpansion = !_expanded);
                },
        ),
        if (autoCompacting)
          const Padding(
            padding: EdgeInsets.only(top: 4, bottom: 2),
            child: Align(
              alignment: Alignment.centerLeft,
              child: AgentAutoCompactingStatus(),
            ),
          )
        else if (completedCompactions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 2),
            child: Align(
              alignment: Alignment.centerLeft,
              child: AgentAutoCompactedPill(
                items: [
                  for (var i = 0; i < completedCompactions.length; i++)
                    {
                      'id': 'local-compaction-$i',
                      'kind': 'compaction',
                      'name': 'context_compaction',
                      'status': 'completed',
                    },
                ],
                onTap: canOpenHistory
                    ? () => showLocalExecutionHistory(
                        context,
                        widget.controller,
                      )
                    : null,
              ),
            ),
          ),
        NotificationListener<AgentTimelineRead>(
          onNotification: (_) {
            _manualExpansion = true;
            return false;
          },
          child: DaAnimatedDisclosure(
            expanded: _expanded && hasBody,
            duration: Duration.zero,
            child: _expanded && hasBody
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (thinking.trim().isNotEmpty)
                        AgentTaskThinkingSummary(
                          summary: thinking,
                          streaming: thinkingStreaming,
                        ),
                      if (entries.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2, bottom: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final (index, entry) in entries.indexed)
                                switch (entry) {
                                  LocalSingleStep(:final result) =>
                                    LocalStepRow(
                                      result: result,
                                      isLast: index == entries.length - 1,
                                    ),
                                  LocalBatchSteps() => LocalBatchRow(
                                    batch: entry,
                                    isLast: index == entries.length - 1,
                                  ),
                                },
                            ],
                          ),
                        ),
                      if (report?.checkShellFiles == true)
                        Padding(
                          padding: const EdgeInsets.only(left: 24, bottom: 6),
                          child: Text(
                            'Shell 命令可能已改动项目文件。退出码非零、停止或超时都不会回滚，请先核对文件再重试。',
                            style: da.uiTextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: da.warning,
                            ),
                          ),
                        ),
                      if (report != null && report.children.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(left: 24, bottom: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final child in report.children)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    '${child.ordinal}. ${child.title} · ${child.label}',
                                    style: da.uiTextStyle(
                                      fontSize: 12.5,
                                      color: da.fgMuted,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (!active &&
                          (footerSummary.isNotEmpty || canOpenHistory))
                        Container(
                          margin: EdgeInsets.only(
                            left: entries.isNotEmpty ? 22 : 0,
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
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: da.uiTextStyle(
                                      fontSize: 11.5,
                                      color: da.fgMuted,
                                    ),
                                  ),
                                )
                              else
                                const Spacer(),
                              if (canOpenHistory)
                                daButton(
                                  variant: ShadButtonVariant.ghost,
                                  size: ShadButtonSize.sm,
                                  onPressed: () => showLocalExecutionHistory(
                                    context,
                                    widget.controller,
                                  ),
                                  trailing: Icon(
                                    LucideIcons.arrowUpRight,
                                    size: 13,
                                    color: da.fgMuted,
                                  ),
                                  child: Text(
                                    '完整执行记录',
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

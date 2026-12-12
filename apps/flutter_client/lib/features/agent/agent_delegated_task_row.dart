import 'dart:async';

// Shares Flutter Material primitives with the task timeline.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_delegated_task_controls.dart';
import 'agent_delegated_tasks_helpers.dart';
import 'agent_ui_kit.dart';
import 'agent_timeline_read.dart';

class AgentDelegatedTaskRow extends StatefulWidget {
  const AgentDelegatedTaskRow({
    required super.key,
    required this.task,
    required this.selected,
    required this.lane,
    required this.last,
    required this.cancelling,
    required this.cancelError,
    required this.compact,
    required this.narrow,
    this.onSelect,
    this.onCancel,
    this.onRetry,
  });

  final Map<String, dynamic> task;
  final bool selected, last;
  final int lane;
  final bool cancelling;
  final bool cancelError;
  final bool compact;
  final bool narrow;
  final VoidCallback? onSelect;
  final VoidCallback? onCancel;
  final VoidCallback? onRetry;

  @override
  State<AgentDelegatedTaskRow> createState() => _AgentDelegatedTaskRowState();
}

class _AgentDelegatedTaskRowState extends State<AgentDelegatedTaskRow>
    with TickerProviderStateMixin {
  bool _showLog = false;
  Timer? _elapsedTimer;
  int? _liveElapsedMs;

  AnimationController? _popController;
  Animation<double>? _popScale;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncElapsedTimer();
  }

  @override
  void didUpdateWidget(covariant AgentDelegatedTaskRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldStatus = oldWidget.task['status'];
    final nextStatus = widget.task['status'];
    if (oldStatus == 'running' &&
        nextStatus == 'succeeded' &&
        !KbMotion.isReduced(context)) {
      _triggerCompletionPop();
    }
    if (oldStatus != nextStatus ||
        oldWidget.task['startedAt'] != widget.task['startedAt']) {
      _syncElapsedTimer();
    }
  }

  void _triggerCompletionPop() {
    final controller = _popController ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    _popScale ??= TweenSequence<double>(<TweenSequenceItem<double>>[
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: 0.55,
          end: 1.15,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 60,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: 1.15,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 40,
      ),
    ]).animate(controller);
    controller.forward(from: 0);
  }

  void _syncElapsedTimer() {
    final isRunning = widget.task['status'] == 'running';
    final allowAmbient = KbMotion.shouldAnimateAmbient(context);
    final startedAt = widget.task['startedAt'] is String
        ? DateTime.tryParse(widget.task['startedAt'] as String)
        : null;
    if (!isRunning || !allowAmbient || startedAt == null) {
      _elapsedTimer?.cancel();
      _elapsedTimer = null;
      if (!isRunning) _liveElapsedMs = null;
      return;
    }
    void update() {
      if (!mounted) return;
      final elapsed = DateTime.now().difference(startedAt).inMilliseconds;
      if (elapsed >= 0) {
        setState(() => _liveElapsedMs = elapsed);
      }
    }

    _elapsedTimer ??= Timer.periodic(
      const Duration(seconds: 1),
      (_) => update(),
    );
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    _popController?.dispose();
    super.dispose();
  }

  Widget _buildLeadingIcon(
    KbTokens kb,
    Object? status,
    Object? errorCode,
    Color tone,
  ) {
    Widget icon;
    switch (status) {
      case 'succeeded':
        icon = Icon(LucideIcons.check, size: 17, color: tone);
        if (_popScale case final scale?) {
          icon = ScaleTransition(scale: scale, child: icon);
        }
      case 'running':
        icon = KbSpinner(size: 17, color: tone);
      case 'failed':
        icon = Icon(
          errorCode == 'timeout' ? LucideIcons.clock : LucideIcons.circleAlert,
          size: 15,
          color: kb.danger,
        );
      case 'cancelled':
        icon = Icon(LucideIcons.ban, size: 15, color: kb.ink3);
      default:
        icon = Icon(LucideIcons.circleAlert, size: 15, color: kb.ink3);
    }
    return AnimatedContainer(
      duration: KbMotion.panelOf(context),
      alignment: Alignment.center,
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: status == 'running'
            ? kb.surface
            : Color.lerp(kb.surface, tone, .12),
        borderRadius: kb.borderRadiusRibbon,
        border: status == 'running'
            ? Border.all(color: tone.withValues(alpha: .28))
            : null,
      ),
      child: icon,
    );
  }

  @override
  Widget build(BuildContext context) {
    final kb = context.kb;
    final task = widget.task;
    final id = '${task['id'] ?? ''}';
    final status = task['status'];
    final errorCode = task['errorCode'];
    final isRunning = status == 'running';
    final isFailed = status == 'failed';
    final isCancelled = status == 'cancelled';
    final isInteractive = widget.onSelect != null;

    final title = agentDelegatedDisplayTitle(task);
    final metrics = agentDelegatedCardMetrics(
      task,
      liveElapsedMs: _liveElapsedMs,
      includeIterations: !widget.narrow,
    );

    final Widget? subline;
    if (isRunning) {
      subline = KbTextShimmer(
        text: agentDelegatedLiveActivity(task),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: kb.uiTextStyle(fontSize: 12, height: 1.35, color: kb.ink2),
      );
    } else if (isFailed) {
      subline = Text(
        agentDelegatedFailureReason(task),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: kb.uiTextStyle(fontSize: 12, height: 1.35, color: kb.danger),
      );
    } else if (isCancelled) {
      subline = Text(
        agentDelegatedCancelReason(task),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: kb.uiTextStyle(fontSize: 12, height: 1.35, color: kb.ink2),
      );
    } else {
      subline = null;
    }

    final showStop = isRunning && widget.onCancel != null;
    final showRetry = (isFailed || isCancelled) && widget.onRetry != null;
    final tone = isFailed
        ? kb.danger
        : isCancelled
        ? kb.ink2
        : switch (widget.lane % 3) {
            0 => kb.amber,
            1 => kb.success,
            _ => kb.codeKeyword,
          };
    final count = task['iterationCount'];
    final limit = task['maxIterations'];
    final lines = <String>[
      if (agentDelegatedSanitizeSnippet(task['goal']) case final goal?
          when goal != title)
        goal,
      ?agentDelegatedSanitizeSnippet(task['summary']),
      if (task['toolCallCount'] case final int calls when calls > 0)
        '工具调用 $calls 次',
    ];
    final mark = _buildLeadingIcon(kb, status, errorCode, tone);
    final controls = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        if (metrics.isNotEmpty)
          Text(
            metrics,
            style: kb.tabularTextStyle(fontSize: 12, color: kb.ink2),
          ),
        if (showStop)
          AgentDelegatedQuickAction(
            key: ValueKey('agent-delegated-stop-$id'),
            label: widget.cancelling ? '停止中' : '停止',
            foreground: kb.ink2,
            hoverForeground: kb.ink,
            background: kb.well,
            hoverBackground: kb.well,
            compact: widget.compact,
            busy: widget.cancelling,
            onTap: widget.cancelling ? null : widget.onCancel,
          )
        else if (showRetry)
          AgentDelegatedQuickAction(
            key: ValueKey('agent-delegated-retry-$id'),
            label: '重试',
            foreground: isFailed ? kb.danger : kb.ink2,
            hoverForeground: isFailed ? kb.danger : kb.ink,
            background: isFailed ? kb.dangerTint : kb.well,
            hoverBackground: kb.well,
            compact: widget.compact,
            onTap: widget.onRetry,
          ),
      ],
    );
    final hasMeter =
        count is int && count >= 0 && limit is int && limit > 0 && isRunning;
    final narrow =
        widget.narrow || MediaQuery.textScalerOf(context).scale(14) > 16;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (!widget.last)
          Positioned(
            left: 24,
            top: 50,
            bottom: -6,
            width: 2,
            child: ColoredBox(color: kb.hairline),
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              selected: widget.selected,
              button: isInteractive,
              label: agentDelegatedStatusMeta(task).label,
              child: Material(
                color: widget.selected ? kb.well : Colors.transparent,
                borderRadius: kb.borderRadiusTile,
                child: InkWell(
                  onTap: widget.onSelect,
                  borderRadius: kb.borderRadiusTile,
                  hoverColor: kb.well,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 12,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [
                        if (lines.isNotEmpty)
                          Tooltip(
                            message: _showLog ? '收起子任务摘要' : '展开子任务摘要',
                            child: Semantics(
                              expanded: _showLog,
                              button: true,
                              child: InkWell(
                                key: ValueKey('agent-lane-summary-$id'),
                                borderRadius: kb.borderRadiusRibbon,
                                onTap: () {
                                  const AgentTimelineRead().dispatch(context);
                                  setState(() => _showLog = !_showLog);
                                },
                                child: mark,
                              ),
                            ),
                          )
                        else
                          mark,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Tooltip(
                                      message: title,
                                      child: Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: kb.uiTextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w500,
                                          color: isCancelled ? kb.ink2 : kb.ink,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (!narrow) controls,
                                  if (isInteractive) ...[
                                    const SizedBox(width: 6),
                                    Icon(
                                      LucideIcons.chevronRight,
                                      size: 14,
                                      color: widget.selected ? tone : kb.ink2,
                                    ),
                                  ],
                                ],
                              ),
                              ?subline,
                              if (hasMeter)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: AgentIterationMeter(
                                    key: ValueKey('agent-lane-budget-$id'),
                                    count: count,
                                    limit: limit,
                                    color: tone,
                                  ),
                                ),
                              if (narrow) controls,
                              if (widget.cancelError)
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    '停止请求尚未确认，请稍后重试。',
                                    style: kb.uiTextStyle(
                                      fontSize: 12,
                                      color: kb.danger,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            KbAnimatedDisclosure(
              expanded: _showLog && lines.isNotEmpty,
              child: !_showLog
                  ? null
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(54, 0, 8, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          for (final line in lines)
                            Text(
                              line,
                              style: kb.uiTextStyle(
                                fontSize: 12.5,
                                height: 1.5,
                                color: kb.ink2,
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ],
    );
  }
}

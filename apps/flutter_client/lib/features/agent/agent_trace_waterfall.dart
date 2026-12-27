import 'dart:async';
import 'dart:math' as math;

// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_delegated_tasks.dart';
import 'agent_trace_builder.dart';
import 'agent_ui_kit.dart';
import 'agent_trace_waterfall_rows.dart';

export 'agent_trace_workspace_tab.dart' show AgentWorkspaceTrace;

/// Extended tick step ladder supporting short tool calls up to 10+ minute
/// multi-agent runs (Spec §6.3.1 #5).
const _traceTickSteps = <double>[0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600];

/// Computes aligned ruler tick values and domain ceiling for [maxSeconds].
/// Strictly guards against `0`, negative, or non-finite values.
({double domainMax, double step, List<double> ticks}) computeAgentTraceTicks(
  double maxSeconds,
) {
  final safeMax = (!maxSeconds.isFinite || maxSeconds <= 0) ? 1.0 : maxSeconds;
  var chosen = _traceTickSteps.last;
  for (final step in _traceTickSteps) {
    if ((safeMax / step).ceil() <= 5) {
      chosen = step;
      break;
    }
  }
  if ((safeMax / chosen).ceil() > 5) {
    chosen = (safeMax / 4.0).ceilToDouble();
  }
  final tickCount = math.max(1, (safeMax / chosen).ceil());
  final domainMax = tickCount * chosen;
  final ticks = <double>[for (var i = 0; i <= tickCount; i++) i * chosen];
  return (domainMax: domainMax, step: chosen, ticks: ticks);
}

/// Chronological, nested spans share one time axis. Lazy subagent details
/// load only when the reader opens that branch.
class AgentTraceWaterfall extends StatefulWidget {
  const AgentTraceWaterfall({
    super.key,
    required this.result,
    this.modelName,
    this.active = true,
    this.loadingSubagentIds = const <String>{},
    this.selectedSpanId,
    this.selectedDetail,
    this.onSelectSpan,
    this.onToggleSubagent,
  });

  final AgentTraceBuildResult result;
  final String? modelName;
  final bool active;
  final Set<String> loadingSubagentIds;
  final String? selectedSpanId;
  final Widget? selectedDetail;
  final ValueChanged<AgentTraceSpan>? onSelectSpan;
  final void Function(String id, bool open)? onToggleSubagent;

  @override
  State<AgentTraceWaterfall> createState() => _AgentTraceWaterfallState();
}

class _AgentTraceWaterfallState extends State<AgentTraceWaterfall> {
  final Set<String> _collapsedIds = <String>{};
  Timer? _clockTimer;
  double? _liveNowSeconds;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncClock();
  }

  @override
  void didUpdateWidget(covariant AgentTraceWaterfall oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.result.originMs != widget.result.originMs) {
      _liveNowSeconds = null;
    }
    if (oldWidget.active != widget.active ||
        oldWidget.result.hasRunning != widget.result.hasRunning ||
        oldWidget.result.originMs != widget.result.originMs) {
      _syncClock();
    }
  }

  void _syncClock() {
    final shouldTick =
        widget.active &&
        widget.result.hasRunning &&
        widget.result.originMs > 0 &&
        DaMotion.shouldAnimateAmbient(context);
    if (!shouldTick) {
      _clockTimer?.cancel();
      _clockTimer = null;
      return;
    }
    void tick() {
      if (!mounted) return;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final rel = math.max(0.1, (nowMs - widget.result.originMs) / 1000.0);
      setState(() => _liveNowSeconds = rel);
    }

    _clockTimer ??= Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => tick(),
    );
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  double _computeMaxEnd(List<AgentTraceSpan> spans) {
    var maxEnd = 0.0;
    void walk(AgentTraceSpan span) {
      final candidate =
          span.end ?? (span.isRunning ? _liveNowSeconds : null) ?? span.start;
      if (candidate.isFinite && candidate > maxEnd) {
        maxEnd = candidate;
      }
      for (final child in span.children) {
        walk(child);
      }
    }

    for (final span in spans) {
      walk(span);
    }
    return math.max(maxEnd, widget.result.activeSeconds ?? 0.0);
  }

  List<({AgentTraceSpan span, int depth})> _flattenVisible(
    List<AgentTraceSpan> roots,
  ) {
    final rows = <({AgentTraceSpan span, int depth})>[];
    void walk(AgentTraceSpan span, int depth) {
      rows.add((span: span, depth: depth));
      if (span.children.isEmpty) return;
      if (_collapsedIds.contains(span.id)) return;
      for (final child in span.children) {
        walk(child, depth + 1);
      }
    }

    for (final root in roots) {
      walk(root, 0);
    }
    return rows;
  }

  void _toggleExpand(AgentTraceSpan span) {
    final meta = span.meta;
    final open = !_isSpanExpanded(span);
    setState(() {
      if (open) {
        _collapsedIds.remove(span.id);
      } else {
        _collapsedIds.add(span.id);
      }
    });
    if (meta is AgentTraceSubagentMeta) {
      widget.onToggleSubagent?.call(meta.childId, open);
    }
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final result = widget.result;
    if (result.spans.isEmpty) {
      return const DaEmptyState(icon: LucideIcons.activity, title: '暂无执行轨迹');
    }

    final maxEnd = _computeMaxEnd(result.spans);
    final ruler = computeAgentTraceTicks(maxEnd);
    final rows = _flattenVisible(result.spans);
    final totalDurationLabel =
        !result.hasRunning && result.spans.every((span) => span.unmeasured)
        ? '–'
        : formatAgentTraceSpanDuration(result.hasRunning ? null : maxEnd);

    final summaryParts = [
      if (widget.modelName?.trim() case final String name when name.isNotEmpty)
        name,
      if (result.totalTokens case final tok? when tok > 0)
        '${agentDelegatedFormatCount(tok)} tokens',
    ];

    return Container(
      decoration: da.agentPanel(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            spacing: 12,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: da.well,
                  borderRadius: da.borderRadiusRibbon,
                ),
                child: Icon(LucideIcons.activity, size: 17, color: da.ink2),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '执行轨迹',
                      style: da.uiTextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (summaryParts.isNotEmpty)
                      Text(
                        summaryParts.join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: da.tabularTextStyle(
                          fontSize: 12.5,
                          color: da.ink2,
                        ),
                      ),
                  ],
                ),
              ),
              Text(
                '总耗时 $totalDurationLabel',
                style: da.tabularTextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: da.ink,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 12),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                AgentTraceLegendDot(
                  color: agentTraceColor(da, AgentTraceSpanKind.llm),
                  label: '模型请求 ${result.modelRequests}',
                ),
                AgentTraceLegendDot(
                  color: agentTraceColor(da, AgentTraceSpanKind.tool),
                  label: '工具调用 ${result.toolCalls}',
                ),
                AgentTraceLegendDot(
                  color: agentTraceColor(da, AgentTraceSpanKind.agent),
                  label: '子智能体 ${result.subagentCount}',
                ),
              ],
            ),
          ),
          Divider(height: 1, color: da.hairline),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : 420.0;
              final showTokens = width >= 390 && (result.totalTokens ?? 0) > 0;
              final labelWidth = (width * .46).clamp(76.0, 300.0);
              final metricWidth = showTokens ? 114.0 : 56.0;
              final now = result.hasRunning ? _liveNowSeconds : null;
              final axisStyle = da.uiTextStyle(fontSize: 12, color: da.ink2);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    height: 30,
                    child: Row(
                      children: <Widget>[
                        SizedBox(
                          width: labelWidth,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 26),
                            child: Text('步骤', style: axisStyle),
                          ),
                        ),
                        Expanded(
                          child: AgentTraceRulerHeader(
                            ticks: ruler.ticks,
                            domainMax: ruler.domainMax,
                          ),
                        ),
                        if (showTokens)
                          SizedBox(
                            width: 58,
                            child: Text(
                              'Tokens',
                              textAlign: TextAlign.right,
                              style: axisStyle,
                            ),
                          ),
                        SizedBox(
                          width: 56,
                          child: Text(
                            '耗时',
                            textAlign: TextAlign.right,
                            style: axisStyle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Stack(
                    children: <Widget>[
                      Positioned(
                        left: labelWidth,
                        right: metricWidth,
                        top: 0,
                        bottom: 0,
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: AgentTraceGridLinesPainter(
                              ticks: ruler.ticks,
                              domainMax: ruler.domainMax,
                              color: da.hairline.withValues(alpha: 0.7),
                            ),
                          ),
                        ),
                      ),
                      if (now != null)
                        Positioned(
                          left:
                              labelWidth +
                              math.max(0, width - labelWidth - metricWidth) *
                                  (now / ruler.domainMax).clamp(0.0, 1.0),
                          top: 0,
                          bottom: 0,
                          child: IgnorePointer(
                            child: Container(
                              width: 1,
                              color: da.accentFg.withValues(alpha: .75),
                            ),
                          ),
                        ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          for (final row in rows)
                            AgentTraceWaterfallRow(
                              key: ValueKey('agent-trace-row-${row.span.id}'),
                              span: row.span,
                              depth: row.depth,
                              labelWidth: labelWidth,
                              domainMax: ruler.domainMax,
                              liveNowSeconds: now,
                              showTokens: showTokens,
                              selected: widget.selectedSpanId == row.span.id,
                              expanded: _isSpanExpanded(row.span),
                              loadingChildren: _isSpanLoading(row.span),
                              onToggleExpand: row.span.expandable
                                  ? () => _toggleExpand(row.span)
                                  : null,
                              onTap: widget.onSelectSpan == null
                                  ? null
                                  : () => widget.onSelectSpan!(row.span),
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
          ?widget.selectedDetail,
        ],
      ),
    );
  }

  bool _isSpanExpanded(AgentTraceSpan span) {
    final meta = span.meta;
    if (meta is AgentTraceSubagentMeta && !meta.hasLoadedSteps) {
      return _isSpanLoading(span);
    }
    return !_collapsedIds.contains(span.id);
  }

  bool _isSpanLoading(AgentTraceSpan span) {
    final meta = span.meta;
    return meta is AgentTraceSubagentMeta &&
        widget.loadingSubagentIds.contains(meta.childId);
  }
}

import 'dart:math' as math;

// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_trace_builder.dart';
import 'agent_delegated_tasks_helpers.dart';

String formatAgentTraceTickLabel(double seconds) {
  if (seconds == 0) return '0s';
  if (seconds < 1) return '${seconds.toStringAsFixed(1)}s';
  if (seconds >= 60 && seconds % 60 == 0) {
    return '${(seconds / 60).round()}m';
  }
  return '${seconds.round()}s';
}

String formatAgentTraceSpanDuration(double? seconds) {
  if (seconds == null || !seconds.isFinite) return '运行中';
  if (seconds < 0.1) return '${(seconds * 1000).round()}ms';
  if (seconds < 600) return '${seconds.toStringAsFixed(1)}s';
  final total = seconds.round();
  final mins = total ~/ 60;
  final rem = total % 60;
  return rem == 0 ? '${mins}m' : '${mins}m ${rem}s';
}

class AgentTraceLegendDot extends StatelessWidget {
  const AgentTraceLegendDot({
    super.key,
    required this.color,
    required this.label,
  });

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: da.uiTextStyle(fontSize: 12, color: da.ink2)),
      ],
    );
  }
}

class AgentTraceRulerHeader extends StatelessWidget {
  const AgentTraceRulerHeader({
    super.key,
    required this.ticks,
    required this.domainMax,
  });

  final List<double> ticks;
  final double domainMax;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            for (var i = 0; i < ticks.length; i++)
              if (i == 0 || i == ticks.length - 1 || w / ticks.length >= 42)
                Positioned(
                  left: i == ticks.length - 1
                      ? null
                      : (domainMax > 0 ? (ticks[i] / domainMax) * w : 0.0),
                  right: i == ticks.length - 1 ? 0 : null,
                  top: 0,
                  bottom: 0,
                  child: Align(
                    alignment: i == ticks.length - 1
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Text(
                      formatAgentTraceTickLabel(ticks[i]),
                      style: da.tabularTextStyle(
                        fontSize: 10.5,
                        color: da.ink3,
                      ),
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }
}

class AgentTraceGridLinesPainter extends CustomPainter {
  const AgentTraceGridLinesPainter({
    required this.ticks,
    required this.domainMax,
    required this.color,
  });

  final List<double> ticks;
  final double domainMax;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (domainMax <= 0 || size.width <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 0.5;
    for (final tick in ticks) {
      final x = (tick / domainMax).clamp(0.0, 1.0) * size.width;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(covariant AgentTraceGridLinesPainter oldDelegate) =>
      oldDelegate.domainMax != domainMax ||
      oldDelegate.color != color ||
      oldDelegate.ticks.length != ticks.length;
}

Color agentTraceColor(DaTokens da, AgentTraceSpanKind kind) => switch (kind) {
  AgentTraceSpanKind.llm => da.amber,
  AgentTraceSpanKind.tool => da.success,
  AgentTraceSpanKind.agent => da.ink2,
};

class AgentTraceWaterfallRow extends StatelessWidget {
  const AgentTraceWaterfallRow({
    super.key,
    required this.span,
    required this.depth,
    required this.labelWidth,
    required this.domainMax,
    required this.liveNowSeconds,
    required this.selected,
    required this.expanded,
    required this.loadingChildren,
    required this.onTap,
    required this.showTokens,
    this.onToggleExpand,
  });

  final AgentTraceSpan span;
  final int depth;
  final double labelWidth;
  final double domainMax;
  final double? liveNowSeconds;
  final bool selected;
  final bool expanded;
  final bool loadingChildren;
  final bool showTokens;
  final VoidCallback? onTap;
  final VoidCallback? onToggleExpand;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final duration = span.isRunning && liveNowSeconds != null
        ? math.max(0.0, liveNowSeconds! - span.start)
        : span.durationSeconds;
    final durationText = span.isTimeout
        ? '超时'
        : span.unmeasured
        ? '–'
        : formatAgentTraceSpanDuration(duration);
    final color = span.isTimeout
        ? da.warning
        : span.error
        ? da.danger
        : span.cancelled
        ? da.ink3
        : agentTraceColor(da, span.kind);
    final label =
        span.tooltip ??
        [
          span.name,
          ?span.subtitle,
          if (span.cancelled)
            '已取消'
          else if (span.error && !span.isTimeout)
            '异常',
          if (span.tokens case final n?) '$n tokens',
          durationText,
        ].join(' · ');
    final indent = math.min(depth * 16.0, labelWidth * .24);

    return Semantics(
      selected: selected,
      button: onTap != null,
      child: Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 350),
        child: Material(
          color: selected ? da.well : Colors.transparent,
          borderRadius: da.borderRadiusRibbon,
          child: InkWell(
            onTap: onTap,
            borderRadius: da.borderRadiusRibbon,
            hoverColor: da.hover,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Row(
                children: [
                  SizedBox(
                    width: labelWidth,
                    child: Padding(
                      padding: EdgeInsets.only(left: indent, right: 6),
                      child: Row(
                        children: [
                          if (span.expandable)
                            Semantics(
                              expanded: expanded,
                              button: true,
                              label: span.name,
                              child: InkWell(
                                key: ValueKey('agent-trace-expand-${span.id}'),
                                borderRadius: da.borderRadiusRibbon,
                                onTap: loadingChildren ? null : onToggleExpand,
                                child: SizedBox(
                                  width: 26,
                                  height: 32,
                                  child: Center(
                                    child: loadingChildren
                                        ? DaSpinner(size: 12, color: da.ink2)
                                        : AnimatedRotation(
                                            turns: expanded ? .25 : 0,
                                            duration: DaMotion.viewOf(context),
                                            curve: DaMotion.curve,
                                            child: Icon(
                                              LucideIcons.chevronRight,
                                              size: 14,
                                              color: da.ink2,
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                            )
                          else
                            SizedBox(
                              width: 26,
                              child: Icon(
                                span.error
                                    ? LucideIcons.circleAlert
                                    : switch (span.kind) {
                                        AgentTraceSpanKind.llm =>
                                          LucideIcons.sparkles,
                                        AgentTraceSpanKind.tool =>
                                          LucideIcons.wrench,
                                        AgentTraceSpanKind.agent =>
                                          LucideIcons.bot,
                                      },
                                size: 14,
                                color: color,
                              ),
                            ),
                          Expanded(
                            child: Text(
                              span.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: da.uiTextStyle(
                                fontSize: 13,
                                fontWeight: depth == 0 || selected
                                    ? FontWeight.w500
                                    : FontWeight.w400,
                                color: span.error
                                    ? color
                                    : span.cancelled
                                    ? da.ink2
                                    : da.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: AgentTraceBar(
                      span: span,
                      color: color,
                      domainMax: domainMax,
                      now: liveNowSeconds,
                    ),
                  ),
                  if (showTokens)
                    SizedBox(
                      width: 58,
                      child: Text(
                        span.tokens == null
                            ? '–'
                            : agentDelegatedFormatCount(span.tokens!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: da.tabularTextStyle(
                          fontSize: 12,
                          color: da.ink2,
                        ),
                      ),
                    ),
                  SizedBox(
                    width: 56,
                    child: Text(
                      durationText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: da.tabularTextStyle(
                        fontSize: 12,
                        color: span.error ? color : da.ink2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AgentTraceBar extends StatelessWidget {
  const AgentTraceBar({
    super.key,
    required this.span,
    required this.color,
    required this.domainMax,
    this.now,
  });
  final AgentTraceSpan span;
  final Color color;
  final double domainMax;
  final double? now;

  @override
  Widget build(BuildContext context) {
    if (span.unmeasured) return const SizedBox.shrink();
    final end = span.end ?? now ?? span.start;
    final bracket = span.kind == AgentTraceSpanKind.agent && !span.error;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width < 4 || domainMax <= 0) return const SizedBox.shrink();
        final left = (width * span.start / domainMax).clamp(0.0, width - 4);
        final right = (width * end / domainMax).clamp(left + 4, width);
        return SizedBox(
          height: 20,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Positioned(
                left: left,
                width: right - left,
                child: Container(
                  height: bracket ? 2 : 10,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: span.isRunning ? .66 : 1),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              if (bracket)
                Positioned(
                  left: left,
                  child: Container(width: 2, height: 8, color: color),
                ),
              if (bracket || span.isRunning)
                Positioned(
                  left: right - 2,
                  child: Container(
                    width: 2,
                    height: bracket ? 8 : 14,
                    color: color,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

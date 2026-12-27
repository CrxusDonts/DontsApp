import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../ui/core/ui_core.dart';
import 'agent_context_meter_metrics.dart';

typedef _Part = ({String id, String label, int count, Color color});

/// 总占用来自服务端。各分项是估计值，按占比分配已用区间，未上报的部分留作灰色。
class AgentContextDistribution extends StatefulWidget {
  const AgentContextDistribution({
    super.key,
    required this.breakdown,
    required this.usedTokens,
    required this.historyTurns,
    required this.pct,
    required this.subtitle,
  });

  final Map<String, dynamic>? breakdown;
  final int usedTokens;
  final int historyTurns;
  final double pct;
  final Widget? subtitle;

  @override
  State<AgentContextDistribution> createState() =>
      _AgentContextDistributionState();
}

class _AgentContextDistributionState extends State<AgentContextDistribution> {
  String? _hover;
  String? _pinned;

  List<_Part> _parts(DaTokens da) {
    final data = widget.breakdown;
    if (data == null) return const [];
    final items = <_Part>[];
    void add(String id, String label, Color color, {bool always = false}) {
      final count = math.max(0, readAgentContextInt(data, id));
      if (count > 0 || always) {
        items.add((id: id, label: label, count: count, color: color));
      }
    }

    add('systemAndTools', '系统与工具', da.accentFg, always: true);
    add('compactionSummary', '压缩摘要', da.codeKeyword);
    add(
      'history',
      '对话历史 (${widget.historyTurns} 轮)',
      da.codeFunction,
      always: true,
    );
    add('workingSet', '工作集', da.codeProperty);
    add('currentTask', '当前任务', da.success);
    return items;
  }

  void _toggle(String id) =>
      setState(() => _pinned = _pinned == id ? null : id);

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final items = _parts(da);
    final sum = items.fold(0, (total, item) => total + item.count);
    final limit = math.max(sum, widget.usedTokens);
    final selected = _hover ?? _pinned;
    final showHighlight = items.any((item) => item.id == selected);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: da.borderRadiusTrack,
          child: Container(
            key: const ValueKey('agent-context-bar'),
            height: 8,
            color: da.control,
            alignment: Alignment.centerLeft,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: widget.pct),
              duration: DaMotion.resolve(context, DaMotion.fluidDuration),
              curve: DaMotion.fluidCurve,
              builder: (context, pct, child) =>
                  FractionallySizedBox(widthFactor: pct, child: child),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final part in items)
                    if (part.count > 0)
                      Expanded(
                        flex: part.count,
                        child: Tooltip(
                          message: '${part.label} · ${part.count} tokens',
                          child: MouseRegion(
                            onEnter: (_) => setState(() => _hover = part.id),
                            onExit: (_) => setState(() => _hover = null),
                            child: GestureDetector(
                              onTap: () => _toggle(part.id),
                              child: DaAnimatedSurface(
                                key: ValueKey(
                                  'agent-context-segment-${part.id}',
                                ),
                                duration: DaMotion.fadeFastOf(context),
                                curve: DaMotion.tactileCurve,
                                margin: const EdgeInsets.only(right: 1),
                                color: !showHighlight || selected == part.id
                                    ? part.color
                                    : part.color.withValues(alpha: .25),
                              ),
                            ),
                          ),
                        ),
                      ),
                  if (limit > sum)
                    Expanded(
                      flex: limit - sum,
                      child: ColoredBox(
                        color: sum == 0
                            ? agentContextMeterColor(da, widget.pct)
                            : da.ink2,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (widget.subtitle != null) ...[
          const SizedBox(height: 8),
          widget.subtitle!,
        ],
        if (items.isNotEmpty) const SizedBox(height: 8),
        for (final part in items)
          Semantics(
            button: true,
            selected: _pinned == part.id,
            child: InkWell(
              key: ValueKey('agent-context-kind-${part.id}'),
              onTap: () => _toggle(part.id),
              onHover: (hover) =>
                  setState(() => _hover = hover ? part.id : null),
              borderRadius: da.borderRadiusRibbon,
              child: DaAnimatedSurface(
                duration: DaMotion.fadeFastOf(context),
                curve: DaMotion.tactileCurve,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                decoration: BoxDecoration(
                  borderRadius: da.borderRadiusRibbon,
                  color: part.id == selected ? da.well : Colors.transparent,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: part.color,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        part.label,
                        textAlign: TextAlign.start,
                        style: da.uiTextStyle(fontSize: 12, color: da.ink2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_pinned == part.id && widget.usedTokens > 0)
                      DaRollingNumber(
                        value:
                            '${(100 * part.count / limit).toStringAsFixed(1)}%  ',
                        style: da.tabularTextStyle(
                          fontSize: 11,
                          color: da.ink2,
                        ),
                      ),
                    DaRollingNumber(
                      value: formatAgentTokens(part.count),
                      textAlign: TextAlign.end,
                      style: da.tabularTextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

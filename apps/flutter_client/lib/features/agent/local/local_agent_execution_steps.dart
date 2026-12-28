// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../app/responsive_layout.dart';
import '../../../ui/core/ui_core.dart';
import '../agent_execution_rail.dart';
import '../agent_execution_tool_meta.dart';
import '../agent_timeline_read.dart';
import '../agent_ui_kit.dart';
import 'local_agent_report.dart';

const _localBatchableReads = <String>{
  'list_files',
  'search_files',
  'read_file',
};

sealed class LocalRailEntry {
  const LocalRailEntry();
}

final class LocalSingleStep extends LocalRailEntry {
  const LocalSingleStep(this.result);
  final LocalToolResult result;
}

final class LocalBatchSteps extends LocalRailEntry {
  const LocalBatchSteps(this.tool, this.items);
  final String tool;
  final List<LocalToolResult> items;

  int? get totalDurationMs {
    var total = 0;
    var hasAny = false;
    for (final item in items) {
      if (item.durationMs case final int ms when ms >= 0) {
        total += ms;
        hasAny = true;
      }
    }
    return hasAny ? total : null;
  }
}

bool _isBatchable(LocalToolResult item) =>
    item.outcome == LocalToolOutcome.completed &&
    _localBatchableReads.contains(item.tool);

List<LocalRailEntry> groupLocalSteps(List<LocalToolResult> items) {
  final result = <LocalRailEntry>[];
  var i = 0;
  while (i < items.length) {
    final current = items[i];
    if (!_isBatchable(current)) {
      result.add(LocalSingleStep(current));
      i++;
      continue;
    }
    var end = i + 1;
    while (end < items.length &&
        _isBatchable(items[end]) &&
        items[end].tool == current.tool) {
      end++;
    }
    if (end - i >= 2) {
      result.add(LocalBatchSteps(current.tool, items.sublist(i, end)));
    } else {
      result.add(LocalSingleStep(current));
    }
    i = end;
  }
  return result;
}

String _markerStatus(LocalToolOutcome outcome) => switch (outcome) {
  LocalToolOutcome.running => 'running',
  LocalToolOutcome.completed || LocalToolOutcome.success => 'completed',
  LocalToolOutcome.failed ||
  LocalToolOutcome.denied ||
  LocalToolOutcome.expired => 'failed',
  LocalToolOutcome.awaiting || LocalToolOutcome.unknown => 'waiting_confirmation',
};

bool _isFailed(LocalToolOutcome outcome) =>
    outcome == LocalToolOutcome.failed ||
    outcome == LocalToolOutcome.denied ||
    outcome == LocalToolOutcome.expired;

class LocalStepRow extends StatelessWidget {
  const LocalStepRow({
    super.key,
    required this.result,
    required this.isLast,
    this.nested = false,
  });

  final LocalToolResult result;
  final bool isLast;
  final bool nested;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final compact = isCompactViewport(context);
    final running = result.outcome == LocalToolOutcome.running;
    final failed = _isFailed(result.outcome);
    final statusCode = _markerStatus(result.outcome);
    final isCompaction = result.tool == 'context_compaction';
    final label = isCompaction
        ? (running ? '正在自动压缩上下文…' : '已自动压缩较早上下文')
        : (result.shellAccess.label ?? localToolLabel(result.tool));
    final path =
        result.path != null && result.path!.isNotEmpty && result.path != '.'
        ? result.path!
        : null;
    final subtitleParts = <String>[
      ?path,
      ?result.diagnostic,
      if (!running &&
          result.outcome != LocalToolOutcome.completed &&
          result.outcome != LocalToolOutcome.success)
        result.outcome.label,
    ];
    final subtitle = subtitleParts.join(' · ');
    final primaryText = nested && subtitle.isNotEmpty ? subtitle : label;

    final rowContent = Container(
      constraints: BoxConstraints(minHeight: compact ? 38 : 30),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
      alignment: Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: DaTextShimmer(
                  text: primaryText,
                  active: running,
                  style: da.uiTextStyle(
                    fontSize: nested ? 13 : 13.5,
                    height: 1.4,
                    color: failed
                        ? da.danger
                        : running
                        ? da.ink2
                        : da.ink,
                  ),
                ),
              ),
              if (result.durationMs case final int ms when ms >= 0 && !running)
                Text(
                  agentStepDuration(ms),
                  style: da.tabularTextStyle(fontSize: 12, color: da.ink2),
                ),
            ],
          ),
          if (!nested && subtitle.isNotEmpty)
            Tooltip(
              message: subtitle,
              child: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: da.uiTextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: failed ? da.danger : da.ink2,
                ),
              ),
            ),
        ],
      ),
    );

    if (nested) return rowContent;

    return AgentExecutionRailFrame(
      marker: buildAgentToolStatusMarker(da, statusCode, failed: failed),
      completed: statusCode == 'completed',
      isLast: isLast,
      child: rowContent,
    );
  }
}

class LocalBatchRow extends StatefulWidget {
  const LocalBatchRow({super.key, required this.batch, required this.isLast});

  final LocalBatchSteps batch;
  final bool isLast;

  @override
  State<LocalBatchRow> createState() => _LocalBatchRowState();
}

class _LocalBatchRowState extends State<LocalBatchRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final compact = isCompactViewport(context);
    final batch = widget.batch;
    final label = '${localToolLabel(batch.tool)} · ${batch.items.length} 次';
    final totalMs = batch.totalDurationMs;

    return AgentExecutionRailFrame(
      marker: buildAgentToolStatusMarker(da, 'completed', failed: false),
      completed: true,
      isLast: widget.isLast,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _open,
            label: '$label · 已完成',
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () {
                const AgentTimelineRead().dispatch(context);
                setState(() => _open = !_open);
              },
              child: Container(
                constraints: BoxConstraints(minHeight: compact ? 42 : 30),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                alignment: Alignment.centerLeft,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: da.uiTextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: da.fg,
                        ),
                      ),
                    ),
                    if (totalMs != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        agentStepDuration(totalMs),
                        style: da.tabularTextStyle(
                          fontSize: 11.5,
                          color: da.fgFaint,
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    DaDisclosureChevron(
                      expanded: _open,
                      size: 13,
                      color: da.fgFaint,
                    ),
                  ],
                ),
              ),
            ),
          ),
          DaAnimatedDisclosure(
            expanded: _open,
            child: _open
                ? Container(
                    margin: const EdgeInsets.only(left: 6, top: 2, bottom: 6),
                    padding: const EdgeInsets.only(left: 10),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(color: da.hairline, width: 0.5),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final item in batch.items)
                          LocalStepRow(
                            result: item,
                            isLast: false,
                            nested: true,
                          ),
                      ],
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

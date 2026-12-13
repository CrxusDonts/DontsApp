// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../data/api_client.dart';
import '../../ui/core/ui_core.dart';
import 'agent_compaction_status.dart';
import 'agent_execution_rail.dart';
import 'agent_execution_tool_meta.dart';
import 'agent_timeline_read.dart';
import 'agent_ui_kit.dart';

class AgentExecutionStep extends StatefulWidget {
  const AgentExecutionStep({
    super.key,
    required this.api,
    required this.item,
    required this.taskId,
    required this.historyVersion,
    required this.onOpenFile,
    this.isLast = true,
    this.nested = false,
    this.nestedIndex,
  });

  final ApiClient api;
  final Map<String, dynamic> item;
  final String taskId;
  final int historyVersion;
  final ValueChanged<String> onOpenFile;
  final bool isLast;
  final bool nested;
  final int? nestedIndex;

  @override
  State<AgentExecutionStep> createState() => _AgentExecutionStepState();
}

class _AgentExecutionStepState extends State<AgentExecutionStep> {
  late bool _open = agentExecutionItemFailed(widget.item);

  @override
  void didUpdateWidget(AgentExecutionStep oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!agentExecutionItemFailed(oldWidget.item) &&
        agentExecutionItemFailed(widget.item)) {
      _open = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final compact = isCompactViewport(context);
    final item = widget.item;
    final tool = item['kind'] == 'tool';
    final compaction = isAgentCompactionExecutionItem(item);
    final status = item['status'];
    final path = tool ? agentExecutionFilePath(item) : null;
    final preview = item['preview'] as String? ?? '';
    final cleanPreview = cleanAgentExecutionPreview(preview);
    final result = item['outputPreview'] as String? ?? '';
    final error = item['errorCode'] as String?;

    void toggle() {
      const AgentTimelineRead().dispatch(context);
      setState(() => _open = !_open);
    }

    final detailKey = ValueKey((
      item['id'],
      item['revision'],
      widget.historyVersion,
    ));

    if (!tool && !compaction) {
      return AgentExecutionRailFrame(
        marker: Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(shape: BoxShape.circle, color: da.fgFaint),
        ),

        isLast: widget.isLast,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (_open)
                AgentExecutionDetailLoader(
                  key: detailKey,
                  api: widget.api,
                  taskId: widget.taskId,
                  item: item,
                  onOpenFile: widget.onOpenFile,
                )
              else
                Text(
                  preview,
                  style: da.uiTextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: da.fgMuted,
                  ),
                ),
              if (preview.length >= 500)
                TextButton(
                  onPressed: toggle,
                  child: Text(_open ? '收起说明' : '展开说明'),
                ),
            ],
          ),
        ),
      );
    }

    final failed = agentExecutionItemFailed(item);
    final running = status == 'running';
    final humanLabel = compaction
        ? (running ? '正在自动压缩上下文…' : '已自动压缩较早上下文')
        : agentExecutionItemLabel(item);
    final resultLine = status == 'completed'
        ? cleanAgentExecutionPreview(result)
        : '';
    final subtitle = resultLine.isNotEmpty ? resultLine : cleanPreview;
    final canToggle = !compaction || !running;
    final nestedPrimary = cleanPreview.isNotEmpty
        ? cleanPreview
        : widget.nestedIndex != null
        ? '$humanLabel #${widget.nestedIndex! + 1}'
        : humanLabel;

    final rowContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          button: canToggle,
          expanded: canToggle ? _open : null,
          label: [
            humanLabel,
            agentExecutionStatusLabel(status),
            ?path,
          ].join(' · '),
          child: InkWell(
            key: ValueKey(
              compaction
                  ? 'agent-compaction-trigger-${item['id']}'
                  : 'agent-tool-trigger-${item['id']}',
            ),
            borderRadius: da.borderRadiusRibbon,
            onTap: canToggle ? toggle : null,
            child: Container(
              constraints: BoxConstraints(minHeight: compact ? 44 : 32),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: DaTextShimmer(
                          text: widget.nested ? nestedPrimary : humanLabel,
                          active: running,
                          style: da.uiTextStyle(
                            fontSize: widget.nested ? 13 : 14,
                            height: 1.42,
                            color: failed
                                ? da.danger
                                : running
                                ? da.ink2
                                : da.ink,
                          ),
                        ),
                      ),
                      if (item['durationMillis'] case final int ms
                          when ms >= 0 && !running)
                        Text(
                          agentStepDuration(ms),
                          style: da.tabularTextStyle(
                            fontSize: 12,
                            color: da.ink2,
                          ),
                        ),
                      if (canToggle)
                        AnimatedRotation(
                          turns: _open ? .25 : 0,
                          duration: DaMotion.viewOf(context),
                          curve: DaMotion.easeOut,
                          child: Icon(
                            LucideIcons.chevronRight,
                            size: 13,
                            color: da.ink2,
                          ),
                        ),
                    ],
                  ),
                  if (subtitle.isNotEmpty && !widget.nested)
                    Tooltip(
                      message: subtitle,
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: da.uiTextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: da.ink2,
                        ),
                      ),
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
                  margin: const EdgeInsets.only(top: 4, bottom: 6),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: da.surface,
                    borderRadius: da.borderRadiusTile,
                    border: Border.all(
                      color: failed
                          ? da.danger.withValues(alpha: .35)
                          : da.rimFlat,
                      width: 0.5,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (path != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => widget.onOpenFile(path),
                            child: Text(
                              path,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      AgentExecutionDetailLoader(
                        key: detailKey,
                        api: widget.api,
                        taskId: widget.taskId,
                        item: item,
                        onOpenFile: widget.onOpenFile,
                        fallbackError: failed
                            ? [
                                if (result.isNotEmpty) result,
                                ?error,
                              ].join(' · ')
                            : null,
                      ),
                    ],
                  ),
                )
              : null,
        ),
      ],
    );

    if (widget.nested) return rowContent;

    return AgentExecutionRailFrame(
      marker: buildAgentToolStatusMarker(da, status, failed: failed),
      completed: status == 'completed',

      isLast: widget.isLast,
      child: rowContent,
    );
  }
}

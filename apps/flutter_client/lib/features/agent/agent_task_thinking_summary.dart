// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import 'agent_ui_kit.dart';
import 'agent_timeline_read.dart';

class AgentTaskThinkingSummary extends StatefulWidget {
  const AgentTaskThinkingSummary({
    super.key,
    required this.summary,
    required this.streaming,
  });

  final String summary;
  final bool streaming;

  @override
  State<AgentTaskThinkingSummary> createState() =>
      _AgentTaskThinkingSummaryState();
}

class _AgentTaskThinkingSummaryState extends State<AgentTaskThinkingSummary> {
  bool? _manualExpansion;
  bool _fullExpanded = false;

  @override
  void didUpdateWidget(covariant AgentTaskThinkingSummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.streaming != oldWidget.streaming) {
      _manualExpansion = null;
      _fullExpanded = false;
    }
  }

  void _openFullThinkingSheet(BuildContext context, String summary) {
    showAgentAdaptiveSheet<void>(
      context: context,
      title: '模型思考摘要',
      maxDialogWidth: 600,
      maxDialogHeight: 580,
      scrollable: true,
      headerTrailing: ShadButton.ghost(
        size: ShadButtonSize.sm,
        onPressed: () async {
          try {
            await Clipboard.setData(ClipboardData(text: summary));
            if (context.mounted) showDaToast(context, '已复制思考摘要');
          } on PlatformException {
            if (context.mounted) {
              showDaToast(context, '无法复制内容。', tone: DaStatusTone.warning);
            }
          }
        },
        leading: const Icon(LucideIcons.copy, size: 13),
        child: const Text('复制'),
      ),
      builder: (modalContext) {
        final da = modalContext.da;
        return SelectionArea(
          child: Text(
            summary,
            style: da.uiTextStyle(fontSize: 13, height: 1.65, color: da.fg),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final compact = isCompactViewport(context);
    final streaming = widget.streaming;
    final summary = widget.summary;
    final open = _manualExpansion ?? streaming;
    final showFadedPreview = streaming && !_fullExpanded;
    final isLongSummary =
        summary.length > 600 || '\n'.allMatches(summary).length >= 10;

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            expanded: open,
            child: InkWell(
              borderRadius: da.borderRadiusMenuItem,
              onTap: () {
                const AgentTimelineRead().dispatch(context);
                _manualExpansion = !open;
                setState(() {});
              },
              child: Container(
                constraints: BoxConstraints(minHeight: compact ? 44 : 0),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      LucideIcons.brainCircuit,
                      size: 13,
                      color: streaming ? da.amber : da.ink2,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        streaming ? '正在思考…' : '模型思考摘要',
                        style: da.uiTextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: da.fgMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: open ? 0.25 : 0,
                      duration: DaMotion.viewOf(context),
                      curve: DaMotion.easeOut,
                      child: Icon(
                        LucideIcons.chevronRight,
                        size: 12,
                        color: da.fgFaint,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          DaAnimatedDisclosure(
            expanded: open,
            child: open
                ? Padding(
                    padding: const EdgeInsets.only(top: 2, left: 28),
                    child: showFadedPreview
                        ? GestureDetector(
                            onTap: () {
                              _fullExpanded = true;
                              setState(() {});
                            },
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: ShaderMask(
                                shaderCallback: (bounds) =>
                                    const LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      stops: <double>[0.0, 0.62, 1.0],
                                      // Pure alpha mask for BlendMode.dstIn fade preview.
                                      colors: <Color>[
                                        Color.fromRGBO(255, 255, 255, 1.0),
                                        Color.fromRGBO(255, 255, 255, 1.0),
                                        Color.fromRGBO(255, 255, 255, 0.16),
                                      ],
                                    ).createShader(bounds),
                                blendMode: BlendMode.dstIn,
                                child: Text(
                                  summary,
                                  maxLines: 3,
                                  overflow: TextOverflow.fade,
                                  style: da.uiTextStyle(
                                    fontSize: 13,
                                    height: 1.55,
                                    color: da.fgMuted,
                                  ),
                                ),
                              ),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  summary,
                                  maxLines: isLongSummary ? 10 : null,
                                  overflow: isLongSummary
                                      ? TextOverflow.ellipsis
                                      : null,
                                  style: da.uiTextStyle(
                                    fontSize: 13,
                                    height: 1.55,
                                    color: da.fgMuted,
                                  ),
                                ),
                              ),
                              if (isLongSummary)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: ShadButton.ghost(
                                    size: ShadButtonSize.sm,
                                    onPressed: () => _openFullThinkingSheet(
                                      context,
                                      summary,
                                    ),
                                    child: const Text('查看完整思考摘要'),
                                  ),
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

class AgentTaskRunPlan extends StatelessWidget {
  const AgentTaskRunPlan({super.key, required this.plan});

  final String plan;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: AgentSoftPanel(
        child: ExpansionTile(
          dense: true,
          onExpansionChanged: (_) =>
              const AgentTimelineRead().dispatch(context),
          shape: const Border(),
          collapsedShape: const Border(),
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          leading: Icon(LucideIcons.listChecks, size: 18, color: da.amber),
          title: Text(
            '执行计划',
            style: da.uiTextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: da.ink,
            ),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [AgentMarkdownView(data: plan, compact: true)],
        ),
      ),
    );
  }
}

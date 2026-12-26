// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_context_meter_metrics.dart';
import 'agent_context_distribution.dart';
import 'agent_context_meter_sections.dart';
import 'agent_protocol.dart';

class AgentContextMeterPanel extends StatelessWidget {
  const AgentContextMeterPanel({
    super.key,
    required this.stateListenable,
    required this.onClose,
  });

  final ValueNotifier<AgentContextMeterLiveState> stateListenable;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return DefaultTextStyle.merge(
      textAlign: TextAlign.start,
      child: ValueListenableBuilder<AgentContextMeterLiveState>(
        valueListenable: stateListenable,
        builder: (context, live, _) {
          final snapshot = live.snapshot;
          final usage = snapshot?.contextUsage;
          final pct = computeAgentContextPct(usage);
          final usedTokens = readAgentContextInt(usage, 'usedTokens');
          final meterMaxTokens = readAgentContextInt(usage, 'meterMaxTokens');
          final hardWindowTokens = readAgentContextInt(
            usage,
            'hardWindowTokens',
          );
          final triggerTokens = readAgentContextInt(usage, 'triggerTokens');
          final windowSource = usage?['windowSource'] as String?;
          final estimationMode = usage?['estimationMode'] as String?;
          final modelName = daNonEmptyString(usage?['modelName']);
          final historyTurns = readAgentContextInt(usage, 'historyTurns');
          final historyOmitted = readAgentContextInt(usage, 'historyOmitted');
          final breakdown = usage != null && usage['breakdown'] is Map
              ? agentMap(usage['breakdown'])
              : null;
          final lastCompaction = usage != null && usage['lastCompaction'] is Map
              ? agentMap(usage['lastCompaction'])
              : null;
          final promptCache = snapshot?.promptCache;

          final eligibility = resolveAgentCompactionEligibility(
            snapshot,
            compacting: live.compacting,
            autoCompacting: live.autoCompacting,
            switching: live.switching,
            hasPendingSubmission: live.hasPendingSubmission,
            hasHandler: live.onPrefillCompact != null,
          );

          final tasks = snapshot?.tasks ?? const <Map<String, dynamic>>[];
          var modelRequests = 0;
          var toolCalls = 0;
          var activeMillis = 0;
          for (final task in tasks) {
            if (task['modelRequests'] case final num count) {
              modelRequests += count.toInt();
            } else if (agentMap(task['executionUsage'])['modelAttempts']
                case final num attempts) {
              modelRequests += attempts.toInt();
            }
            if (task['toolCalls'] case final num count) {
              toolCalls += count.toInt();
            }
            if (task['activeMillis'] case final num ms) {
              activeMillis += ms.toInt();
            }
          }

          final String? windowSubtitle = usage == null
              ? null
              : triggerTokens > 0
              ? (windowSource == 'configured'
                    ? '已配窗口 · 约 ${formatAgentTokens(triggerTokens)} 自动压缩'
                    : hardWindowTokens > 0
                    ? '模型窗口 ${formatAgentTokens(hardWindowTokens)} · 约 ${formatAgentTokens(triggerTokens)} 自动压缩'
                    : '约 ${formatAgentTokens(triggerTokens)} 自动压缩')
              : hardWindowTokens > 0
              ? (windowSource == 'configured'
                    ? '已配窗口 ${formatAgentTokens(hardWindowTokens)}'
                    : '模型窗口 ${formatAgentTokens(hardWindowTokens)}')
              : null;

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    '上下文窗口',
                    textAlign: TextAlign.start,
                    style: da.uiTextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: da.fg,
                    ),
                  ),
                  if (usage != null) ...<Widget>[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: da.subtle,
                        borderRadius: da.borderRadiusRibbon,
                      ),
                      child: Text(
                        estimationMode == 'exact' ? '实测' : '估算',
                        textAlign: TextAlign.start,
                        style: da.uiTextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: da.fgMuted,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  Text(
                    usage != null && meterMaxTokens > 0
                        ? '${formatAgentTokens(usedTokens)} / ${formatAgentTokens(meterMaxTokens)}'
                        : '0%',
                    textAlign: TextAlign.end,
                    style: da
                        .monoTextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: da.fgMuted,
                        )
                        .copyWith(
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              AgentContextDistribution(
                pct: pct,
                usedTokens: usedTokens,
                breakdown: breakdown,
                historyTurns: historyTurns,
                subtitle: windowSubtitle == null
                    ? null
                    : Text(
                        modelName != null
                            ? '$windowSubtitle · $modelName'
                            : windowSubtitle,
                        key: const ValueKey('agent-context-window-subtitle'),
                        textAlign: TextAlign.start,
                        style: da.uiTextStyle(
                          fontSize: 11.5,
                          height: 1.4,
                          color: da.ink2,
                        ),
                      ),
              ),
              if (promptCache != null) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Divider(
                    height: 0.5,
                    thickness: 0.5,
                    color: da.hairline,
                  ),
                ),
                AgentPromptCacheSection(cache: promptCache),
              ],
              if (historyOmitted > 0) ...<Widget>[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: da.warningTint,
                    borderRadius: da.borderRadiusRibbon,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 1.5),
                        child: Icon(
                          LucideIcons.triangleAlert,
                          size: 12.5,
                          color: da.warning,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '已有 $historyOmitted 轮较早对话超出原文窗口，建议压缩保留要点',
                          textAlign: TextAlign.start,
                          style: da.uiTextStyle(
                            fontSize: 11.5,
                            height: 1.45,
                            color: da.fg,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (lastCompaction != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  '上次压缩：涵盖 ${readAgentContextInt(lastCompaction, 'compactedTurns')} 轮 · 释放约 ${formatAgentTokens(readAgentContextInt(lastCompaction, 'savedTokensEstimate'))} tokens',
                  textAlign: TextAlign.start,
                  style: da.uiTextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: da.ink2,
                  ),
                ),
              ],
              if (tasks.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Divider(
                    height: 0.5,
                    thickness: 0.5,
                    color: da.hairline,
                  ),
                ),
                Text(
                  '模型请求 $modelRequests 次 · 工具调用 $toolCalls 次 · 用时 ${formatAgentSessionDuration(activeMillis)} · ${tasks.length} 个任务',
                  key: const ValueKey('agent-session-usage-footer'),
                  textAlign: TextAlign.start,
                  style: da
                      .uiTextStyle(fontSize: 11, height: 1.45, color: da.ink3)
                      .copyWith(
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                ),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Divider(height: 0.5, thickness: 0.5, color: da.hairline),
              ),
              if (live.autoCompacting || live.compacting)
                Row(
                  key: const ValueKey('agent-context-meter-compacting-status'),
                  children: <Widget>[
                    DaSpinner(
                      color: live.autoCompacting ? da.accentFg : da.ink2,
                      label: live.autoCompacting ? '正在自动压缩上下文' : '正在压缩较早上下文',
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        live.autoCompacting ? '正在自动压缩上下文…' : '正在压缩较早上下文…',
                        textAlign: TextAlign.start,
                        style: da.uiTextStyle(fontSize: 11.5, color: da.ink2),
                      ),
                    ),
                  ],
                )
              else if (eligibility.canCompact)
                AgentGhostCompactShortcutRow(
                  onTap: () {
                    onClose();
                    live.onPrefillCompact?.call();
                  },
                )
              else
                Text(
                  eligibility.reason ?? '当前暂无可压缩的对话历史',
                  key: const ValueKey('agent-compaction-disabled-reason'),
                  textAlign: TextAlign.start,
                  style: da.uiTextStyle(
                    fontSize: 11,
                    height: 1.45,
                    color: da.ink3,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

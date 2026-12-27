// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_status_tag.dart';
import 'agent_soft_theme.dart';

class AgentWorkspaceSubagentsMetaHeader extends StatelessWidget {
  const AgentWorkspaceSubagentsMetaHeader({
    super.key,
    required this.compact,
    required this.role,
    required this.metaText,
    required this.isRunning,
    required this.isFailed,
    required this.isCancelled,
    required this.isSucceeded,
    required this.isCancelling,
    required this.copied,
    required this.outputText,
    required this.task,
    required this.onStop,
    required this.onSteer,
    required this.onCopyOutput,
    required this.onFollowUp,
  });

  final bool compact;
  final String role;
  final String metaText;
  final bool isRunning;
  final bool isFailed;
  final bool isCancelled;
  final bool isSucceeded;
  final bool isCancelling;
  final bool copied;
  final String outputText;
  final Map<String, dynamic> task;
  final VoidCallback onStop;
  final VoidCallback? onSteer;
  final VoidCallback onCopyOutput;
  final ValueChanged<Map<String, dynamic>>? onFollowUp;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!compact) ...[
          Semantics(
            header: true,
            child: Text(
              role,
              key: const ValueKey('agent-subagent-role-heading'),
              style: da.uiTextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                height: 1.35,
                color: da.ink,
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (isFailed)
                  AgentStatusTag(
                    label: metaText,
                    tone: DaStatusTone.danger,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                  )
                else if (isCancelled)
                  AgentStatusTag(
                    label: metaText,
                    tone: DaStatusTone.neutral,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                  )
                else
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isSucceeded) ...[
                        Icon(LucideIcons.check, size: 13, color: da.success),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          metaText,
                          style: da.tabularTextStyle(
                            fontSize: 12,
                            color: da.fgMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (isRunning)
                  daButton(
                    variant: ShadButtonVariant.ghost,
                    key: const ValueKey('agent-subagent-steer-button'),
                    size: ShadButtonSize.sm,
                    onPressed: isCancelling ? null : onSteer,
                    child: const Text('追加指令'),
                  ),
                if (isRunning)
                  daButton(
                    variant: ShadButtonVariant.outline,
                    key: const ValueKey('agent-subagent-stop-button'),
                    size: ShadButtonSize.sm,
                    onPressed: isCancelling ? null : onStop,
                    leading: isCancelling
                        ? DaSpinner(size: 12, color: da.fgMuted)
                        : null,
                    child: Text(isCancelling ? '正在停止…' : '停止此子任务'),
                  ),
                if (isSucceeded && outputText.isNotEmpty) ...[
                  ShadButton.ghost(
                    key: const ValueKey('agent-subagent-copy-button'),
                    size: ShadButtonSize.sm,
                    onPressed: onCopyOutput,
                    leading: Icon(
                      copied ? LucideIcons.check : LucideIcons.copy,
                      size: 13,
                      color: copied ? da.success : da.fgMuted,
                    ),
                    child: Text(
                      copied ? '已复制' : '复制全文',
                      style: da.uiTextStyle(
                        fontSize: 12,
                        color: copied ? da.success : da.fgMuted,
                      ),
                    ),
                  ),
                  if (!compact && onFollowUp != null)
                    ShadButton.outline(
                      key: const ValueKey('agent-subagent-followup-button'),
                      size: ShadButtonSize.sm,
                      onPressed: () => onFollowUp!(task),
                      child: const Text('基于此结果追问'),
                    ),
                ],
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class AgentWorkspaceSubagentsGoalBlock extends StatelessWidget {
  const AgentWorkspaceSubagentsGoalBlock({
    super.key,
    required this.goal,
    required this.compact,
  });

  final String goal;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (goal.isEmpty) return const SizedBox.shrink();
    final da = context.da;
    return Container(
      key: const ValueKey('agent-subagent-goal-block'),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 14 : 12,
        vertical: compact ? 12 : 10,
      ),
      decoration: compact
          ? da.agentPanel()
          : BoxDecoration(color: da.well, borderRadius: da.borderRadiusTile),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '委派指令',
            style: da.uiTextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              height: 1.3,
              color: da.ink2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            goal,
            style: da.uiTextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w400,
              height: 1.55,
              color: da.ink2,
            ),
          ),
        ],
      ),
    );
  }
}

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../ui/core/ui_core.dart';
import '../agent_instruction_editor.dart';
import '../agent_ui_kit.dart';
import 'local_agent_controller.dart';
import 'local_agent_models.dart';
import 'local_agent_report.dart';
import 'local_agent_thread.dart';

/// Background work stays attached to the conversation while the main
/// composer is available for the next turn.
class LocalAgentWorkPanel extends StatelessWidget {
  const LocalAgentWorkPanel({super.key, required this.controller});

  final LocalAgentController controller;

  @override
  Widget build(BuildContext context) {
    final thread = controller.current;
    final da = context.da;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (thread.resumeTarget case final target?) _resume(context, target),
        for (final child in thread.children.values)
          Padding(
            key: ValueKey(child.id),
            padding: const EdgeInsets.fromLTRB(10, 0, 6, 6),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Tooltip(
                    message: child.title,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${child.ordinal}. ${child.title}',
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: da.uiTextStyle(fontSize: 12.5),
                        ),
                        if (child.reads.lastOrNull case final step?)
                          Text(
                            '${localToolLabel(step.tool)} · ${step.outcome.label}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: da.uiTextStyle(
                              fontSize: 11.5,
                              color: da.fgMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Text(
                  thread.suspended(child.taskId)
                      ? '等待恢复'
                      : child.running && child.taskId != thread.taskId
                      ? '后台运行中'
                      : child.label,
                  style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
                ),
                if (child.running) ...[
                  TextButton(
                    key: ValueKey('agent-delegated-steer-${child.id}'),
                    onPressed:
                        controller.available &&
                            !thread.suspended(child.taskId) &&
                            !thread.stopping
                        ? () => showChildInstruction(
                            context,
                            title: child.title,
                            send: controller.childInstruction(child),
                          )
                        : null,
                    child: const Text('追加指令'),
                  ),
                  AgentSoftIconButton(
                    tooltip: '停止子任务 ${child.ordinal}',
                    icon: LucideIcons.circleStop,
                    onPressed: controller.available && !thread.stopping
                        ? () => controller.stopChild(child)
                        : null,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _resume(BuildContext context, LocalResumeTarget target) {
    final issue = controller.current.workspaceIssue;
    final matching =
        controller.models.selected == target.provider &&
        controller.models.model == target.model;
    final (message, label, action) = issue != null
        ? (issue.message, '重新授权', () => controller.chooseWorkspace())
        : !matching
        ? (
            '恢复任务需要原模型 ${target.provider.label} · ${target.model}。',
            '选择模型',
            () => showLocalAgentModels(context, controller),
          )
        : ('此对话有任务待恢复。', '继续任务', controller.resume);
    return DaBanner(
      message: message,
      rounded: true,
      margin: const EdgeInsets.only(bottom: 8),
      trailing: TextButton(
        onPressed: controller.available ? action : null,
        child: Text(label),
      ),
    );
  }
}

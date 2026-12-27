// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../ui/core/ui_core.dart';
import '../agent_instruction_editor.dart';
import '../agent_ui_kit.dart';
import 'local_agent_controller.dart';
import 'local_agent_mcp.dart';
import 'local_agent_models.dart';
import 'local_agent_report.dart';
import 'local_agent_thread.dart';

/// Background work stays attached to the conversation while the main
/// composer is available for the next turn.
class LocalAgentWorkPanel extends StatelessWidget {
  const LocalAgentWorkPanel({
    super.key,
    required this.controller,
    required this.onManage,
  });

  final LocalAgentController controller;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final thread = controller.current;
    final groups = <String, List<LocalChildReport>>{};
    for (final child in thread.children.values) {
      (groups[child.taskId] ??= []).add(child);
    }
    if (groups.isEmpty && thread.resumeTarget == null) {
      return const SizedBox.shrink();
    }
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .30,
      ),
      child: SingleChildScrollView(
        primary: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (thread.resumeTarget case final target?)
              _resume(context, target),
            for (final group in groups.entries) ...[
              if (thread.batchOperation(group.key) case final operation?)
                Row(
                  children: [
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '后台分工 · ${group.value.length} 项',
                        style: context.da.uiTextStyle(
                          fontSize: 12,
                          color: context.da.ink2,
                        ),
                      ),
                    ),
                    TextButton(
                      key: ValueKey('local-stop-batch-${group.key}'),
                      onPressed: controller.available
                          ? () => controller.stopBatch(group.key, operation)
                          : null,
                      child: const Text('停止整组'),
                    ),
                  ],
                ),
              for (final child in group.value) _row(context, thread, child),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    LocalThread thread,
    LocalChildReport child,
  ) {
    final da = context.da;
    return Padding(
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
                      style: da.uiTextStyle(fontSize: 11.5, color: da.fgMuted),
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
          if (child.running)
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
          if (thread.canStop(child))
            AgentSoftIconButton(
              tooltip: child.reporting
                  ? '取消待汇报的子任务 ${child.ordinal}'
                  : '停止子任务 ${child.ordinal}',
              icon: LucideIcons.circleStop,
              onPressed: controller.available && !thread.stopping
                  ? () => controller.stopChild(child)
                  : null,
            ),
        ],
      ),
    );
  }

  Widget _resume(BuildContext context, LocalResumeTarget target) {
    final issue = controller.current.workspaceIssue;
    final models = controller.models;
    final matching = models.containsVersion(target.model);
    final (message, label, action) = issue != null
        ? (issue.message, '重新授权', () => controller.chooseWorkspace())
        : models.loading
        ? ('正在核对任务使用的模型…', '', null)
        : models.failed
        ? (
            '暂时无法读取账号的模型服务。',
            '重试',
            () async {
              await controller.refreshModels();
              if (controller.current.resumeTarget == target) {
                await controller.resume();
              }
            },
          )
        : !matching
        ? (
            '恢复任务需要原模型 ${target.model.modelName}，不能改用其他模型。可停止任务后重新发送。',
            '模型服务',
            onManage,
          )
        : target.requiresMcp &&
              (controller.mcp == null ||
                  controller.error?.code == 'mcp_changed')
        ? (
            '恢复任务需要原外部工具连接。',
            '核对连接',
            () => showLocalMcpSettings(
              context,
              controller,
              settings: controller.mcpSettings,
              onChanged: controller.updateMcp,
            ),
          )
        : (
            target.requiresMcp ? '继续任务将沿用原外部工具连接。' : '此对话有任务待恢复。',
            '继续任务',
            controller.resume,
          );
    return DaBanner(
      message: controller.current.awaitingApproval
          ? '任务待审批，恢复后可以核对原请求。$message'
          : message,
      rounded: true,
      margin: const EdgeInsets.only(bottom: 8),
      trailing: action == null
          ? null
          : TextButton(
              onPressed: controller.available ? action : null,
              child: Text(label),
            ),
    );
  }
}

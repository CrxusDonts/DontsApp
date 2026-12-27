// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../ui/core/ui_core.dart';
import '../agent_ui_kit.dart';
import 'local_agent_access.dart';
import 'local_agent_controller.dart';
import 'local_agent_report.dart';
import 'local_agent_thread.dart';

class LocalApprovalCard extends StatelessWidget {
  const LocalApprovalCard({
    super.key,
    required this.vm,
    required this.approval,
  });
  final LocalAgentController vm;
  final LocalApproval approval;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final command = approval.tool == 'execute';
    final canApprove = vm.current.canApprove(approval);
    final access = canApprove ? approval.shellAccess : LocalShellAccess.invalid;
    final project = switch (approval.tool) {
      'execute' || 'edit_file' || 'write_file' => true,
      _ => false,
    };
    final operationId = vm.current.operationId;
    return AgentSoftPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(switch (access) {
            LocalShellAccess.invalid => '无法批准这次请求',
            LocalShellAccess.git => '允许只读查询 Git 仓库？',
            LocalShellAccess.java => '仅允许这条命令使用 Java/JDK？',
            LocalShellAccess.node => '仅允许这条命令使用 Node.js？',
            _ when command => '允许执行这条命令？',
            _ => '允许${localToolLabel(approval.tool)}？',
          }, style: da.uiTextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          if (command || approval.shellAccess == LocalShellAccess.invalid)
            Text(switch (access) {
              LocalShellAccess.invalid => '请求的命令权限与本轮授权不符。请拒绝或停止任务。',
              LocalShellAccess.git => '本次项目文件和 Git 仓库均为只读。允许读取索引和提交历史，其中可能包含以往的敏感内容。命令不能联网，输出经服务端发给模型。',
              LocalShellAccess.java => 'JDK 程序和运行库只读。$localShellNotice',
              LocalShellAccess.node =>
                'Node.js 程序只读，可读取主机名等系统信息。$localShellNotice',
              LocalShellAccess.standard => localShellNotice,
            }, style: da.uiTextStyle(color: da.accentFg, fontSize: 13)),
          if (vm.current.workspace case final workspace? when project)
            SelectableText(
              workspace,
              style: da.uiTextStyle(fontSize: 12.5, color: da.fgMuted),
            ),
          if (approval.path case final path?
              when project && path.isNotEmpty && path != '.')
            SelectableText(path, style: da.uiTextStyle(fontSize: 13)),
          DaCodeBlock(
            code: approval.preview,
            language: command ? 'shell' : 'text',
            wrapped: true,
            selectable: true,
            highlightEnabled: false,
            headerLabel: switch (approval.tool) {
              'execute' when canApprove => '完整命令 · /bin/sh',
              'execute' => '命令权限不符',
              'mcp_discover' => '外部服务与工具',
              'mcp_call' => '外部服务与外发参数',
              'memory' => '记忆内容与适用范围',
              _ => '修改预览',
            },
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 10,
            children: [
              TextButton(
                onPressed: vm.available
                    ? () => vm.cancel(operationId: operationId)
                    : null,
                child: const Text('停止任务'),
              ),
              OutlinedButton(
                onPressed: vm.available
                    ? () => vm.decide(approval, false)
                    : null,
                child: const Text('拒绝'),
              ),
              FilledButton(
                onPressed: vm.available && canApprove
                    ? () => vm.decide(approval, true)
                    : null,
                child: const Text('允许一次'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../ui/core/ui_core.dart';
import '../agent_composer_action.dart';
import '../agent_ui_kit.dart';
import 'local_agent_access.dart';
import 'local_agent_controller.dart';
import 'local_agent_mcp.dart';
import 'local_agent_models.dart';
import 'local_agent_process.dart';
import 'local_agent_report.dart';
import 'local_agent_storage.dart';
import 'local_agent_thread.dart';

class LocalAgentComposer extends StatefulWidget {
  const LocalAgentComposer({super.key, required this.controller});
  final LocalAgentController controller;

  @override
  State<LocalAgentComposer> createState() => _LocalAgentComposerState();
}

class _LocalAgentComposerState extends State<LocalAgentComposer> {
  LocalAgentController get vm => widget.controller;
  late final LocalThread thread = vm.current;
  late final _input = TextEditingController(text: thread.draft);
  late final _focus = FocusNode(onKeyEvent: _key);

  @override
  void didUpdateWidget(covariant LocalAgentComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_input.text != thread.draft) {
      _input.value = TextEditingValue(
        text: thread.draft,
        selection: TextSelection.collapsed(offset: thread.draft.length),
      );
      if (thread.draft.isNotEmpty && vm.available && thread.pending == null) {
        _focus.requestFocus();
      }
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final composing = _input.value.composing;
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.enter ||
        HardwareKeyboard.instance.isShiftPressed ||
        composing.isValid && !composing.isCollapsed ||
        thread.pending != null) {
      return KeyEventResult.ignored;
    }
    unawaited(_send());
    return KeyEventResult.handled;
  }

  Future<void> _send() async {
    if (!vm.available ||
        thread.running ||
        thread.workspaceIssue != null ||
        vm.mcpChanged ||
        thread != vm.current ||
        thread.draft.trim().isEmpty) {
      return;
    }
    final provider = thread.pending?.provider ?? vm.models.selected;
    if (vm.models.names[provider] == null) {
      await showLocalAgentModels(context, vm);
      return;
    }
    await vm.send();
    if (mounted && thread == vm.current) _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final pending = thread.pending;
    final operationId = thread.operationId;
    final path = thread.workspace;
    final workspaceIssue = thread.workspaceIssue;
    final editable = vm.available && !thread.running && pending == null;
    if (thread.approval case final approval?) {
      return _ApprovalCard(
        key: ValueKey(approval.id),
        vm: vm,
        approval: approval,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (thread.failure case final failure?)
          DaBanner(
            tone: failure.code == 'cancelled'
                ? DaStatusTone.neutral
                : DaStatusTone.warning,
            message: failure.message,
            rounded: true,
            margin: const EdgeInsets.only(bottom: 8),
          ),
        if (pending != null)
          DaBanner(
            message:
                workspaceIssue?.message ??
                (vm.mcpChanged
                    ? const LocalAgentFailure('mcp_changed').message
                    : thread.commandBlocked
                    ? '执行模式已变化或无法核对。请改为草稿，重新选择项目权限。'
                    : '这条消息尚未确认发送。重试会沿用 ${pending.provider.label} 的 ${pending.model} 和「${localAccessLabel(pending.access, pending.commandMode)}」权限。'),
            rounded: true,
            margin: const EdgeInsets.only(bottom: 8),
            trailing: TextButton(
              onPressed: vm.available ? vm.editPending : null,
              child: const Text('改为草稿'),
            ),
          ),
        if (thread.running && thread.children.isNotEmpty)
          for (final child in thread.children.values)
            Padding(
              key: ValueKey(child.id),
              padding: const EdgeInsets.fromLTRB(10, 0, 6, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Tooltip(
                      message: child.title,
                      child: Text(
                        '${child.ordinal}. ${child.title}',
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                        style: da.uiTextStyle(fontSize: 12.5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    child.label,
                    style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
                  ),
                  if (child.running)
                    AgentSoftIconButton(
                      tooltip: '停止子任务 ${child.ordinal}',
                      icon: LucideIcons.circleStop,
                      onPressed: vm.available && !thread.stopping
                          ? () => vm.stopChild(child)
                          : null,
                    ),
                ],
              ),
            ),
        if (thread.running)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            child: Row(
              children: [
                const DaSpinner(size: 13),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    thread.stopping
                        ? '正在停止'
                        : switch (thread.activity) {
                            null => '正在处理',
                            final action => localToolLabel(action),
                          },
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(fontSize: 13, color: da.fgMuted),
                  ),
                ),
              ],
            ),
          ),
        AgentSoftPanel(
          padding: const EdgeInsets.fromLTRB(14, 9, 10, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('local-agent-input'),
                controller: _input,
                focusNode: _focus,
                minLines: 2,
                maxLines: 6,
                readOnly: !editable,
                onChanged: (text) => thread.draft = text,
                keyboardType: TextInputType.multiline,
                style: da.uiTextStyle(fontSize: 14, height: 1.55),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  hintText: thread.running
                      ? '本机任务正在运行'
                      : '输入消息，Shift + Enter 换行',
                  hintStyle: da.uiTextStyle(fontSize: 14, color: da.fgFaint),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (path != null || !thread.bound)
                            _ProjectButton(controller: vm),
                          if (path != null &&
                              workspaceIssue == null &&
                              !thread.commandBlocked)
                            LocalAccessMenu(
                              key: ValueKey((
                                thread.id,
                                thread.workspaceIdentity,
                              )),
                              value: thread.access,
                              enabled: editable,
                              mode: thread.commandMode,
                              onChanged: vm.setAccess,
                            ),
                          _ModelButton(controller: vm),
                          if (!vm.mcpChanged)
                            LocalMcpToggle(
                              connection: vm.mcp,
                              selected: vm.mcpSelected,
                              enabled: editable,
                              onChanged: vm.setMcpSelected,
                              onSettings: () => showLocalMcpSettings(
                                context,
                                vm,
                                settings: vm.mcpSettings,
                                onChanged: vm.updateMcp,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ValueListenableBuilder(
                    valueListenable: _input,
                    builder: (context, value, _) => AgentComposerAction(
                      value: value,
                      hasSendableContentWithoutText: false,
                      canSend:
                          vm.available &&
                          !thread.running &&
                          workspaceIssue == null &&
                          !vm.mcpChanged &&
                          !thread.commandBlocked,
                      allowSlashCommands: false,
                      sendLabel: pending == null ? '发送' : '重试发送',
                      onSend: _send,
                      activeRunningTask: thread.running,
                      onStopRunningTask: vm.available && !thread.stopping
                          ? () => vm.cancel(operationId: operationId)
                          : null,
                      stopLabel: '停止本机任务',
                      busy: vm.busy || thread.stopping,
                      preparingSend: false,
                      compacting: false,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (path != null && (workspaceIssue == null || pending == null))
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 7, 6, 0),
            child: Text(
              workspaceIssue?.message ??
                  [
                    if (thread.commandAvailable == false) '当前环境不支持隔离命令。',
                    if (!thread.commandBlocked)
                      switch (thread.access) {
                        LocalAccess.read => '仅可读取项目文件。读取的内容可能发送给模型服务。',
                        LocalAccess.edit => '可读取项目文件，每次修改文件都要确认。',
                        LocalAccess.execute =>
                          '每条命令和直接编辑都需确认。${localCommandNotice(thread.commandMode)}',
                      },
                  ].join(),
              style: da.uiTextStyle(
                fontSize: 12,
                color: thread.access == LocalAccess.execute
                    ? da.accentFg
                    : da.fgMuted,
              ),
            ),
          ),
      ],
    );
  }
}

class _ModelButton extends StatelessWidget {
  const _ModelButton({required this.controller});
  final LocalAgentController controller;

  @override
  Widget build(BuildContext context) {
    final model = controller.current.pending?.model ?? controller.models.model;
    return _OptionButton(
      icon: LucideIcons.sparkles,
      label: model ?? '设置模型',
      tooltip: model ?? '设置本机模型',
      onPressed: controller.busy
          ? null
          : () => showLocalAgentModels(context, controller),
    );
  }
}

class _ProjectButton extends StatelessWidget {
  const _ProjectButton({required this.controller});
  final LocalAgentController controller;

  @override
  Widget build(BuildContext context) {
    final thread = controller.current;
    final path = thread.workspace;
    final name = path?.split('/').last;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: _OptionButton(
            icon: LucideIcons.folderOpen,
            label: name == null
                ? '选择项目'
                : name.isEmpty
                ? '/'
                : name,
            tooltip: path == null
                ? '选择项目目录'
                : thread.bound
                ? '$path\n重新授权原目录'
                : '$path\n更换项目目录',
            onPressed: !controller.available || thread.running
                ? null
                : controller.chooseWorkspace,
          ),
        ),
        if (!thread.bound && path != null)
          AgentSoftIconButton(
            tooltip: '移除项目',
            size: 22,
            iconSize: 13,
            icon: LucideIcons.x,
            onPressed: controller.available ? controller.clearWorkspace : null,
          ),
      ],
    );
  }
}

class _OptionButton extends StatelessWidget {
  const _OptionButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
  });
  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 182),
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: context.da.ink2,
          padding: const EdgeInsets.symmetric(horizontal: 6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.da.uiTextStyle(fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ApprovalCard extends StatelessWidget {
  const _ApprovalCard({super.key, required this.vm, required this.approval});
  final LocalAgentController vm;
  final LocalApproval approval;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final command = approval.tool == 'execute';
    final canApprove = vm.current.canApprove(approval);
    final access = canApprove ? approval.shellAccess : LocalShellAccess.invalid;
    final notice = localCommandNotice(approval.commandMode);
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
              LocalShellAccess.git =>
                '本次项目文件和 Git 仓库均为只读。允许读取索引和提交历史，其中可能包含以往的敏感内容。命令不能联网，输出会发给模型。',
              LocalShellAccess.java => 'JDK 程序和运行库只读。$notice',
              LocalShellAccess.node => 'Node.js 程序只读，可读取主机名等系统信息。$notice',
              LocalShellAccess.standard => notice,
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
              'execute' => switch (approval.commandMode) {
                'pipeline' => '只读文本命令',
                'shell' => '完整命令 · /bin/sh',
                _ => '命令模式未知',
              },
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

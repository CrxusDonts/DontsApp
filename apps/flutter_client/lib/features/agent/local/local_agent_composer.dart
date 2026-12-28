import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../ui/core/ui_core.dart';
import '../agent_composer_action.dart';
import '../agent_composer_model.dart';
import '../agent_composer_surface.dart';
import '../agent_composer_toolbar.dart';
import '../agent_context_meter.dart';
import '../agent_protocol.dart';
import '../agent_settings.dart';
import '../agent_slash_commands.dart';
import '../agent_ui_kit.dart';
import 'local_agent_access.dart';
import 'local_agent_approval.dart';
import 'local_agent_controller.dart';
import 'local_agent_details.dart';
import 'local_agent_mcp.dart';
import 'local_agent_process.dart';
import 'local_agent_thread.dart';
import 'local_agent_work.dart';

Future<void> compactLocalContext(
  BuildContext context,
  LocalAgentController vm,
) async {
  if (!vm.canCompact) return;
  final thread = vm.current;
  final draft = thread.draft;
  final command = parseAgentSlashCommand(draft);
  if (command?.isTooLong == true) {
    showDaToast(context, '保留重点最多 $agentCompactInstructionMaxCodePoints 字。');
    return;
  }
  final result = await vm.compact(
    instruction: command?.instruction,
    command: command == null ? null : draft,
  );
  if (context.mounted && vm.current == thread && result != null) {
    showDaToast(context, '已压缩 ${result.turns} 轮上下文，摘要 ${result.chars} 字。');
  }
}

class LocalAgentComposer extends StatefulWidget {
  const LocalAgentComposer({
    super.key,
    required this.controller,
    this.executionPicker,
    this.onOpenModels,
  });
  final LocalAgentController controller;
  final Widget? executionPicker;
  final Future<void> Function()? onOpenModels;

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

  bool get _canSend =>
      vm.available &&
      thread == vm.current &&
      thread.canStartTurn &&
      thread.workspaceIssue == null &&
      !vm.mcpChanged &&
      !vm.models.loading &&
      (thread.pending == null || !vm.modelChanged) &&
      !thread.commandBlocked;

  void _prefillCompact() {
    if (!mounted || vm.current != thread || !vm.canCompact) return;
    final draft = _input.text.trim();
    if (draft.isNotEmpty && parseAgentSlashCommand(draft) == null) {
      showDaToast(context, '输入框已有未发送草稿，清空后输入 /compact 即可压缩');
      return;
    }
    if (draft.isEmpty || draft.toLowerCase() == '/compact') {
      _input.text = thread.draft = agentCompactSlashCommand.insertText;
    }
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
    _focus.requestFocus();
  }

  Future<void> _send() async {
    if (thread.pending == null &&
        parseAgentSlashCommand(thread.draft) != null) {
      await compactLocalContext(context, vm);
      return;
    }
    if (!_canSend || thread.draft.trim().isEmpty) return;
    if (vm.models.failed) {
      await vm.refreshModels();
      return;
    }
    if (thread.pending == null && vm.needsModel) {
      await _manageModels();
      return;
    }
    if (thread.pending == null && vm.choice.selectedId == null) {
      await showAgentModelPickerSheet(context, vm, onManage: _manageModels);
      return;
    }
    await vm.send();
    if (mounted && thread == vm.current) _focus.requestFocus();
  }

  Future<void> _manageModels() async {
    final controller = vm;
    if (controller.closed) return;
    if (widget.onOpenModels case final open?) {
      await open();
    } else {
      await whileLocalAgentOpen<void>(
        controller,
        (track) => showDaDialog<void>(
          context: context,
          builder: (context) {
            track(context);
            return AgentSettings(
              api: controller.models.api,
              tabs: const [AgentSettingsTab.models],
            );
          },
        ),
      );
    }
    if (!controller.closed) await controller.refreshModels();
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final pending = thread.pending;
    final operationId = thread.operationId;
    final path = thread.workspace;
    final workspaceIssue = thread.workspaceIssue;
    final editable = vm.available && thread.canEditDraft;
    final work = LocalAgentWorkPanel(controller: vm, onManage: _manageModels);
    if (thread.approval case final approval?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          work,
          LocalApprovalCard(
            key: ValueKey(approval.id),
            vm: vm,
            approval: approval,
          ),
        ],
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
                    : vm.modelChanged && !vm.models.failed && !vm.models.loading
                    ? '待发消息的模型已变更。请改为草稿后重新选择模型。'
                    : '这条消息尚未确认发送。重试会沿用 ${pending.model.modelName} 和「${localAccessLabel(pending.access)}」权限。'),
            rounded: true,
            margin: const EdgeInsets.only(bottom: 8),
            trailing: TextButton(
              onPressed: vm.available ? vm.editPending : null,
              child: const Text('改为草稿'),
            ),
          )
        else if (workspaceIssue != null && thread.resumeTarget == null)
          DaBanner(
            tone: DaStatusTone.warning,
            message: workspaceIssue.message,
            rounded: true,
            margin: const EdgeInsets.only(bottom: 8),
            trailing: TextButton(
              onPressed: vm.available && !vm.running
                  ? vm.chooseWorkspace
                  : null,
              child: const Text('重新授权'),
            ),
          ),
        if (vm.ready &&
            thread.resumeTarget == null &&
            !thread.running &&
            !vm.models.loading &&
            (vm.models.failed ||
                pending == null &&
                    thread.failure?.code != 'model_changed' &&
                    vm.error?.code != 'model_changed' &&
                    vm.modelChanged))
          DaBanner(
            message: vm.models.failed
                ? '暂时无法读取模型服务。可以继续浏览本机记录和编辑草稿。'
                : thread.model == null
                ? '请先选择账号模型。续聊或压缩时，相关历史会通过 DontsApp 服务端发给所选模型。'
                : '这段对话的模型已变更，请重新选择。',
            rounded: true,
            margin: const EdgeInsets.only(bottom: 8),
          ),
        work,
        if (vm.compacting)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            child: Row(
              children: [
                const DaSpinner(size: 13),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '正在压缩上下文…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(fontSize: 13, color: da.fgMuted),
                  ),
                ),
              ],
            ),
          ),
        AgentComposerSurface(
          focusNode: _focus,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (pending == null && !thread.running && !vm.compacting)
                ValueListenableBuilder(
                  valueListenable: _input,
                  builder: (_, value, _) =>
                      parseAgentSlashCommand(value.text) == null
                      ? const SizedBox.shrink()
                      : AgentComposerCompactCommandBar(
                          text: value.text,
                          canCompact: vm.canCompact,
                          compacting: vm.compacting,
                          compactDisabledReason: !thread.persisted
                              ? '开始对话后可压缩上下文'
                              : thread.workspaceIssue?.message ??
                                    thread.contextUsage?['compactDisabledReason']
                                        as String? ??
                                    '当前有任务进行中，完成后可压缩上下文',
                        ),
                ),
              agentComposerField(
                context,
                key: const ValueKey('local-agent-input'),
                controller: _input,
                focusNode: _focus,
                readOnly: !editable,
                onChanged: (text) => thread.draft = text,
                hint: thread.running
                    ? '本机任务正在运行'
                    : path != null
                    ? '向 Agent 提问，或说明要在项目里做什么…'
                    : thread.bound
                    ? '向 Agent 提问…'
                    : '向 Agent 提问，或选择项目处理文件和代码…',
              ),
              Padding(
                padding: agentToolbarInsets,
                child: Row(
                  children: [
                    Expanded(
                      child: AgentComposerControls(
                        children: [
                          ?widget.executionPicker,
                          AgentModelPicker(model: vm, onManage: _manageModels),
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
                              shellAvailable: thread.commandAvailable == true,
                              shellUnavailable:
                                  thread.commandAvailable == false,
                              onChanged: vm.setAccess,
                            ),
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
                    if (thread.contextUsage case final usage?)
                      AgentContextMeter(
                        snapshot: AgentSnapshot(
                          {'id': thread.id},
                          const [],
                          thread.messages.length,
                          contextUsage: usage,
                        ),
                        compacting: vm.compacting,
                        autoCompacting: thread.isAutoCompacting,
                        switching: vm.busy && !vm.compacting,
                        hasPendingSubmission: pending != null,
                        onPrefillCompact: vm.canRequestCompact
                            ? _prefillCompact
                            : null,
                        tight: true,
                      ),
                    const SizedBox(width: 8),
                    ValueListenableBuilder(
                      valueListenable: _input,
                      builder: (context, value, _) => AgentComposerAction(
                        // A wake can arrive mid-draft. Keep the editor intact,
                        // but only offer Stop while the local input is read-only.
                        value: thread.running ? TextEditingValue.empty : value,
                        hasSendableContentWithoutText: false,
                        canSend:
                            parseAgentSlashCommand(value.text) != null &&
                                pending == null
                            ? vm.canCompact
                            : _canSend,
                        allowSlashCommands: vm.canCompact || vm.compacting,
                        sendLabel: pending != null
                            ? '重试发送'
                            : parseAgentSlashCommand(value.text) != null
                            ? '压缩上下文'
                            : '发送',
                        onSend: _send,
                        activeRunningTask: thread.running,
                        onStopRunningTask: vm.available && !thread.stopping
                            ? () => vm.cancel(operationId: operationId)
                            : null,
                        stopLabel: '停止本机任务',
                        busy: vm.busy || thread.stopping,
                        preparingSend: false,
                        compacting: vm.compacting,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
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
            onPressed: !controller.available || controller.running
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

class _OptionButton extends StatefulWidget {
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
  State<_OptionButton> createState() => _OptionButtonState();
}

class _OptionButtonState extends State<_OptionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final enabled = widget.onPressed != null;
    final fg = enabled ? da.ink2 : da.ink3;
    return Tooltip(
      message: widget.tooltip,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 182),
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: InkWell(
            borderRadius: da.borderRadiusControl,
            onTap: widget.onPressed,
            child: DaAnimatedSurface(
              duration: DaMotion.fadeFastOf(context),
              curve: DaMotion.tactileCurve,
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: _hovered && enabled ? da.hover : Colors.transparent,
                borderRadius: da.borderRadiusControl,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.icon, size: 13, color: fg),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: da.uiTextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

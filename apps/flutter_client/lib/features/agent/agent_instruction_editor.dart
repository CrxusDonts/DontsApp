// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:uuid/uuid.dart';

import '../../ui/core/ui_core.dart';
import 'agent_controller.dart';
import 'agent_delegated_tasks_helpers.dart';
import 'agent_goal_operation.dart';
import 'agent_ui_kit.dart';

Future<void> showAgentQueuedGoalEditor(
  BuildContext context, {
  required AgentController controller,
  required Map<String, dynamic> task,
  required Object? account,
  required bool Function(String?, Object?) isCurrent,
  required bool canChooseSendMode,
}) async {
  final pending = controller.pendingEdit('${task['id']}');
  final target = pending?.target ?? agentGoalTarget(task);
  final conversation = controller.id;
  bool current() => isCurrent(conversation, account);
  if (target == null ||
      !current() ||
      !canChooseSendMode ||
      (pending == null && !controller.canEditGoal(task))) {
    return;
  }
  await showDaDialog<void>(
    context: context,
    builder: (_) => _InstructionEditor(
      goal: pending?.instruction ?? '${task['goal'] ?? ''}',
      pending: pending != null,
      save: (text) => current()
          ? controller.changeGoal(AgentGoalKind.edit, target, text)
          : Future.value(AgentGoalOutcome.rejected),
    ),
  );
}

Future<void> showCloudChildInstruction(
  BuildContext context,
  AgentController controller,
  String taskId,
  Map<String, dynamic> child,
) async {
  final id = child['id'];
  if (id is! String || id.isEmpty) return;
  await showChildInstruction(
    context,
    title: agentDelegatedDisplayTitle(child),
    send: controller.taskRequests.childInstruction(taskId, id),
  );
}

Future<void> showChildInstruction(
  BuildContext context, {
  required String title,
  required AgentChildInstruction send,
}) async {
  var operationId = const Uuid().v4();
  await showDaDialog<void>(
    context: context,
    builder: (_) => _InstructionEditor(
      childTitle: title,
      goal: '',
      pending: false,
      save: (text) async {
        final outcome = await send(operationId, text.trim());
        // Unknown outcomes can only be retried with the exact same text and ID.
        if (outcome == AgentGoalOutcome.rejected) {
          operationId = const Uuid().v4();
        }
        return outcome;
      },
    ),
  );
}

class _InstructionEditor extends StatefulWidget {
  const _InstructionEditor({
    required this.goal,
    required this.pending,
    required this.save,
    this.childTitle,
  });

  final String goal;
  final String? childTitle;
  final bool pending;
  final Future<AgentGoalOutcome> Function(String) save;

  @override
  State<_InstructionEditor> createState() => _InstructionEditorState();
}

class _InstructionEditorState extends State<_InstructionEditor> {
  late final _input = TextEditingController(text: widget.goal);
  late AgentGoalOutcome? _outcome = widget.pending
      ? AgentGoalOutcome.unknown
      : null;
  bool _saving = false;
  bool get _frozen => _outcome == AgentGoalOutcome.unknown;
  bool get _child => widget.childTitle != null;
  int get _limit => _child ? agentChildInstructionLimit : agentGoalLimit;
  bool get _validLength => _input.text.trim().length <= _limit;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = _input.value;
    if (_saving ||
        value.text.trim().isEmpty ||
        !_validLength ||
        (value.composing.isValid && !value.composing.isCollapsed)) {
      return;
    }
    setState(() => _saving = true);
    final result = await widget.save(value.text);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _outcome = result;
    });
    if (result == AgentGoalOutcome.acknowledged) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return ensureDaShadTheme(
      context,
      child: PopScope(
        canPop: !_saving,
        child: AlertDialog(
          backgroundColor: da.surface,
          shape: RoundedRectangleBorder(borderRadius: da.borderRadiusPanel),
          title: Text(_child ? '追加指令' : '编辑消息'),
          contentPadding: DaDialogScrollBody.insets,
          content: SizedBox(
            width: 540,
            child: DaDialogScrollBody(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (widget.childTitle case final title?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: da.uiTextStyle(fontSize: 13, color: da.fgMuted),
                      ),
                    ),
                  DaLabeledField(
                    label: _child ? '仅补充给这个只读子任务' : '新的排队目标',
                    child: TextField(
                      style: Theme.of(context).textTheme.bodyMedium,
                      key: ValueKey(
                        _child
                            ? 'agent-child-instruction'
                            : 'agent-queued-goal',
                      ),
                      controller: _input,
                      autofocus: true,
                      readOnly: _frozen || _saving,
                      minLines: 3,
                      maxLines: 8,
                      inputFormatters: <TextInputFormatter>[
                        LengthLimitingTextInputFormatter(_limit),
                      ],
                      decoration: da.textAreaDecoration,
                      onChanged: (_) => setState(() => _outcome = null),
                    ),
                  ),
                  if (_frozen ||
                      _outcome == AgentGoalOutcome.rejected ||
                      !_validLength)
                    DaBanner(
                      message: switch (_outcome) {
                        AgentGoalOutcome.unknown =>
                          _child
                              ? '指令尚未确认。重试将沿用同一条指令和操作标识。'
                              : '上次编辑尚未确认。重试将使用原目标版本和操作标识。',
                        AgentGoalOutcome.rejected =>
                          _child
                              ? '未能追加指令。请检查子任务是否仍在运行。'
                              : '未能更新排队目标。已保留输入，请检查任务状态和目标版本。',
                        _ => '${_child ? '追加指令' : '排队目标'}最多 $_limit 个字符。',
                      },
                      tone: _frozen
                          ? DaStatusTone.warning
                          : DaStatusTone.danger,
                      margin: const EdgeInsets.only(top: 10),
                      rounded: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: <Widget>[
            daButton(
              variant: ShadButtonVariant.ghost,
              size: ShadButtonSize.sm,
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
            daButton(
              size: ShadButtonSize.sm,
              onPressed: _saving || !_validLength || _input.text.trim().isEmpty
                  ? null
                  : _save,
              child: Text(
                _frozen
                    ? '核实并重试'
                    : _child
                    ? '发送指令'
                    : '保存',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

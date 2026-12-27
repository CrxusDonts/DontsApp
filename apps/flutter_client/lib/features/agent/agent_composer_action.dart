// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_slash_commands.dart';

/// 触屏与桌面共用相同的发送、排队、重试和停止语义。
class AgentComposerAction extends StatelessWidget {
  const AgentComposerAction({
    super.key,
    required this.value,
    required this.hasSendableContentWithoutText,
    required this.canSend,
    required this.sendLabel,
    required this.onSend,
    required this.activeRunningTask,
    required this.onStopRunningTask,
    required this.stopLabel,
    required this.busy,
    required this.preparingSend,
    required this.compacting,
    this.mobile = false,
    this.allowSlashCommands = true,
  });

  final TextEditingValue value;
  final bool hasSendableContentWithoutText;
  final bool canSend;
  final String sendLabel;
  final VoidCallback onSend;
  final bool activeRunningTask;
  final VoidCallback? onStopRunningTask;
  final String stopLabel;
  final bool busy;
  final bool preparingSend;
  final bool compacting;
  final bool mobile;
  final bool allowSlashCommands;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final command = allowSlashCommands
        ? parseAgentSlashCommand(value.text)
        : null;
    final hasDraft =
        value.text.trim().isNotEmpty || hasSendableContentWithoutText;
    final composing = value.composing.isValid && !value.composing.isCollapsed;
    final stop = !hasDraft && activeRunningTask && onStopRunningTask != null;
    final canSubmit =
        !composing &&
        (command == null
            ? canSend && hasDraft
            : !compacting && !command.isTooLong);
    final loading =
        !stop &&
        (preparingSend || busy && !canSubmit || command != null && compacting);
    final label = stop
        ? stopLabel
        : command != null
        ? '压缩上下文'
        : sendLabel;
    final size = mobile ? 36.0 : 32.0;
    return SizedBox.square(
      dimension: size,
      child: IconButton.filled(
        key: mobile
            ? ValueKey(
                stop
                    ? 'agent-mobile-composer-stop'
                    : 'agent-mobile-composer-send',
              )
            : ValueKey(stop ? 'agent-composer-stop' : 'agent-composer-send'),
        tooltip: stop ? stopLabel : sendLabel,
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          fixedSize: Size.square(size),
          minimumSize: Size.square(size),
          padding: EdgeInsets.zero,
          backgroundColor: stop ? da.dangerTint : da.action,
          foregroundColor: stop ? da.danger : da.onAction,
          disabledBackgroundColor: da.well,
          disabledForegroundColor: da.ink3,
          shape: const CircleBorder(),
        ),
        onPressed: stop
            ? onStopRunningTask
            : canSubmit
            ? onSend
            : null,
        icon: loading
            ? DaSpinner(
                color: canSubmit ? da.onAction : da.ink2,
                label: command != null && compacting ? '正在压缩上下文' : '正在准备发送',
              )
            : Icon(
                stop
                    ? LucideIcons.square
                    : command != null
                    ? LucideIcons.minimize2
                    : activeRunningTask
                    ? LucideIcons.listEnd
                    : LucideIcons.arrowUp,
                size: stop ? 14 : 18,
                semanticLabel: label,
              ),
      ),
    );
  }
}

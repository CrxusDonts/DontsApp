// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';

class AgentScheduleSwitch extends StatelessWidget {
  const AgentScheduleSwitch({
    super.key,
    required this.row,
    required this.busy,
    required this.onToggle,
  });

  final Map<String, dynamic> row;
  final bool busy;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final id = row['id'];
    final enabled = row['status'] == 'active';
    if (id is! String ||
        row['conversationId'] is! String ||
        row['version'] is! int ||
        !enabled && row['status'] != 'paused') {
      return const SizedBox.shrink();
    }
    final full = row['pauseReason'] == 'conversation_full';
    final disabled = onToggle == null || full || busy;
    final label = full
        ? '会话已满，请到新会话安排'
        : enabled
        ? '暂停定时任务'
        : '恢复定时任务';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (busy) const KbSpinner(label: '正在更新计划'),
        Tooltip(
          message: label,
          child: ShadSwitch(
            key: ValueKey('agent-schedule-switch-$id'),
            value: enabled,
            enabled: !disabled,
            onChanged: disabled ? null : (_) => onToggle!(),
          ),
        ),
      ],
    );
  }
}

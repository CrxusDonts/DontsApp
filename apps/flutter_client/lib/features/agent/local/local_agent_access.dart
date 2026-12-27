// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../ui/core/ui_core.dart';
import 'local_agent_storage.dart';

String localAccessLabel(LocalAccess access) =>
    access == LocalAccess.execute ? '可执行 · Shell' : access.label;

const localShellNotice =
    '任意 Shell 命令可修改或删除项目文件。批准整条命令后不会逐个文件再确认。命令不能联网，输出经服务端发给模型。退出码非零、停止或超时都不会回滚。';

/// Keep the scope visible inside the permission menu, before selection.
class LocalAccessMenu extends StatelessWidget {
  const LocalAccessMenu({
    super.key,
    required this.value,
    required this.enabled,
    required this.shellAvailable,
    required this.onChanged,
  });

  final LocalAccess value;
  final bool enabled;
  final bool shellAvailable;
  final ValueChanged<LocalAccess> onChanged;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final color = enabled ? da.ink : da.ink3;
    return DaPopupMenuButton<LocalAccess>(
      // Dispose any open menu if the probe or the active turn has changed.
      key: ValueKey((shellAvailable, enabled)),
      enabled: enabled,
      tooltip: '项目权限',
      menuConstraints: const BoxConstraints(maxWidth: 324),
      borderRadius: da.borderRadiusControl,
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final access in [LocalAccess.read, LocalAccess.edit])
          daPopupMenuItem(
            context,
            value: access,
            label: access.label,
            selected: value == access,
          ),
        if (shellAvailable)
          PopupMenuItem(
            value: LocalAccess.execute,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '可执行 · 任意 Shell（/bin/sh）',
                        style: da.uiTextStyle(fontSize: 13.5, color: da.ink),
                      ),
                    ),
                    if (value == LocalAccess.execute)
                      Icon(LucideIcons.check, size: 15, color: da.accentFg),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '每条命令需单独确认。$localShellNotice',
                  style: da.uiTextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: da.accentFg,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        constraints: const BoxConstraints(minWidth: 88),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: da.well,
          borderRadius: da.borderRadiusControl,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                localAccessLabel(value),
                style: da.uiTextStyle(fontSize: 12.5, color: color),
              ),
            ),
            const SizedBox(width: 6),
            Icon(LucideIcons.chevronsUpDown, size: 12.5, color: da.ink3),
          ],
        ),
      ),
    );
  }
}

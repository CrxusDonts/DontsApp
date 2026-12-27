// Uses the same popup and icon treatments as the composer and history.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../platform/window_chrome.dart';
import '../../ui/core/ui_core.dart';

enum AgentExecutionPlace {
  cloud('云端', '知识库和定时任务', LucideIcons.cloud),
  local('本机', '电脑上的文件和命令', LucideIcons.laptop);

  const AgentExecutionPlace(this.label, this.tools, this.icon);
  final String label, tools;
  final IconData icon;

  static AgentExecutionPlace? of(Map<String, dynamic> row) {
    final value = row['_place'];
    return value is AgentExecutionPlace ? value : null;
  }
}

/// Sidebar and quick-resume rows share presentation keys. Keep real IDs in
/// typed destinations, so even identical IDs in the two stores never collide.
class AgentWorkspaceHistory {
  AgentWorkspaceHistory({
    required List<Map<String, dynamic>> cloud,
    required List<Map<String, dynamic>>? local,
    required String? selected,
    required bool localSelected,
  }) {
    void add(Map<String, dynamic> row, AgentExecutionPlace place) {
      final id = row['id'] as String;
      final key = local == null ? id : '${place.name}:$id';
      targets[key] = (id: id, place: place);
      if (id == selected &&
          localSelected == (place == AgentExecutionPlace.local)) {
        selectedKey = key;
      }
      items.add(
        local == null
            ? row
            : {
                'id': key,
                '_place': place,
                'title': row['title'],
                'updatedAt': row['updatedAt'],
                'attention': ?row['attention'],
                'unavailable': ?row['unavailable'],
              },
      );
    }

    for (final row in cloud) {
      add(row, AgentExecutionPlace.cloud);
    }
    if (local != null) {
      for (final row in local) {
        add(row, AgentExecutionPlace.local);
      }
    }
  }

  final items = <Map<String, dynamic>>[];
  final targets = <String, ({AgentExecutionPlace place, String id})>{};
  String? selectedKey;
}

class AgentExecutionPicker extends StatelessWidget {
  const AgentExecutionPicker({
    super.key,
    required this.place,
    required this.onChanged,
  });

  final AgentExecutionPlace place;
  final ValueChanged<AgentExecutionPlace> onChanged;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return DaPopupMenuButton<AgentExecutionPlace>(
      tooltip: '执行位置',
      key: const ValueKey('agent-execution-picker'),
      padding: EdgeInsets.zero,
      borderRadius: da.borderRadiusRibbon,
      onSelected: (next) {
        if (place != next) onChanged(next);
      },
      itemBuilder: (context) => [
        daPopupMenuHeader(context, '新对话的执行位置'),
        for (final choice in AgentExecutionPlace.values)
          daPopupMenuItem(
            context,
            key: ValueKey('agent-execute-${choice.name}'),
            value: choice,
            label: '${choice.label} · ${choice.tools}',
            icon: choice.icon,
            selected: place == choice,
          ),
      ],
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            Icon(place.icon, size: 15, color: da.ink2),
            Text(
              place.label,
              style: da.uiTextStyle(fontSize: 13, color: da.ink),
            ),
            Icon(LucideIcons.chevronDown, size: 12, color: da.fgMuted),
          ],
        ),
      ),
    );
  }
}

/// Existing conversations stay on their host. The heading can offer a new
/// conversation elsewhere without forwarding messages or workspace grants.
class AgentExecutionLabel extends StatelessWidget {
  const AgentExecutionLabel(
    this.place, {
    super.key,
    this.iconOnly = false,
    this.onCreateElsewhere,
  });

  final AgentExecutionPlace place;
  final bool iconOnly;
  final VoidCallback? onCreateElsewhere;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        Icon(place.icon, size: 14, color: da.fgMuted),
        if (!iconOnly)
          Text(
            place.label,
            style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
          ),
        if (onCreateElsewhere != null)
          Icon(LucideIcons.chevronDown, size: 12, color: da.fgMuted),
      ],
    );
    final create = onCreateElsewhere;
    if (create == null) {
      return Tooltip(message: '在${place.label}执行', child: label);
    }
    final other = place == AgentExecutionPlace.cloud
        ? AgentExecutionPlace.local
        : AgentExecutionPlace.cloud;
    return DaPopupMenuButton<AgentExecutionPlace>(
      key: const ValueKey('agent-conversation-place'),
      tooltip: '在${place.label}执行',
      borderRadius: da.borderRadiusRibbon,
      padding: EdgeInsets.zero,
      itemBuilder: (context) => [
        daPopupMenuItem(
          context,
          value: other,
          icon: other.icon,
          label: '新建${other.label}对话',
        ),
      ],
      onSelected: (_) => create(),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: label,
      ),
    );
  }
}

class AgentConversationHeading extends StatelessWidget {
  const AgentConversationHeading({
    super.key,
    required this.title,
    required this.place,
    this.onCreateElsewhere,
    this.compact = false,
    this.muted = false,
    this.actions,
  });

  final String title;
  final AgentExecutionPlace? place;
  final VoidCallback? onCreateElsewhere;
  final bool compact, muted;
  final List<Widget> Function(BoxConstraints)? actions;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return WindowDragArea(
      child: LayoutBuilder(
        builder: (_, bounds) => Row(
          children: [
            if (place case final host? when bounds.maxWidth > 132) ...[
              AgentExecutionLabel(
                host,
                iconOnly: bounds.maxWidth < 240,
                onCreateElsewhere: onCreateElsewhere,
              ),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: da.uiTextStyle(
                    fontSize: compact ? 14.5 : 13.5,
                    fontWeight: FontWeight.w600,
                    color: muted ? da.fgMuted : da.fg,
                  ),
                ),
              ),
            ),
            ...?actions?.call(bounds),
          ],
        ),
      ),
    );
  }
}

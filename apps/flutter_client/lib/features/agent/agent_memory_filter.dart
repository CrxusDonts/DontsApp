// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_soft_theme.dart';

class AgentMemoryFilter extends StatelessWidget {
  const AgentMemoryFilter({
    super.key,
    required this.controller,
    required this.linkedOnly,
    required this.enabled,
    required this.matched,
    required this.total,
    required this.capacity,
    required this.onSearch,
    required this.onToggle,
  });

  final TextEditingController controller;
  final bool linkedOnly, enabled;
  final int matched, total, capacity;
  final VoidCallback onSearch, onToggle;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final hasQuery = controller.text.trim().isNotEmpty;
    final search = ShadInput(
      key: const ValueKey('agent-memory-search-input'),
      controller: controller,
      enabled: enabled,
      autocorrect: false,
      placeholder: const Text('搜索记忆…'),
      leading: Icon(LucideIcons.search, size: 14, color: da.ink2),
      trailing: hasQuery
          ? AgentSoftIconButton(
              tooltip: '清空搜索',
              icon: LucideIcons.x,
              size: 24,
              iconSize: 14,
              onPressed: enabled
                  ? () {
                      controller.clear();
                      onSearch();
                    }
                  : null,
            )
          : null,
      onChanged: (_) => onSearch(),
    );
    final controls = Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          selected: linkedOnly,
          child: TextButton.icon(
            onPressed: enabled ? onToggle : null,
            style: TextButton.styleFrom(
              foregroundColor: linkedOnly ? da.accentFg : da.ink2,
              backgroundColor: linkedOnly ? da.accentSoft : da.well,
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: Icon(
              linkedOnly ? LucideIcons.check : LucideIcons.link,
              size: 14,
            ),
            label: const Text('有来源对话'),
          ),
        ),
        Text(
          linkedOnly || hasQuery
              ? '匹配 $matched / $total 条'
              : '$total / $capacity 条',
          key: const ValueKey('agent-memory-count'),
          style: da.tabularTextStyle(fontSize: 12, color: da.ink2),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < 460
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [search, const SizedBox(height: 8), controls],
              )
            : Row(
                children: [
                  Expanded(child: search),
                  const SizedBox(width: 12),
                  controls,
                ],
              ),
      ),
    );
  }
}

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import 'agent_soft_theme.dart';
import 'agent_quick_menu.dart';
import 'agent_slash_commands.dart';

class AgentComposerQuickResults extends StatelessWidget {
  const AgentComposerQuickResults({
    super.key,
    required this.quick,
    required this.documentId,
    required this.captureId,
    required this.selectedDocuments,
    required this.selectedCaptures,
    required this.selectedSkills,
    required this.onSelect,
  });

  final AgentQuickMenu quick;
  final String? documentId, captureId;
  final Map<String, String> selectedDocuments, selectedCaptures, selectedSkills;
  final ValueChanged<QuickItem> onSelect;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: quick,
    builder: (context, child) => quick.trigger == null
        ? const SizedBox.shrink()
        : _buildResults(context),
  );

  Widget _buildSectionHeader(DaTokens da, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 3),
    child: Text(
      title,
      textAlign: TextAlign.start,
      style: da.uiTextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: da.ink2,
      ),
    ),
  );

  Widget _buildItemRow(
    BuildContext context, {
    required QuickItem item,
    required int index,
    required bool compact,
  }) {
    final da = context.da;
    final active = index == quick.active && !item.disabled;
    final isCommand = item.kind == 'command';
    final attached = item.kind == 'document'
        ? selectedDocuments.containsKey(item.id) || documentId == item.id
        : item.kind == 'capture'
        ? selectedCaptures.containsKey(item.id) || captureId == item.id
        : item.kind == 'skill'
        ? selectedSkills.containsKey(item.id)
        : false;

    final iconData = switch (item.kind) {
      'command' => agentSlashCommandIcon(item.id),
      'skill' => LucideIcons.sparkles,
      'capture' => LucideIcons.inbox,
      _ => LucideIcons.fileText,
    };
    final iconColor = item.disabled
        ? da.ink3
        : active
        ? da.accentFg
        : da.ink2;

    return _QuickResultHighlight(
      active: active,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        child: Material(
          color: active ? da.well : Colors.transparent,
          borderRadius: da.borderRadiusRibbon,
          child: InkWell(
            key: isCommand ? ValueKey('agent-quick-command-${item.id}') : null,
            borderRadius: da.borderRadiusRibbon,
            onTap: item.disabled ? null : () => onSelect(item),
            child: Container(
              constraints: BoxConstraints(minHeight: compact ? 44 : 0),
              padding: EdgeInsets.symmetric(
                horizontal: 10,
                vertical: compact ? 10 : 7,
              ),
              child: Row(
                children: <Widget>[
                  Icon(iconData, size: 15, color: iconColor),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: isCommand
                                    ? da.monoTextStyle(
                                        fontSize: 12.5,
                                        fontWeight: active
                                            ? FontWeight.w500
                                            : FontWeight.w400,
                                        color: item.disabled
                                            ? da.ink3
                                            : da.ink,
                                      )
                                    : da.uiTextStyle(
                                        fontSize: 13,
                                        fontWeight: active
                                            ? FontWeight.w500
                                            : FontWeight.w400,
                                        color: item.disabled
                                            ? da.ink3
                                            : da.ink,
                                      ),
                              ),
                            ),
                            if (isCommand &&
                                !item.disabled &&
                                item.badge != null &&
                                item.badge!.isNotEmpty) ...<Widget>[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: da.well,
                                  borderRadius: da.borderRadiusRibbon,
                                ),
                                child: Text(
                                  item.badge!,
                                  style: da.uiTextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                    color: da.ink2,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (item.description.isNotEmpty)
                          Text(
                            item.description,
                            maxLines: isCommand && item.disabled ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: da.uiTextStyle(
                              fontSize: 11.5,
                              color: item.disabled ? da.ink3 : da.ink2,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (attached) ...<Widget>[
                    const SizedBox(width: 8),
                    Text(
                      '已挂载',
                      style: da.uiTextStyle(fontSize: 11, color: da.ink2),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResults(BuildContext context) {
    final da = context.da;
    final compact = isCompactViewport(context);
    final touch =
        compact ||
        const {
          TargetPlatform.android,
          TargetPlatform.iOS,
        }.contains(Theme.of(context).platform);
    final viewport = MediaQuery.sizeOf(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final availableHeight = (viewport.height - keyboardInset).clamp(
      0.0,
      viewport.height,
    );
    final listMaxHeight = compact
        ? (availableHeight * 0.28).clamp(96.0, 168.0)
        : 224.0;
    final isSlashMode = quick.trigger?.mode == QuickMode.skill;
    final commandEntries = <(int index, QuickItem item)>[];
    final skillEntries = <(int index, QuickItem item)>[];
    for (var i = 0; i < quick.items.length; i++) {
      final item = quick.items[i];
      if (item.kind == 'command') {
        commandEntries.add((i, item));
      } else {
        skillEntries.add((i, item));
      }
    }
    final hasCommands = commandEntries.isNotEmpty;
    final hasSkills = skillEntries.isNotEmpty;
    final activeItem =
        quick.items.isNotEmpty &&
            quick.active >= 0 &&
            quick.active < quick.items.length
        ? quick.items[quick.active]
        : null;
    final footerHint = activeItem?.kind == 'command'
        ? '↑↓ 选择 · Enter / Tab 补全命令 · Esc 关闭'
        : '↑↓ 选择 · Enter 挂载 · Esc 关闭';

    return Container(
      decoration: da.agentPanel(floating: true),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (quick.loading && !hasCommands)
            Semantics(
              label: '正在搜索',
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: DaSkeleton(
                    enabled: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          height: 12,
                          width: 180,
                          decoration: BoxDecoration(
                            color: da.line,
                            borderRadius: da.borderRadiusMenuItem,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 12,
                          width: 120,
                          decoration: BoxDecoration(
                            color: da.line,
                            borderRadius: da.borderRadiusMenuItem,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else if (quick.error != null && !hasCommands)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                '未能读取列表，请稍后重试。',
                style: da.uiTextStyle(fontSize: 12.5, color: da.danger),
              ),
            )
          else if (quick.items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                '没有匹配结果',
                style: da.uiTextStyle(fontSize: 12.5, color: da.fgMuted),
              ),
            )
          else if (isSlashMode)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: listMaxHeight),
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (hasCommands) ...<Widget>[
                      _buildSectionHeader(da, '命令'),
                      for (final entry in commandEntries)
                        _buildItemRow(
                          context,
                          item: entry.$2,
                          index: entry.$1,
                          compact: compact,
                        ),
                    ],
                    if (hasCommands &&
                        (hasSkills ||
                            quick.loading ||
                            quick.skillError != null))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Divider(
                          height: 0.5,
                          thickness: 0.5,
                          color: da.hairline,
                        ),
                      ),
                    if (hasSkills) ...<Widget>[
                      _buildSectionHeader(da, '技能'),
                      for (final entry in skillEntries)
                        _buildItemRow(
                          context,
                          item: entry.$2,
                          index: entry.$1,
                          compact: compact,
                        ),
                    ] else if (hasCommands && quick.loading) ...<Widget>[
                      _buildSectionHeader(da, '技能'),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                        child: Text(
                          '正在读取技能…',
                          style: da.uiTextStyle(fontSize: 11.5, color: da.ink3),
                        ),
                      ),
                    ] else if (hasCommands &&
                        quick.skillError != null) ...<Widget>[
                      _buildSectionHeader(da, '技能'),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                        child: Text(
                          '未能读取技能列表',
                          style: da.uiTextStyle(fontSize: 11.5, color: da.ink3),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: listMaxHeight),
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var index = 0; index < quick.items.length; index++)
                      _buildItemRow(
                        context,
                        item: quick.items[index],
                        index: index,
                        compact: compact,
                      ),
                  ],
                ),
              ),
            ),
          if (!touch)
            Container(
              decoration: BoxDecoration(
                color: da.well.withValues(alpha: 0.5),
                border: Border(top: BorderSide(color: da.hairline, width: 0.5)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              child: Text(
                footerHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: da.uiTextStyle(fontSize: 11, color: da.ink3),
              ),
            ),
        ],
      ),
    );
  }
}

class _QuickResultHighlight extends StatefulWidget {
  const _QuickResultHighlight({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<_QuickResultHighlight> createState() => _QuickResultHighlightState();
}

class _QuickResultHighlightState extends State<_QuickResultHighlight> {
  @override
  void didUpdateWidget(_QuickResultHighlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.active) return;
        Scrollable.ensureVisible(context, alignment: .5);
      });
    }
  }

  @override
  Widget build(BuildContext context) =>
      Semantics(selected: widget.active, child: widget.child);
}

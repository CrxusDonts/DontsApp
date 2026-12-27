// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import 'agent_excerpt.dart';
import 'agent_mobile_layout.dart';
import 'agent_slash_commands.dart';
import 'agent_ui_kit.dart';

class TurnPresenceFade extends StatefulWidget {
  const TurnPresenceFade({super.key, required this.child});

  final Widget child;

  @override
  State<TurnPresenceFade> createState() => _TurnPresenceFadeState();
}

class _TurnPresenceFadeState extends State<TurnPresenceFade> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (value) => setState(() => _focused = value),
        child: AnimatedOpacity(
          opacity: _hovered || _focused ? 1.0 : 0.75,
          duration: DaMotion.fadeFastOf(context),
          child: widget.child,
        ),
      ),
    );
  }
}

class AnswerActionPill extends StatelessWidget {
  const AnswerActionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.hovered,
    this.busy = false,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final bool hovered;
  final bool busy;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final touch = agentUsesTouchUi(context) || isCompactViewport(context);
    final height = touch ? 36.0 : 28.0;
    final fg = !enabled
        ? da.fgFaint
        : hovered
        ? da.fg
        : da.fgMuted;
    return Semantics(
      button: true,
      enabled: enabled,
      label: busy ? '$label，正在处理' : label,
      excludeSemantics: true,
      child: DaAnimatedSurface(
        duration: DaMotion.fadeFastOf(context),
        curve: DaMotion.tactileCurve,
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: hovered && enabled ? da.hover : Colors.transparent,
          borderRadius: da.borderRadiusRibbon,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (busy)
              DaSpinner(size: 13, color: da.accentFg, label: '正在处理')
            else
              Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: da.uiTextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: fg,
              ),
            ),
            const SizedBox(width: 2),
            Icon(LucideIcons.chevronDown, size: 12, color: fg),
          ],
        ),
      ),
    );
  }
}

enum _SaveActionKind {
  saveCapture,
  createPage,
  insertCursor,
  insertAppend,
  insertReplace,
}

class AnswerSaveMenu extends StatefulWidget {
  const AnswerSaveMenu({
    super.key,
    required this.taskId,
    required this.savedCapture,
    required this.savingCapture,
    required this.createdPage,
    required this.busy,
    required this.canOpenPage,
    required this.canInsert,
    required this.canReplace,
    required this.onSaveCapture,
    required this.onCreateOrOpenPage,
    required this.onInsert,
  });

  final String taskId;
  final bool savedCapture;
  final bool savingCapture;
  final bool createdPage;
  final bool busy;
  final bool canOpenPage;
  final bool canInsert;
  final bool canReplace;
  final VoidCallback onSaveCapture;
  final VoidCallback? onCreateOrOpenPage;
  final ValueChanged<AgentInsertMode>? onInsert;

  @override
  State<AnswerSaveMenu> createState() => _AnswerSaveMenuState();
}

class _AnswerSaveMenuState extends State<AnswerSaveMenu> {
  bool _hovered = false;

  void _handleAction(_SaveActionKind action) {
    switch (action) {
      case _SaveActionKind.saveCapture:
        widget.onSaveCapture();
      case _SaveActionKind.createPage:
        widget.onCreateOrOpenPage?.call();
      case _SaveActionKind.insertCursor:
        widget.onInsert?.call(AgentInsertMode.cursor);
      case _SaveActionKind.insertAppend:
        widget.onInsert?.call(AgentInsertMode.append);
      case _SaveActionKind.insertReplace:
        widget.onInsert?.call(AgentInsertMode.replace);
    }
  }

  List<({Key? key, _SaveActionKind action, IconData icon, String label})>
  _baseItems() => [
    (
      key: ValueKey('agent-answer-save-capture-${widget.taskId}'),
      action: _SaveActionKind.saveCapture,
      icon: widget.savedCapture ? LucideIcons.externalLink : LucideIcons.inbox,
      label: widget.savingCapture
          ? '保存中…'
          : widget.savedCapture
          ? '查看卡片'
          : '存为收集卡片',
    ),
    if (widget.canOpenPage)
      (
        key: ValueKey('agent-answer-save-page-${widget.taskId}'),
        action: _SaveActionKind.createPage,
        icon: widget.createdPage
            ? LucideIcons.externalLink
            : LucideIcons.filePlus2,
        label: widget.createdPage ? '打开新页' : '存为新页',
      ),
  ];

  List<({Key? key, _SaveActionKind action, IconData icon, String label})>
  _insertItems() => [
    if (widget.canInsert) ...[
      (
        key: ValueKey('agent-answer-insert-cursor-${widget.taskId}'),
        action: _SaveActionKind.insertCursor,
        icon: LucideIcons.cornerDownLeft,
        label: '插入光标',
      ),
      (
        key: ValueKey('agent-answer-insert-append-${widget.taskId}'),
        action: _SaveActionKind.insertAppend,
        icon: LucideIcons.arrowDownToLine,
        label: '追加文末',
      ),
      if (widget.canReplace)
        (
          key: ValueKey('agent-answer-insert-replace-${widget.taskId}'),
          action: _SaveActionKind.insertReplace,
          icon: LucideIcons.replace,
          label: '替换选区',
        ),
    ],
  ];

  Future<void> _openCompactSheet(BuildContext context) async {
    final base = _baseItems();
    final insert = _insertItems();
    final chosen = await showAgentAdaptiveSheet<_SaveActionKind>(
      context: context,
      title: '保存到',
      contentPadding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
      builder: (sheetContext) {
        final da = sheetContext.da;
        Widget buildTile(
          ({Key? key, _SaveActionKind action, IconData icon, String label})
          item,
        ) => ListTile(
          key: item.key,
          dense: true,
          shape: RoundedRectangleBorder(borderRadius: da.borderRadiusRibbon),
          leading: Icon(item.icon, size: 16, color: da.ink2),
          title: Text(
            item.label,
            style: da.uiTextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: da.ink,
            ),
          ),
          onTap: () => Navigator.of(sheetContext).pop(item.action),
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final item in base) buildTile(item),
            if (insert.isNotEmpty) ...<Widget>[
              Divider(height: 12, thickness: 0.5, color: da.hairline),
              for (final item in insert) buildTile(item),
            ],
          ],
        );
      },
    );
    if (chosen != null) _handleAction(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final buttonKey = ValueKey('agent-answer-save-${widget.taskId}');
    final enabled = !widget.busy;
    final pill = AnswerActionPill(
      icon: LucideIcons.bookmarkPlus,
      label: '保存到',
      hovered: _hovered,
      busy: widget.busy,
      enabled: enabled,
    );
    if (agentUsesTouchUi(context) || isCompactViewport(context)) {
      return Tooltip(
        message: '保存到',
        child: InkWell(
          key: buttonKey,
          borderRadius: da.borderRadiusRibbon,
          hoverColor: Colors.transparent,
          onTap: enabled ? () => _openCompactSheet(context) : null,
          child: pill,
        ),
      );
    }
    final base = _baseItems();
    final insert = _insertItems();
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Theme(
        data: Theme.of(context).copyWith(hoverColor: Colors.transparent),
        child: DaPopupMenuButton<_SaveActionKind>(
          key: buttonKey,
          tooltip: '保存到',
          padding: EdgeInsets.zero,
          enabled: enabled,
          onSelected: _handleAction,
          itemBuilder: (menuContext) => <PopupMenuEntry<_SaveActionKind>>[
            for (final item in base)
              daPopupMenuItem<_SaveActionKind>(
                menuContext,
                key: item.key,
                value: item.action,
                icon: item.icon,
                label: item.label,
              ),
            if (insert.isNotEmpty) ...<PopupMenuEntry<_SaveActionKind>>[
              daPopupMenuDivider(menuContext),
              for (final item in insert)
                daPopupMenuItem<_SaveActionKind>(
                  menuContext,
                  key: item.key,
                  value: item.action,
                  icon: item.icon,
                  label: item.label,
                ),
            ],
          ],
          child: pill,
        ),
      ),
    );
  }
}

class AnswerVisualizeButton extends StatefulWidget {
  const AnswerVisualizeButton({
    super.key,
    required this.taskId,
    required this.markdown,
    required this.onSelect,
  });

  final String taskId;
  final String markdown;
  final void Function(String id, String prompt) onSelect;

  @override
  State<AnswerVisualizeButton> createState() => _AnswerVisualizeButtonState();
}

class _AnswerVisualizeButtonState extends State<AnswerVisualizeButton> {
  bool _hovered = false;

  Iterable<AgentAnswerVisualizeOption> get _options =>
      agentAnswerVisualizeOptions.where(
        (option) => option.id != 'widget' || widget.markdown.trim().isNotEmpty,
      );

  String _prompt(AgentAnswerVisualizeOption option) {
    if (option.id != 'widget') return option.prompt;
    final text = widget.markdown.trim();
    final runes = text.runes;
    const limit = 6000;
    final excerpt = runes.length > limit
        ? '${String.fromCharCodes(runes.take(limit))}\n（回答节选）'
        : text;
    return expandAgentVisualSlashPrompt('widget', '请根据这条回答生成演示。\n\n$excerpt');
  }

  void _select(String id) {
    final option = agentAnswerVisualizeOptions.firstWhere(
      (item) => item.id == id,
    );
    widget.onSelect(id, _prompt(option));
  }

  Future<void> _openCompactSheet(BuildContext context) async {
    final chosen = await showAgentAdaptiveSheet<String>(
      context: context,
      title: '转为图解',
      contentPadding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
      builder: (sheetContext) {
        final da = sheetContext.da;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final option in _options)
              ListTile(
                key: ValueKey('agent-answer-visualize-option-${option.id}'),
                dense: true,
                shape: RoundedRectangleBorder(
                  borderRadius: da.borderRadiusRibbon,
                ),
                leading: Icon(option.icon, size: 16, color: da.accentFg),
                title: Text(
                  option.label,
                  style: da.uiTextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: da.ink,
                  ),
                ),
                subtitle: Text(
                  option.description,
                  style: da.uiTextStyle(fontSize: 12, color: da.ink2),
                ),
                onTap: () => Navigator.of(sheetContext).pop(option.id),
              ),
          ],
        );
      },
    );
    if (chosen != null) _select(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final buttonKey = ValueKey('agent-answer-visualize-${widget.taskId}');
    final pill = AnswerActionPill(
      icon: LucideIcons.sparkles,
      label: '转为图解',
      hovered: _hovered,
    );
    if (agentUsesTouchUi(context) || isCompactViewport(context)) {
      return Tooltip(
        message: '将本回答转为图解',
        child: InkWell(
          key: buttonKey,
          borderRadius: da.borderRadiusRibbon,
          hoverColor: Colors.transparent,
          onTap: () => _openCompactSheet(context),
          child: pill,
        ),
      );
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Theme(
        data: Theme.of(context).copyWith(hoverColor: Colors.transparent),
        child: DaPopupMenuButton<String>(
          key: buttonKey,
          tooltip: '将本回答转为图解',
          padding: EdgeInsets.zero,
          onSelected: _select,
          itemBuilder: (menuContext) => <PopupMenuEntry<String>>[
            for (final option in _options)
              daPopupMenuItem<String>(
                menuContext,
                value: option.id,
                icon: option.icon,
                label: option.label,
              ),
          ],
          child: pill,
        ),
      ),
    );
  }
}

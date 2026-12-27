// Shares Flutter Material InkWell/TextField semantics with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_execution_place.dart';
import 'agent_status_tag.dart';
import 'agent_protocol.dart';

class AgentConversationSearchField extends StatelessWidget {
  const AgentConversationSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.touch = false,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return TextField(
      controller: controller,
      onChanged: onChanged,
      style: da.uiTextStyle(fontSize: touch ? 13.5 : 12.5, color: da.fg),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: da.surface,
        contentPadding: EdgeInsets.symmetric(
          horizontal: touch ? 10 : 8,
          vertical: touch ? 10 : 7.5,
        ),
        prefixIcon: Icon(
          LucideIcons.search,
          size: touch ? 15 : 14,
          color: da.fgFaint,
        ),
        prefixIconConstraints: BoxConstraints(
          minWidth: touch ? 34 : 30,
          minHeight: touch ? 36 : 28,
        ),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清空搜索',
                padding: EdgeInsets.zero,
                constraints: BoxConstraints(
                  minWidth: touch ? 36 : 26,
                  minHeight: touch ? 36 : 26,
                ),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
                icon: Icon(LucideIcons.x, size: 13, color: da.fgFaint),
              ),
        hintText: touch ? '搜索历史对话…' : '搜索会话',
        hintStyle: da.uiTextStyle(
          fontSize: touch ? 13.5 : 12.5,
          color: da.fgFaint,
        ),
        border: OutlineInputBorder(
          borderRadius: da.borderRadiusRibbon,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: da.borderRadiusRibbon,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: da.borderRadiusRibbon,
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

class AgentConversationDateGroupHeader extends StatefulWidget {
  const AgentConversationDateGroupHeader({
    super.key,
    required this.label,
    required this.count,
    required this.expanded,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool expanded;
  final VoidCallback onTap;

  @override
  State<AgentConversationDateGroupHeader> createState() =>
      _AgentConversationDateGroupHeaderState();
}

class _AgentConversationDateGroupHeaderState
    extends State<AgentConversationDateGroupHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: DaPressFeedback(
        variant: DaPressVariant.row,
        onTap: widget.onTap,
        onHoverChanged: (v) => setState(() => _hovered = v),
        child: DaAnimatedSurface(
          duration: DaMotion.fadeFastOf(context),
          curve: DaMotion.snappyCurve,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          decoration: BoxDecoration(
            color: _hovered ? da.hover : Colors.transparent,
            borderRadius: da.borderRadiusMenuItem,
          ),
          child: Row(
            children: <Widget>[
              DaDisclosureChevron(
                expanded: widget.expanded,
                size: 13,
                color: da.fgFaint,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  widget.label,
                  style: da.uiTextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: da.fgMuted,
                  ),
                ),
              ),
              Text(
                '${widget.count}',
                style: da.tabularTextStyle(fontSize: 11, color: da.ink3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AgentConversationTile extends StatefulWidget {
  const AgentConversationTile({
    super.key,
    required this.touch,
    required this.conversation,
    required this.selected,
    required this.onSelect,
    required this.onLocateAttention,
    this.onDelete,
  });

  final Map<String, dynamic> conversation;
  final bool selected, touch;
  final VoidCallback onSelect;
  final ValueChanged<Map<String, dynamic>> onLocateAttention;
  final VoidCallback? onDelete;

  @override
  State<AgentConversationTile> createState() => _AgentConversationTileState();
}

class _AgentConversationTileState extends State<AgentConversationTile> {
  bool _menuFocused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final selected = widget.selected;
    final attention = agentList(widget.conversation['attention']);
    final distinctLocatable = <Map<String, dynamic>>[];
    final seenTargets = <String>{};
    for (final item in attention) {
      final taskId = item['taskId'];
      if (taskId is! String || taskId.isEmpty) continue;
      final key = '$taskId|${item['kind'] ?? ''}|${item['proposalId'] ?? ''}';
      if (seenTargets.add(key)) {
        distinctLocatable.add(item);
      }
    }
    final showDisambiguationList = distinctLocatable.length > 1;
    final singleItem = !showDisambiguationList && attention.length == 1
        ? attention.first
        : null;
    final pendingApprovals = attention
        .where((item) => item['kind'] == 'approval')
        .length;
    final hasRunning = attention.any(
      (item) => item['kind'] != 'approval' && item['status'] != 'queued',
    );

    Widget buildInlineStatus() {
      if (singleItem != null) {
        final isApproval = singleItem['kind'] == 'approval';
        final isQueued = singleItem['status'] == 'queued';
        final isResumable = singleItem['status'] == 'resumable';
        final label = isApproval
            ? '待确认'
            : isResumable
            ? '待恢复'
            : isQueued
            ? '排队中'
            : '处理中';
        final title = '${singleItem['title'] ?? ''}'.trim();
        final tooltip = title.isEmpty ? label : '$label · $title';
        final Widget indicator = isApproval || isResumable
            ? AgentStatusTag(
                label: label,
                tone: isApproval ? DaStatusTone.warning : DaStatusTone.neutral,
                showDot: true,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              )
            : isQueued
            ? DaBreathingDot(color: da.fgMuted, size: 6.5)
            : DaSpinner(color: da.accentFg);
        final canLocate = singleItem['taskId'] is String;
        return Tooltip(
          message: tooltip,
          child: canLocate
              ? DaPressFeedback(
                  variant: DaPressVariant.capsule,
                  onTap: () => widget.onLocateAttention(singleItem),
                  child: Container(
                    constraints: BoxConstraints(
                      minHeight: widget.touch ? 48 : 0,
                    ),
                    padding: isApproval || isResumable
                        ? EdgeInsets.zero
                        : const EdgeInsets.all(4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      widthFactor: 1,
                      heightFactor: 1,
                      child: indicator,
                    ),
                  ),
                )
              : indicator,
        );
      }
      if (pendingApprovals > 0) {
        return AgentStatusTag(
          label: '$pendingApprovals',
          tone: DaStatusTone.warning,
          showDot: true,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        );
      }
      if (hasRunning) {
        return DaSpinner(color: da.accentFg, label: '执行中');
      }
      return DaBreathingDot(color: da.fgMuted, size: 6.5);
    }

    final tileRadius = showDisambiguationList
        ? da.borderRadiusTile
        : da.borderRadiusRibbon;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: DaAnimatedSurface(
          duration: DaMotion.fadeFastOf(context),
          curve: DaMotion.snappyCurve,
          decoration: BoxDecoration(
            color: selected
                ? da.well
                : _hovered
                ? da.hover
                : Colors.transparent,
            borderRadius: tileRadius,
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: tileRadius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                DaPressFeedback(
                  variant: DaPressVariant.row,
                  onTap: widget.onSelect,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: widget.touch ? 48 : 0,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: widget.touch ? 12 : 10,
                        vertical: widget.touch ? 8 : 5,
                      ),
                      child: Row(
                        children: <Widget>[
                          if (AgentExecutionPlace.of(widget.conversation)
                              case final place?) ...[
                            AgentExecutionLabel(place, iconOnly: true),
                            const SizedBox(width: 7),
                          ],
                          Expanded(
                            child: Text(
                              agentConversationTitle(widget.conversation),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: da.uiTextStyle(
                                fontSize: widget.touch ? 14 : 13,
                                fontWeight: selected
                                    ? FontWeight.w500
                                    : FontWeight.w400,
                                color: selected ? da.ink : da.ink2,
                              ),
                            ),
                          ),
                          if (attention.isNotEmpty) ...<Widget>[
                            const SizedBox(width: 6),
                            buildInlineStatus(),
                          ],
                          if (widget.onDelete case final onDelete?) ...<Widget>[
                            const SizedBox(width: 2),
                            Focus(
                              canRequestFocus: false,
                              onFocusChange: (v) =>
                                  setState(() => _menuFocused = v),
                              child: AnimatedOpacity(
                                opacity:
                                    (_menuFocused ||
                                        _hovered ||
                                        selected ||
                                        widget.touch)
                                    ? 1.0
                                    : 0.0,
                                duration: _menuFocused
                                    ? Duration.zero
                                    : DaMotion.fadeFastOf(context),
                                curve: DaMotion.snappyCurve,
                                child: DaPopupMenuButton<String>(
                                  key: ValueKey(
                                    'agent-conversation-menu-${widget.conversation['id']}',
                                  ),
                                  tooltip: '对话操作',
                                  padding: EdgeInsets.zero,
                                  borderRadius: da.borderRadiusRibbon,
                                  onSelected: (value) {
                                    if (value == 'delete') onDelete();
                                  },
                                  itemBuilder: (menuContext) =>
                                      <PopupMenuEntry<String>>[
                                        daPopupMenuItem<String>(
                                          menuContext,
                                          value: 'delete',
                                          icon: LucideIcons.trash2,
                                          label: '删除对话',
                                          destructive: true,
                                        ),
                                      ],
                                  child: SizedBox(
                                    width: widget.touch ? 32 : 24,
                                    height: widget.touch ? 32 : 24,
                                    child: Center(
                                      child: Icon(
                                        LucideIcons.ellipsis,
                                        size: widget.touch ? 16 : 14,
                                        color: da.ink2,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (showDisambiguationList)
                  for (final target in distinctLocatable)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                      child: DaPressFeedback(
                        variant: DaPressVariant.row,
                        onTap: () => widget.onLocateAttention(target),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3.5,
                          ),
                          decoration: BoxDecoration(
                            color: target['kind'] == 'approval'
                                ? da.accentSoft
                                : da.glassSolid,
                            borderRadius: da.borderRadiusRibbon,
                          ),
                          child: Row(
                            children: <Widget>[
                              if (target['kind'] != 'approval' &&
                                  target['status'] != 'queued')
                                DaSpinner(color: da.accentFg)
                              else
                                DaBreathingDot(
                                  color: target['kind'] == 'approval'
                                      ? da.accentFg
                                      : da.fgMuted,
                                  size: 6,
                                ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  target['kind'] == 'approval'
                                      ? '待你确认 · ${target['title'] ?? ''}'
                                      : target['status'] == 'queued'
                                      ? '排队中 · ${target['title'] ?? ''}'
                                      : '处理中 · ${target['title'] ?? ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: da.uiTextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: target['kind'] == 'approval'
                                        ? da.accentFg
                                        : da.fgMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AgentSidebarActionRow extends StatefulWidget {
  const AgentSidebarActionRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  State<AgentSidebarActionRow> createState() => _AgentSidebarActionRowState();
}

class _AgentSidebarActionRowState extends State<AgentSidebarActionRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final bg = widget.selected
        ? da.well
        : _hovered
        ? da.hover
        : Colors.transparent;
    final iconColor = widget.selected ? da.amber : da.ink2;
    final labelColor = widget.selected || _hovered ? da.ink : da.ink2;
    final overlayDuration = DaMotion.fadeOverlayOf(context);
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: DaPressFeedback(
        variant: DaPressVariant.row,
        onTap: widget.onTap,
        onHoverChanged: (v) => setState(() => _hovered = v),
        child: DaAnimatedSurface(
          duration: DaMotion.fadeFastOf(context),
          curve: DaMotion.snappyCurve,
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: da.borderRadiusRibbon,
          ),
          child: Row(
            children: <Widget>[
              TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: iconColor),
                duration: overlayDuration,
                curve: DaMotion.snappyCurve,
                builder: (context, color, _) =>
                    Icon(widget.icon, size: 15, color: color ?? iconColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: labelColor),
                  duration: overlayDuration,
                  curve: DaMotion.snappyCurve,
                  builder: (context, color, _) => Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(
                      fontSize: 13.5,
                      fontWeight: widget.selected
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: color ?? labelColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

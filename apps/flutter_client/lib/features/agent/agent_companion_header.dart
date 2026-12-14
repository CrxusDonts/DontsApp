part of 'agent_conversation_header.dart';

extension _CompanionHeader on _AgentConversationHeaderState {
  Widget _buildCompanionHeader(
    BuildContext context,
    AgentConversationHeader widget,
  ) {
    final da = context.da;
    final currentTitle = _displayTitle;
    final openHistory = widget.onOpenHistory;
    final summary = _resolveOverviewSummary();
    final conversations = List<Map<String, dynamic>>.of(widget.conversations)
      ..sort(
        (a, b) =>
            '${b['updatedAt'] ?? ''}'.compareTo('${a['updatedAt'] ?? ''}'),
      );

    return LayoutBuilder(
      builder: (context, constraints) {
        final tight = constraints.maxWidth < 260;
        final iconOnlyOverview = constraints.maxWidth < 300;
        final actionSize = tight ? 24.0 : 28.0;
        final gap = tight ? 0.0 : 2.0;
        final popoverMaxWidth = (constraints.maxWidth - 20).clamp(196.0, 280.0);
        return Container(
          height: _AgentConversationHeaderState._topbarHeight,
          color: Colors.transparent,
          padding: EdgeInsets.symmetric(horizontal: tight ? 6 : 10),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: openHistory != null
                      ? SizedBox(
                          height: _AgentConversationHeaderState._topbarHeight,
                          child: _CompanionConversationTrigger(
                            key: const ValueKey(
                              'agent-companion-conversation-trigger',
                            ),
                            title: currentTitle,
                            tooltip: '会话历史',
                            onTap: openHistory,
                          ),
                        )
                      : ShadPopover(
                          controller: _companionConversationPopover,
                          padding: const EdgeInsets.all(6),
                          popover: (_) => ConstrainedBox(
                            constraints: BoxConstraints(
                              minWidth: 196,
                              maxWidth: popoverMaxWidth,
                              maxHeight: 288,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                if (conversations.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      8,
                                      4,
                                      8,
                                      4,
                                    ),
                                    child: Text(
                                      '最近会话',
                                      style: da.uiTextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: da.fgMuted,
                                      ),
                                    ),
                                  ),
                                if (conversations.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    child: Text(
                                      '暂无历史会话',
                                      style: da.uiTextStyle(
                                        fontSize: 12,
                                        color: da.fgFaint,
                                      ),
                                    ),
                                  )
                                else
                                  Flexible(
                                    child: ListView(
                                      shrinkWrap: true,
                                      children: <Widget>[
                                        for (final conv in conversations.take(
                                          20,
                                        ))
                                          AgentMenuOption(
                                            label:
                                                '${conv['title'] ?? '未命名会话'}',
                                            selected:
                                                conv['id'] ==
                                                widget
                                                    .snapshot
                                                    ?.conversation['id'],
                                            onTap: () {
                                              _companionConversationPopover
                                                  .hide();
                                              final id = conv['id'];
                                              if (id is String) {
                                                widget.onSelectConversation(id);
                                              }
                                            },
                                          ),
                                      ],
                                    ),
                                  ),
                                Divider(
                                  height: 8,
                                  thickness: 0.5,
                                  color: da.hairline,
                                ),
                                _CompanionMenuAction(
                                  icon: LucideIcons.plus,
                                  label: '新对话',
                                  onTap: () {
                                    _companionConversationPopover.hide();
                                    widget.onCreateConversation();
                                  },
                                ),
                                _CompanionMenuAction(
                                  icon: LucideIcons.slidersHorizontal,
                                  label: 'Agent 设置',
                                  onTap: () {
                                    _companionConversationPopover.hide();
                                    widget.onSettings();
                                  },
                                ),
                              ],
                            ),
                          ),
                          child: _CompanionConversationTrigger(
                            key: const ValueKey(
                              'agent-companion-conversation-trigger',
                            ),
                            title: currentTitle,
                            onTap: _companionConversationPopover.toggle,
                          ),
                        ),
                ),
              ),
              if (widget.onRenameConversation != null)
                _renameButton(width: actionSize),
              if (widget.onDeleteConversation != null)
                DaPopupMenuButton<String>(
                  key: const ValueKey('agent-companion-header-more'),
                  tooltip: '对话操作',
                  constraints: BoxConstraints(
                    minWidth: actionSize,
                    minHeight: actionSize,
                  ),
                  padding: EdgeInsets.zero,
                  icon: Icon(LucideIcons.ellipsis, size: 14, color: da.fgMuted),
                  onSelected: (action) {
                    if (action == 'delete') {
                      _companionConversationPopover.hide();
                      widget.onDeleteConversation?.call();
                    }
                  },
                  itemBuilder: (menuContext) => <PopupMenuEntry<String>>[
                    daPopupMenuItem<String>(
                      menuContext,
                      value: 'delete',
                      icon: LucideIcons.trash2,
                      label: '删除对话',
                      destructive: true,
                    ),
                  ],
                ),
              SizedBox(width: tight ? 2 : 6),
              if (summary.activeTaskCount > 0) ...<Widget>[
                _buildOverviewHub(
                  summary,
                  companion: true,
                  iconOnly: iconOnlyOverview,
                  narrowBadge: true,
                ),
                SizedBox(width: gap),
              ] else if (openHistory != null)
                WorkspaceIconButton(
                  tooltip: 'Agent 设置',
                  icon: LucideIcons.slidersHorizontal,
                  size: tight ? 26 : 32,
                  iconSize: 15,
                  onPressed: widget.onSettings,
                ),
              WorkspaceIconButton(
                tooltip: '展开为完整页',
                icon: LucideIcons.maximize2,
                size: actionSize,
                iconSize: 14,
                onPressed: widget.onExpand,
              ),
              SizedBox(width: gap),
              WorkspaceIconButton(
                tooltip: '新对话',
                icon: LucideIcons.squarePen,
                size: actionSize,
                iconSize: 14,
                onPressed: widget.onCreateConversation,
              ),
              SizedBox(width: gap),
              WorkspaceIconButton(
                tooltip: '关闭 Agent',
                icon: LucideIcons.x,
                size: actionSize,
                iconSize: 15,
                onPressed: widget.onClose,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CompanionConversationTrigger extends StatelessWidget {
  const _CompanionConversationTrigger({
    super.key,
    required this.title,
    required this.onTap,
    this.tooltip = '切换会话',
  });
  final String title, tooltip;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: TextButton(
      onPressed: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 4),
          const Icon(LucideIcons.chevronDown, size: 14),
        ],
      ),
    ),
  );
}

class _CompanionMenuAction extends StatelessWidget {
  const _CompanionMenuAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    style: TextButton.styleFrom(
      alignment: Alignment.centerLeft,
      foregroundColor: context.da.fg,
    ),
    onPressed: onTap,
    icon: Icon(icon, size: 15),
    label: Text(label),
  );
}

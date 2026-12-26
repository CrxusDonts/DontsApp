import 'dart:async';

// Shares Flutter Material InkWell/TextField semantics with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/workspace_shell.dart';
import '../../data/api_client.dart';
import '../../ui/core/ui_core.dart';
import 'agent_controller.dart';
import 'agent_conversation_list_items.dart';
import 'agent_mobile_layout.dart';
import 'agent_quick_menu.dart';
import 'agent_ui_kit.dart';

typedef AgentHistorySelection = ({String? id, Map<String, dynamic>? attention});

/// Prompts with `showDaDialog` to confirm deleting an Agent conversation.
Future<bool> confirmDeleteAgentConversationDialog(
  BuildContext context, {
  required String title,
  ValueChanged<BuildContext>? onOpen,
}) async {
  final da = context.da;
  final label = title.trim().isEmpty ? '新对话' : title.trim();
  final confirmed = await showDaDialog<bool>(
    context: context,
    builder: (dialogContext) {
      onOpen?.call(dialogContext);
      return AlertDialog(
        title: const Text('删除对话'),
        content: Text('确定删除“$label”？删除后将无法在会话列表中恢复，该对话内的执行历史也会一并移除。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: da.dangerSolid,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除对话'),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}

/// Deletes [conversationId] via [controller] after confirmation, showing a
/// friendly toast on 409 (`conversation_busy`) or failure.
Future<bool> deleteAgentConversationWithConfirm(
  BuildContext context, {
  required AgentController controller,
  required String conversationId,
  String? title,
}) async {
  final confirmed = await confirmDeleteAgentConversationDialog(
    context,
    title: title ?? '新对话',
  );
  if (!confirmed || !context.mounted) return false;
  try {
    await controller.deleteConversation(conversationId);
    if (context.mounted) {
      showDaToast(context, '已删除对话');
    }
    return true;
  } on ApiException catch (e) {
    if (context.mounted) {
      if (e.statusCode == 409 || e.code == 'conversation_busy') {
        showDaToast(
          context,
          e.message.trim().isNotEmpty ? e.message : '当前对话存在执行中或待处理任务，请先停止后再删除',
        );
      } else {
        showDaToast(context, '删除对话失败：${e.message}');
      }
    }
    return false;
  } catch (e) {
    if (context.mounted) {
      showDaToast(context, '删除对话失败：$e');
    }
    return false;
  }
}

Future<AgentHistorySelection?> showAgentConversationHistory(
  BuildContext context,
  AgentController controller,
) => Navigator.of(context).push(
  MaterialPageRoute<AgentHistorySelection>(
    fullscreenDialog: true,
    builder: (context) => AgentSoftTheme(
      child: _AgentConversationHistory(controller: controller),
    ),
  ),
);

class _AgentConversationHistory extends StatefulWidget {
  const _AgentConversationHistory({required this.controller});

  final AgentController controller;

  @override
  State<_AgentConversationHistory> createState() =>
      _AgentConversationHistoryState();
}

class _AgentConversationHistoryState extends State<_AgentConversationHistory> {
  final _search = TextEditingController();
  final _collapsedGroups = <String>{};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _select(String? id, [Map<String, dynamic>? attention]) =>
      Navigator.of(context).pop((id: id, attention: attention));

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return ColoredBox(
      color: da.canvas,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          foregroundColor: da.ink,
          leading: const BackButton(),
          title: Text(
            '会话历史',
            style: da.uiTextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w500,
              color: da.ink,
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) => AgentConversationList(
              conversations: widget.controller.conversations,
              loading: widget.controller.loadingConversations,
              selectedId: widget.controller.id,
              searchController: _search,
              expandedGroups: const {},
              collapsedSearchGroups: _collapsedGroups,
              fullHistory: true,
              onCreateConversation: () => _select(null),
              onSelectConversation: _select,
              onLocateAttention: _select,
              onDeleteConversation: (id, conversation) => unawaited(
                deleteAgentConversationWithConfirm(
                  context,
                  controller: widget.controller,
                  conversationId: id,
                  title: '${conversation['title'] ?? ''}',
                ),
              ),
              onSearchChanged: (_) => setState(_collapsedGroups.clear),
              onToggleGroup: (label) => setState(() {
                if (!_collapsedGroups.remove(label)) {
                  _collapsedGroups.add(label);
                }
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// Native conversation sidebar supporting local calendar date groups,
/// compact search, entity-card "新对话" action, and optional [header]/[footer]
/// slots for mounting inside the unified workspace shell.
class AgentConversationList extends StatelessWidget {
  const AgentConversationList({
    super.key,
    required this.conversations,
    required this.selectedId,
    required this.searchController,
    required this.expandedGroups,
    required this.collapsedSearchGroups,
    required this.onCreateConversation,
    required this.onSelectConversation,
    required this.onLocateAttention,
    required this.onSearchChanged,
    required this.onToggleGroup,
    this.onDeleteConversation,
    this.fullHistory = false,
    this.touchMode,
    this.loading = false,
    this.onSchedules,
    this.onSettings,
    this.schedulesSelected = false,
    this.header,
    this.footer,
  });

  final List<Map<String, dynamic>> conversations;
  final String? selectedId;
  final TextEditingController searchController;
  final Set<String> expandedGroups;
  final Set<String> collapsedSearchGroups;
  final VoidCallback onCreateConversation;
  final ValueChanged<String> onSelectConversation;
  final void Function(String conversationId, Map<String, dynamic> target)
  onLocateAttention;
  final void Function(String conversationId, Map<String, dynamic> conversation)?
  onDeleteConversation;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onToggleGroup;
  final Widget? header;
  final Widget? footer;
  final bool fullHistory;
  final bool? touchMode;
  final bool loading;
  final VoidCallback? onSchedules;
  final VoidCallback? onSettings;
  final bool schedulesSelected;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final isTouch = touchMode ?? (fullHistory || agentUsesTouchUi(context));
    final query = searchController.text;
    final searching = query.isNotEmpty;
    final expandedByDefault = searching || fullHistory || isTouch;
    final entries =
        conversations
            .where(
              (c) => '${c['title'] ?? ''}'.toLowerCase().contains(
                query.toLowerCase(),
              ),
            )
            .toList()
          ..sort(
            (a, b) =>
                '${b['updatedAt'] ?? ''}'.compareTo('${a['updatedAt'] ?? ''}'),
          );
    final groups = groupAgentConversations(entries, DateTime.now());

    return Material(
      color: da.glass,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (!isTouch) ?header,
          Padding(
            padding: isTouch
                ? const EdgeInsets.fromLTRB(12, 12, 12, 8)
                : const EdgeInsets.fromLTRB(10, 10, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (isTouch)
                  DaPressFeedback(
                    key: const ValueKey('agent-touch-new-conversation'),
                    variant: DaPressVariant.capsule,
                    onTap: () {
                      WorkspaceMobileDrawerScope.maybeOf(
                        context,
                      )?.closeDrawer();
                      onCreateConversation();
                    },
                    child: Container(
                      height: 44,
                      decoration: BoxDecoration(
                        color: da.accentSoft,
                        borderRadius: da.borderRadiusRibbon,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(
                            LucideIcons.plus,
                            size: 16,
                            color: da.accentFg,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '新对话',
                            style: da.uiTextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: da.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else ...<Widget>[
                  AgentSidebarActionRow(
                    icon: LucideIcons.squarePen,
                    label: '新对话',
                    onTap: () {
                      WorkspaceMobileDrawerScope.maybeOf(
                        context,
                      )?.closeDrawer();
                      onCreateConversation();
                    },
                  ),
                  if (onSchedules != null) ...<Widget>[
                    const SizedBox(height: 2),
                    AgentSidebarActionRow(
                      key: const ValueKey('agent-sidebar-schedules'),
                      icon: LucideIcons.calendarClock,
                      label: '定时任务',
                      selected: schedulesSelected,
                      onTap: () {
                        WorkspaceMobileDrawerScope.maybeOf(
                          context,
                        )?.closeDrawer();
                        onSchedules!();
                      },
                    ),
                  ],
                ],
                if (conversations.isNotEmpty || searching) ...<Widget>[
                  SizedBox(height: isTouch ? 10 : 8),
                  AgentConversationSearchField(
                    controller: searchController,
                    onChanged: onSearchChanged,
                    touch: isTouch,
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: DaMotion.fadeOverlayOf(context),
              switchInCurve: DaMotion.snappyCurve,
              switchOutCurve: DaMotion.tactileCurve,
              child: entries.isEmpty
                  ? loading && conversations.isEmpty
                        ? Padding(
                            key: const ValueKey('agent-history-skeleton'),
                            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                            child: DaSkeleton(
                              enabled: true,
                              child: ListView(
                                primary: false,
                                padding: EdgeInsets.zero,
                                physics: const NeverScrollableScrollPhysics(),
                                children: <Widget>[
                                  for (var i = 0; i < 5; i++)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 9,
                                      ),
                                      child: Row(
                                        children: <Widget>[
                                          Expanded(
                                            child: Text(
                                              i.isEven
                                                  ? '历史对话标题占位长度参考'
                                                  : '简短历史对话标题',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: da.uiTextStyle(
                                                fontSize: isTouch ? 13.5 : 12.5,
                                                color: da.ink,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            '10m',
                                            style: da.uiTextStyle(
                                              fontSize: 11,
                                              color: da.fgFaint,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          )
                        : Padding(
                            key: const ValueKey('agent-history-empty'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 20,
                            ),
                            child: Align(
                              alignment: Alignment.topLeft,
                              child: Text(
                                searching ? '没有匹配的会话' : '暂无历史会话',
                                style: da.uiTextStyle(
                                  fontSize: isTouch ? 13 : 12,
                                  color: da.fgFaint,
                                ),
                              ),
                            ),
                          )
                  : ListView(
                      key: const ValueKey('agent-history-list'),
                      keyboardDismissBehavior: isTouch
                          ? ScrollViewKeyboardDismissBehavior.onDrag
                          : ScrollViewKeyboardDismissBehavior.manual,
                      padding: const EdgeInsets.fromLTRB(8, 2, 8, 12),
                      children: <Widget>[
                        for (final group in groups) ...<Widget>[
                          AgentConversationDateGroupHeader(
                            label: group.label,
                            count: group.items.length,
                            expanded: expandedByDefault
                                ? !collapsedSearchGroups.contains(group.label)
                                : expandedGroups.contains(group.label),
                            onTap: () => onToggleGroup(group.label),
                          ),
                          for (final conversation in group.items)
                            DaAnimatedDisclosure(
                              key: ValueKey(
                                'agent-conv-disclosure-${conversation['id']}',
                              ),
                              expanded: expandedByDefault
                                  ? !collapsedSearchGroups.contains(group.label)
                                  : expandedGroups.contains(group.label),
                              child: AgentConversationTile(
                                key: ValueKey(
                                  'agent-conv-tile-${conversation['id']}',
                                ),
                                touch: isTouch,
                                conversation: conversation,
                                selected: conversation['id'] == selectedId,
                                onSelect: () {
                                  WorkspaceMobileDrawerScope.maybeOf(context)
                                      ?.closeDrawer();
                                  onSelectConversation('${conversation['id']}');
                                },
                                onLocateAttention: (target) {
                                  WorkspaceMobileDrawerScope.maybeOf(context)
                                      ?.closeDrawer();
                                  onLocateAttention(
                                    '${conversation['id']}',
                                    target,
                                  );
                                },
                                onDelete:
                                    onDeleteConversation == null ||
                                        conversation['unavailable'] == true
                                    ? null
                                    : () => onDeleteConversation!(
                                        '${conversation['id']}',
                                        conversation,
                                      ),
                              ),
                            ),
                        ],
                      ],
                    ),
            ),
          ),
          if (isTouch && (onSchedules != null || onSettings != null))
            SafeArea(
              top: false,
              child: Container(
                key: const ValueKey('agent-touch-drawer-footer'),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: da.hairline, width: 0.5),
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: <Widget>[
                    if (onSchedules != null)
                      Expanded(
                        child: _TouchDrawerFooterButton(
                          key: const ValueKey('agent-sidebar-schedules'),
                          icon: LucideIcons.calendarClock,
                          label: '定时任务',
                          selected: schedulesSelected,
                          onTap: () {
                            WorkspaceMobileDrawerScope.maybeOf(context)
                                ?.closeDrawer();
                            onSchedules!();
                          },
                        ),
                      ),
                    if (onSettings != null)
                      Expanded(
                        child: _TouchDrawerFooterButton(
                          key: const ValueKey('agent-sidebar-settings'),
                          icon: LucideIcons.slidersHorizontal,
                          label: 'Agent 设置',
                          selected: false,
                          onTap: () {
                            WorkspaceMobileDrawerScope.maybeOf(context)
                                ?.closeDrawer();
                            onSettings!();
                          },
                        ),
                      ),
                  ],
                ),
              ),
            )
          else if (!isTouch)
            ?footer,
        ],
      ),
    );
  }
}

class _TouchDrawerFooterButton extends StatelessWidget {
  const _TouchDrawerFooterButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: DaPressFeedback(
        variant: DaPressVariant.capsule,
        onTap: onTap,
        child: DaAnimatedSurface(
          duration: DaMotion.fadeFastOf(context),
          curve: DaMotion.snappyCurve,
          height: 44,
          decoration: BoxDecoration(
            color: selected ? da.well : Colors.transparent,
            borderRadius: da.borderRadiusFull,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 15, color: selected ? da.accentFg : da.ink2),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: da.uiTextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? da.ink : da.ink2,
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

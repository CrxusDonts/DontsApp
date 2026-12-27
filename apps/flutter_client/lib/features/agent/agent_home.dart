// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/workspace_shell.dart';
import '../../platform/window_chrome.dart';
import '../../ui/core/ui_core.dart';
import 'agent_soft_theme.dart';
import 'agent_draft_start.dart';
import 'agent_home_widgets.dart';
import 'agent_mobile_layout.dart';
import 'agent_protocol.dart' show agentList;
import 'agent_quick_menu.dart' show orderedAgentConversations;

class AgentHome extends StatelessWidget {
  const AgentHome({
    super.key,
    required this.conversations,
    this.loading = false,
    required this.onSchedules,
    required this.onSettings,
    required this.onConversation,
    required this.onHistory,
    this.onLocateAttention,
    this.onNewConversation,
    this.onFillPrompt,
    this.onToggleSidebar,
    this.sidebarVisible = false,
    this.mobileTopBar,
    this.additionalAction,
    this.composer,
    this.starterPills,
  });

  final List<Map<String, dynamic>> conversations;
  final bool loading;
  final VoidCallback onSchedules, onSettings, onHistory;
  final void Function(String conversationId, Map<String, dynamic> target)?
  onLocateAttention;
  final VoidCallback? onNewConversation;
  final ValueChanged<String> onConversation;
  final ValueChanged<String>? onFillPrompt;
  final VoidCallback? onToggleSidebar;
  final bool sidebarVisible;
  final Widget? mobileTopBar;
  final Widget? additionalAction;
  final Widget? composer;
  final Widget? starterPills;

  static List<Map<String, dynamic>> _prioritizedConversations(
    Iterable<Map<String, dynamic>> conversations, {
    required int limit,
  }) {
    final sorted = orderedAgentConversations(
      conversations,
      priority: agentHomePriority,
    );
    return sorted.take(limit).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final compact = agentIsCompactMobile(context);
    return compact ? _buildMobile(context) : _buildDesktop(context);
  }

  Widget _buildDesktop(BuildContext context) {
    final da = context.da;
    final foldableWide = agentIsFoldableWide(context);
    final sidebarCollapsed = WorkspaceSidebarChromeScope.isCollapsedOf(context);
    final historyVisible = sidebarVisible && !sidebarCollapsed && !foldableWide;
    final quickResume = _prioritizedConversations(
      historyVisible
          ? conversations.where((c) => agentList(c['attention']).isNotEmpty)
          : conversations,
      limit: 2,
    );
    final pills =
        starterPills ??
        AgentDraftStart(
          showHeading: false,
          centered: true,
          fill: onFillPrompt ?? (_) {},
        );

    return Material(
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          WindowDragArea(
            child: Container(
              height: foldableWide ? 48.0 : kMacTitlebarHeight + 4,
              padding: EdgeInsets.symmetric(horizontal: foldableWide ? 10 : 16),
              child: Row(
                children: <Widget>[
                  if (foldableWide && onToggleSidebar != null) ...<Widget>[
                    Tooltip(
                      message: sidebarVisible ? '收起会话列表' : '展开会话列表',
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: IconButton(
                          key: const ValueKey('agent-foldable-toggle-sidebar'),
                          padding: EdgeInsets.zero,
                          onPressed: onToggleSidebar,
                          icon: Icon(
                            sidebarVisible
                                ? LucideIcons.panelLeftClose
                                : LucideIcons.panelLeftOpen,
                            size: 18,
                            color: da.ink2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ] else if (sidebarCollapsed) ...const <Widget>[
                    MacTrafficLightSpacer(),
                    SizedBox(width: 48),
                  ],
                  Expanded(
                    child: Text(
                      '新对话',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: da.uiTextStyle(
                        fontSize: foldableWide ? 15 : 14,
                        fontWeight: FontWeight.w500,
                        color: da.ink,
                      ),
                    ),
                  ),
                  if (!foldableWide) ...<Widget>[
                    ?additionalAction,
                    AgentSoftIconButton(
                      tooltip: '定时任务',
                      icon: LucideIcons.calendarClock,
                      size: 36,
                      iconSize: 16,
                      onPressed: onSchedules,
                    ),
                    const SizedBox(width: 8),
                    AgentSoftIconButton(
                      tooltip: 'Agent 设置',
                      icon: LucideIcons.slidersHorizontal,
                      size: 36,
                      iconSize: 16,
                      onPressed: onSettings,
                    ),
                  ],
                ],
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 28,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - 56).clamp(
                      0.0,
                      double.infinity,
                    ),
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Semantics(
                            container: true,
                            header: true,
                            headingLevel: 1,
                            child: Text(
                              '有什么可以帮你？',
                              textAlign: TextAlign.center,
                              style: da.uiTextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w500,
                                height: 1.2,
                                color: da.ink,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          ?composer,
                          pills,
                          if (quickResume.isNotEmpty ||
                              (loading && !historyVisible)) ...<Widget>[
                            const SizedBox(height: 14),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: AnimatedSwitcher(
                                duration: DaMotion.fadeOverlayOf(context),
                                switchInCurve: DaMotion.snappyCurve,
                                switchOutCurve: DaMotion.tactileCurve,
                                child: quickResume.isNotEmpty
                                    ? AgentHomeQuickResumePanel(
                                        key: const ValueKey(
                                          'agent-home-quick-resume-list',
                                        ),
                                        conversations: quickResume,
                                        compact: false,
                                        onConversation: onConversation,
                                        onLocateAttention: onLocateAttention,
                                      )
                                    : const AgentHomeQuickResumeSkeleton(
                                        key: ValueKey(
                                          'agent-home-quick-resume-skeleton',
                                        ),
                                        rowCount: 2,
                                        compact: false,
                                      ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobile(BuildContext context) {
    final da = context.da;
    final quickResume = _prioritizedConversations(conversations, limit: 4);
    final hasAttention = AgentHomeAttentionPill.resolve(conversations) != null;
    final drawer = WorkspaceMobileDrawerScope.maybeOf(context);
    final hasDrawer = drawer != null && drawer.hasDrawer;
    final pills =
        starterPills ??
        AgentDraftStart(
          showHeading: false,
          centered: false,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          fill: onFillPrompt ?? (_) {},
        );

    final Widget header =
        mobileTopBar ??
        Container(
          key: const ValueKey('agent-mobile-home-header'),
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: <Widget>[
              if (hasDrawer)
                const WorkspaceMobileDrawerButton()
              else
                SizedBox(
                  width: 40,
                  height: 40,
                  child: IconButton(
                    key: const ValueKey('agent-mobile-drawer-trigger'),
                    tooltip: '会话列表',
                    padding: EdgeInsets.zero,
                    onPressed: onHistory,
                    icon: Icon(LucideIcons.menu, size: 20, color: da.ink),
                  ),
                ),
              Expanded(
                child: Center(
                  child: Text(
                    'Agent',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: da.ink,
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 40,
                height: 40,
                child: IconButton(
                  tooltip: 'Agent 设置',
                  padding: EdgeInsets.zero,
                  onPressed: onSettings,
                  icon: Icon(
                    LucideIcons.slidersHorizontal,
                    size: 18,
                    color: da.ink2,
                  ),
                ),
              ),
            ],
          ),
        );

    return Material(
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          header,
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              children: <Widget>[
                if (hasAttention) ...<Widget>[
                  AgentHomeAttentionPill(
                    conversations: conversations,
                    onTapConversation: onConversation,
                    onLocateAttention: onLocateAttention,
                  ),
                  const SizedBox(height: 12),
                ],
                AgentHomeQuickResumePanel(
                  conversations: quickResume,
                  compact: true,
                  loading: loading,
                  title: '最近对话',
                  onViewAll: onHistory,
                  onLocateAttention: onLocateAttention,
                  onConversation: onConversation,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: pills,
          ),
        ],
      ),
    );
  }
}

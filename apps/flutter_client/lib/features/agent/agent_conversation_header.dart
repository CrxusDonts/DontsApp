// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../app/workspace_shell.dart';
import '../../platform/window_chrome.dart';
import '../../ui/core/ui_core.dart';
import 'agent_mobile_conversation_header.dart';
import 'agent_mobile_layout.dart';
import 'agent_overview_hub.dart';
import 'agent_overview_summary.dart';
import 'agent_protocol.dart';
import 'agent_ui_kit.dart';

part 'agent_companion_header.dart';

class AgentConversationHeader extends StatefulWidget {
  const AgentConversationHeader({
    super.key,
    required this.snapshot,
    required this.conversations,
    required this.hideSidebar,
    required this.sidebarVisible,
    required this.unifiedSidebar,
    required this.heroEmpty,
    required this.workspaceOpen,
    required this.onToggleSidebar,
    required this.onSelectConversation,
    required this.onCreateConversation,
    required this.onSettings,
    this.overviewSummary,
    this.cachedWorkspaces = const <String, Map<String, dynamic>>{},
    this.approvalMode,
    this.schedulesCount = 0,
    this.activeSubagent,
    this.onOpenReview,
    this.onLocatePendingOther,
    this.onOpenOutputsOrFiles,
    this.onOpenTerminal,
    this.onOpenTrace,
    this.onOpenSubagent,
    this.onOpenSkills,
    this.onOpenConnections,
    this.onOpenSchedules,
    this.onCloseWorkspace,
    this.overviewDockedMode = false,
    this.overviewDockedOpen = false,
    this.onToggleOverviewRail,
    this.onRenameConversation,
    this.onDeleteConversation,
    this.compacting = false,
    this.autoCompacting = false,
    this.switching = false,
    this.loadingConversationId,
    this.hasPendingSubmission = false,
    this.onCompactConversation,
    this.onOpenHistory,
    this.onBackToHome,
    this.onExpand,
    this.onClose,
  });

  final AgentSnapshot? snapshot;
  final List<Map<String, dynamic>> conversations;
  final bool hideSidebar,
      sidebarVisible,
      unifiedSidebar,
      heroEmpty,
      workspaceOpen,
      compacting,
      autoCompacting,
      switching,
      hasPendingSubmission;
  final VoidCallback onToggleSidebar, onCreateConversation, onSettings;
  final ValueChanged<String> onSelectConversation;
  final AgentOverviewSummary? overviewSummary;
  final Map<String, Map<String, dynamic>> cachedWorkspaces;
  final String? approvalMode, loadingConversationId;
  final int schedulesCount;
  final ({String taskId, String childId})? activeSubagent;
  final void Function(String taskId, String proposalId)? onOpenReview;
  final void Function(String taskId, String proposalId)? onLocatePendingOther;
  final void Function(String taskId, {required bool openOutputs})?
  onOpenOutputsOrFiles;
  final ValueChanged<String>? onOpenTerminal;
  final ValueChanged<String>? onOpenTrace;
  final void Function(String taskId, String childId)? onOpenSubagent;
  final VoidCallback? onOpenSkills,
      onOpenConnections,
      onOpenSchedules,
      onCloseWorkspace,
      onToggleOverviewRail;
  final bool overviewDockedMode, overviewDockedOpen;
  final VoidCallback? onExpand,
      onClose,
      onOpenHistory,
      onBackToHome,
      onRenameConversation,
      onDeleteConversation;
  final Future<Map<String, dynamic>?> Function({String? instruction})?
  onCompactConversation;

  @override
  State<AgentConversationHeader> createState() =>
      _AgentConversationHeaderState();
}

class _AgentConversationHeaderState extends State<AgentConversationHeader> {
  static const _topbarHeight = 44.0;

  final _companionConversationPopover = ShadPopoverController();

  @override
  void didUpdateWidget(covariant AgentConversationHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot?.conversation['id'] !=
            widget.snapshot?.conversation['id'] ||
        (widget.switching && !oldWidget.switching)) {
      hideShadPopoverSafely(
        _companionConversationPopover,
        isMounted: () => mounted,
      );
    }
  }

  @override
  void deactivate() {
    hideShadPopoverSafely(
      _companionConversationPopover,
      isMounted: () => mounted,
    );
    super.deactivate();
  }

  @override
  void dispose() {
    _companionConversationPopover.dispose();
    super.dispose();
  }

  AgentOverviewSummary _resolveOverviewSummary() {
    if (widget.overviewSummary case final explicit?) {
      return explicit;
    }
    final tasks = widget.snapshot?.tasks ?? const <Map<String, dynamic>>[];
    return AgentOverviewSummary.fromTasks(
      tasks,
      cachedWorkspaces: widget.cachedWorkspaces,
      approvalMode:
          widget.approvalMode ??
          widget.snapshot?.conversation['approvalMode'] as String?,
      schedulesCount: widget.schedulesCount,
    );
  }

  Widget _buildOverviewHub(
    AgentOverviewSummary summary, {
    required bool companion,
    required bool iconOnly,
    required bool narrowBadge,
  }) => AgentOverviewHub(
    summary: summary,
    scopeKey: widget.snapshot?.conversation['id'],
    workspaceOpen: widget.workspaceOpen,
    companion: companion,
    iconOnly: iconOnly,
    narrowBadge: narrowBadge,
    dockedMode: !companion && widget.overviewDockedMode,
    dockedOpen: !companion && widget.overviewDockedOpen,
    onToggleDocked: companion ? null : widget.onToggleOverviewRail,
    activeSubagent: widget.activeSubagent,
    onOpenReview: widget.onOpenReview ?? (_, _) {},
    onLocatePendingOther: widget.onLocatePendingOther,
    onOpenOutputsOrFiles:
        widget.onOpenOutputsOrFiles ?? (_, {required bool openOutputs}) {},
    onOpenTerminal: widget.onOpenTerminal ?? (_) {},
    onOpenTrace: widget.onOpenTrace ?? (_) {},
    onOpenSubagent: widget.onOpenSubagent ?? (_, _) {},
    onOpenSkills: widget.onOpenSkills ?? widget.onSettings,
    onOpenConnections: widget.onOpenConnections ?? widget.onSettings,
    onOpenSchedules: widget.onOpenSchedules ?? () {},
    onOpenSettings: widget.onSettings,
    onCloseWorkspace: widget.onCloseWorkspace,
  );

  Widget _renameButton({double width = 28}) => SizedBox(
    width: width,
    child: WorkspaceIconButton(
      tooltip: '重命名对话',
      icon: LucideIcons.pencil,
      size: 28,
      iconSize: 14,
      onPressed: widget.onRenameConversation,
    ),
  );

  String get _displayTitle =>
      widget.snapshot == null && widget.loadingConversationId == null
      ? 'Agent'
      : agentConversationTitle(
          widget.snapshot?.conversation,
          history: widget.conversations,
          loadingId: widget.loadingConversationId,
        );

  AgentSnapshot? get _headerSnapshot {
    final snapshot = widget.snapshot;
    if (snapshot == null || widget.loadingConversationId != null) {
      return snapshot;
    }
    final title = _displayTitle;
    if (title == snapshot.conversation['title']) return snapshot;
    return snapshot.copyWith(
      conversation: {...snapshot.conversation, 'title': title},
    );
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    if (widget.onClose != null) {
      return _buildCompanionHeader(context, widget);
    }
    final compactMobile = agentIsCompactMobile(context);
    final foldableWide = agentIsFoldableWide(context);
    final summary = _resolveOverviewSummary();
    if (compactMobile) {
      final hasActivity =
          summary.totalPendingCount > 0 || summary.runningActivityCount > 0;
      return AgentMobileConversationHeader(
        snapshot: _headerSnapshot,
        summary: summary,
        overviewHub: _buildOverviewHub(
          summary,
          companion: false,
          iconOnly: !hasActivity,
          narrowBadge: true,
        ),
        onBackToHome: widget.onBackToHome ?? widget.onCreateConversation,
        onCreateConversation: widget.onCreateConversation,
        onOpenHistory: widget.onOpenHistory,
        onRenameConversation: widget.onRenameConversation,
        onDeleteConversation: widget.onDeleteConversation,
        onCompactConversation: widget.onCompactConversation,
        compacting: widget.compacting,
        autoCompacting: widget.autoCompacting,
        switching: widget.switching,
        hasPendingSubmission: widget.hasPendingSubmission,
      );
    }
    if (foldableWide) {
      final hasActivity =
          summary.totalPendingCount > 0 || summary.runningActivityCount > 0;
      return AgentFoldableConversationHeader(
        snapshot: _headerSnapshot,
        sidebarVisible: widget.sidebarVisible,
        overviewHub: _buildOverviewHub(
          summary,
          companion: false,
          iconOnly: !hasActivity,
          narrowBadge: true,
        ),
        onToggleSidebar: widget.onToggleSidebar,
        onCreateConversation: widget.onCreateConversation,
        onRenameConversation: widget.onRenameConversation,
        onDeleteConversation: widget.onDeleteConversation,
      );
    }
    final compact = isCompactViewport(context);
    final openHistory = widget.onOpenHistory;
    final sidebarCollapsed =
        WorkspaceSidebarChromeScope.isCollapsedOf(context) ||
        (widget.unifiedSidebar && widget.hideSidebar);
    final drawer = WorkspaceMobileDrawerScope.maybeOf(context);
    final hasCompactDrawer =
        drawer != null && drawer.isCompact && drawer.hasDrawer;

    return LayoutBuilder(
      builder: (context, constraints) {
        final tight = constraints.maxWidth < 220;
        final actionSize = compact ? 44.0 : (tight ? 24.0 : 28.0);
        final gap = tight ? 0.0 : 2.0;
        return Container(
          height: compact ? 52.0 : _topbarHeight + 4,
          color: Colors.transparent,
          padding: EdgeInsets.symmetric(
            horizontal: tight ? 4 : (compact ? 10 : 14),
          ),
          child: Row(
            children: <Widget>[
              const WorkspaceMobileDrawerButton(),
              if (openHistory != null && !hasCompactDrawer)
                WorkspaceIconButton(
                  tooltip: '会话历史',
                  icon: LucideIcons.panelLeftOpen,
                  size: compact ? 40 : (tight ? 30 : 34),
                  iconSize: tight ? 16 : 18,
                  onPressed: openHistory,
                )
              else if (sidebarCollapsed) ...<Widget>[
                const MacTrafficLightSpacer(),
                const SizedBox(width: 40),
              ] else if (!widget.hideSidebar &&
                  !widget.unifiedSidebar) ...<Widget>[
                WorkspaceIconButton(
                  tooltip: widget.sidebarVisible ? '隐藏会话' : '显示会话',
                  icon: widget.sidebarVisible
                      ? LucideIcons.panelLeftClose
                      : LucideIcons.panelLeftOpen,
                  size: actionSize,
                  iconSize: 16,
                  onPressed: widget.onToggleSidebar,
                ),
                SizedBox(width: tight ? 2 : 4),
              ],
              Expanded(
                child: WindowDragArea(
                  child: LayoutBuilder(
                    builder: (context, titleConstraints) => Row(
                      children: [
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              _displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: da.uiTextStyle(
                                fontSize: compact ? 14.5 : 13.5,
                                fontWeight: FontWeight.w600,
                                color: widget.heroEmpty ? da.fgMuted : da.fg,
                              ),
                            ),
                          ),
                        ),
                        if (!compact && widget.onRenameConversation != null)
                          _renameButton(
                            width: titleConstraints.maxWidth
                                .clamp(0, actionSize)
                                .toDouble(),
                          ),
                        if (!compact && widget.onDeleteConversation != null)
                          DaPopupMenuButton<String>(
                            key: const ValueKey('agent-desktop-header-more'),
                            tooltip: '对话操作',
                            constraints: BoxConstraints(
                              minWidth: actionSize,
                              minHeight: actionSize,
                            ),
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              LucideIcons.ellipsis,
                              size: 14,
                              color: da.fgMuted,
                            ),
                            onSelected: (action) {
                              if (action == 'delete') {
                                widget.onDeleteConversation?.call();
                              }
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
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (compact) ...<Widget>[
                _buildOverviewHub(
                  summary,
                  companion: false,
                  iconOnly: false,
                  narrowBadge: true,
                ),
                SizedBox(width: gap),
                DaPopupMenuButton<String>(
                  key: const ValueKey('agent-mobile-header-overflow'),
                  tooltip: '更多操作',
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  padding: EdgeInsets.zero,
                  icon: Icon(LucideIcons.ellipsis, size: 18, color: da.fgMuted),
                  onSelected: (action) {
                    switch (action) {
                      case 'rename':
                        widget.onRenameConversation?.call();
                      case 'new':
                        widget.onCreateConversation();
                      case 'delete':
                        widget.onDeleteConversation?.call();
                    }
                  },
                  itemBuilder: (menuContext) => <PopupMenuEntry<String>>[
                    if (widget.onRenameConversation != null)
                      daPopupMenuItem<String>(
                        menuContext,
                        value: 'rename',
                        icon: LucideIcons.pencil,
                        label: '重命名对话',
                      ),
                    daPopupMenuItem<String>(
                      menuContext,
                      value: 'new',
                      icon: LucideIcons.squarePen,
                      label: '新对话',
                    ),
                    if (widget.onDeleteConversation != null)
                      daPopupMenuItem<String>(
                        menuContext,
                        value: 'delete',
                        icon: LucideIcons.trash2,
                        label: '删除对话',
                        destructive: true,
                      ),
                  ],
                ),
              ] else
                AnimatedSwitcher(
                  duration: DaMotion.fadeOverlayOf(context),
                  switchInCurve: DaMotion.snappyCurve,
                  switchOutCurve: DaMotion.tactileCurve,
                  child:
                      (widget.overviewDockedMode && widget.overviewDockedOpen)
                      ? const SizedBox.shrink(
                          key: ValueKey('agent-overview-hidden'),
                        )
                      : KeyedSubtree(
                          key: const ValueKey('agent-overview-visible'),
                          child: _buildOverviewHub(
                            summary,
                            companion: false,
                            iconOnly: tight,
                            narrowBadge: constraints.maxWidth < 460,
                          ),
                        ),
                ),
            ],
          ),
        );
      },
    );
  }
}

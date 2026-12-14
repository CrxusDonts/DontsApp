import 'dart:async';

// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/workspace_shell.dart';
import '../../ui/core/ui_core.dart';
import 'agent_compaction_status.dart';
import 'agent_context_meter.dart';
import 'agent_overview_summary.dart';
import 'agent_protocol.dart';
import 'agent_ui_kit.dart';

/// Slim 48dp mobile conversation header (`< 720dp`):
/// left `[←]` (44×44 back to Agent home), tappable title opening a clean
/// Bottom Sheet (`重命名对话`, `切换会话`, `压缩上下文`; disabled on draft),
/// compact Overview trigger (icon-only when idle, badge pill when active/pending),
/// and 1-tap `[✎]` New Chat button.
class AgentMobileConversationHeader extends StatelessWidget {
  const AgentMobileConversationHeader({
    super.key,
    required this.snapshot,
    required this.summary,
    required this.overviewHub,
    required this.onBackToHome,
    required this.onCreateConversation,
    this.onOpenHistory,
    this.onRenameConversation,
    this.onDeleteConversation,
    this.onCompactConversation,
    this.compacting = false,
    this.autoCompacting = false,
    this.switching = false,
    this.hasPendingSubmission = false,
  });

  final AgentSnapshot? snapshot;
  final AgentOverviewSummary summary;
  final Widget overviewHub;
  final VoidCallback onBackToHome;
  final VoidCallback onCreateConversation;
  final VoidCallback? onOpenHistory;
  final VoidCallback? onRenameConversation;
  final VoidCallback? onDeleteConversation;
  final Future<Map<String, dynamic>?> Function({String? instruction})?
  onCompactConversation;
  final bool compacting;
  final bool autoCompacting;
  final bool switching;
  final bool hasPendingSubmission;

  bool get _isDraft =>
      snapshot == null ||
      snapshot!.conversation['id'] is! String ||
      (snapshot!.conversation['id'] as String).isEmpty;

  String get _title {
    if (_isDraft) return '新对话';
    final raw = '${snapshot?.conversation['title'] ?? ''}'.trim();
    return raw.isEmpty ? '新对话' : raw;
  }

  Future<void> _openTitleSheet(BuildContext context) async {
    if (_isDraft) return;
    final eligibility = resolveAgentCompactionEligibility(
      snapshot,
      compacting: compacting,
      autoCompacting: autoCompacting || isAgentSnapshotAutoCompacting(snapshot),
      switching: switching,
      hasPendingSubmission: hasPendingSubmission,
      hasHandler: onCompactConversation != null,
    );
    await showAgentAdaptiveSheet<void>(
      context: context,
      title: _title,
      contentPadding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
      builder: (sheetContext) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _MobileHeaderSheetRow(
              key: const ValueKey('agent-mobile-sheet-rename'),
              icon: LucideIcons.pencil,
              label: '重命名对话',
              enabled: onRenameConversation != null,
              onTap: () {
                Navigator.of(sheetContext).pop();
                onRenameConversation?.call();
              },
            ),
            _MobileHeaderSheetRow(
              key: const ValueKey('agent-mobile-sheet-switch'),
              icon: LucideIcons.history,
              label: '切换会话',
              enabled: true,
              onTap: () {
                Navigator.of(sheetContext).pop();
                final drawer = WorkspaceMobileDrawerScope.maybeOf(context);
                if (drawer != null && drawer.hasDrawer) {
                  drawer.openDrawer();
                } else {
                  onOpenHistory?.call();
                }
              },
            ),
            _MobileHeaderSheetRow(
              key: const ValueKey('agent-mobile-sheet-compact'),
              icon: LucideIcons.minimize2,
              label: '压缩上下文',
              subtitle: eligibility.canCompact ? null : eligibility.reason,
              enabled: eligibility.canCompact && onCompactConversation != null,
              onTap: () {
                Navigator.of(sheetContext).pop();
                final compact = onCompactConversation;
                if (compact != null) {
                  unawaited(compact());
                }
              },
            ),
            if (onDeleteConversation != null)
              _MobileHeaderSheetRow(
                key: const ValueKey('agent-mobile-sheet-delete'),
                icon: LucideIcons.trash2,
                label: '删除对话',
                destructive: true,
                enabled: true,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onDeleteConversation?.call();
                },
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final isDraft = _isDraft;
    return Container(
      key: const ValueKey('agent-mobile-conversation-header'),
      height: 48,
      color: Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: <Widget>[
          Semantics(
            button: true,
            label: '返回 Agent 首页',
            child: Tooltip(
              message: '返回 Agent 首页',
              child: SizedBox(
                width: 44,
                height: 44,
                child: IconButton(
                  key: const ValueKey('agent-mobile-back-home'),
                  padding: EdgeInsets.zero,
                  onPressed: onBackToHome,
                  icon: Icon(LucideIcons.arrowLeft, size: 20, color: da.ink),
                ),
              ),
            ),
          ),
          Expanded(
            child: isDraft
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      _title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: da.uiTextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: da.ink,
                      ),
                    ),
                  )
                : Semantics(
                    button: true,
                    label: '$_title，对话操作',
                    child: InkWell(
                      key: const ValueKey('agent-mobile-title-trigger'),
                      borderRadius: da.borderRadiusRibbon,
                      onTap: () => unawaited(_openTitleSheet(context)),
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                _title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: da.uiTextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600,
                                  color: da.ink,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              LucideIcons.chevronDown,
                              size: 13.5,
                              color: da.ink2,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
          overviewHub,
          const SizedBox(width: 2),
          Semantics(
            button: true,
            label: '新对话',
            child: Tooltip(
              message: '新对话',
              child: SizedBox(
                width: 44,
                height: 44,
                child: IconButton(
                  key: const ValueKey('agent-mobile-header-new-chat'),
                  padding: EdgeInsets.zero,
                  onPressed: onCreateConversation,
                  icon: Icon(LucideIcons.squarePen, size: 18, color: da.ink),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Slim 48dp conversation header for `FoldableWide` (`>= 720dp` touch):
/// left session-pane collapse toggle, conversation title (tappable for rename/
/// compact), Overview trigger, and 1-tap New Chat button.
class AgentFoldableConversationHeader extends StatelessWidget {
  const AgentFoldableConversationHeader({
    super.key,
    required this.snapshot,
    required this.sidebarVisible,
    required this.overviewHub,
    required this.onToggleSidebar,
    required this.onCreateConversation,
    this.onRenameConversation,
    this.onDeleteConversation,
  });

  final AgentSnapshot? snapshot;
  final bool sidebarVisible;
  final Widget overviewHub;
  final VoidCallback onToggleSidebar;
  final VoidCallback onCreateConversation;
  final VoidCallback? onRenameConversation;
  final VoidCallback? onDeleteConversation;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final rawTitle = '${snapshot?.conversation['title'] ?? ''}'.trim();
    final title = rawTitle.isEmpty ? '新对话' : rawTitle;
    return Container(
      key: const ValueKey('agent-foldable-conversation-header'),
      height: 48,
      color: Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: <Widget>[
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
          Expanded(
            child: Row(
              children: <Widget>[
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: da.ink,
                    ),
                  ),
                ),
                if (onRenameConversation != null) ...<Widget>[
                  const SizedBox(width: 2),
                  SizedBox(
                    width: 32,
                    height: 32,
                    child: IconButton(
                      tooltip: '重命名对话',
                      padding: EdgeInsets.zero,
                      onPressed: onRenameConversation,
                      icon: Icon(LucideIcons.pencil, size: 14, color: da.ink2),
                    ),
                  ),
                ],
                if (onDeleteConversation != null)
                  DaPopupMenuButton<String>(
                    key: const ValueKey('agent-foldable-header-more'),
                    tooltip: '对话操作',
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(LucideIcons.ellipsis, size: 16, color: da.ink2),
                    onSelected: (action) {
                      if (action == 'delete') {
                        onDeleteConversation?.call();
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
              ],
            ),
          ),
          overviewHub,
          const SizedBox(width: 4),
          Tooltip(
            message: '新对话',
            child: SizedBox(
              width: 40,
              height: 40,
              child: IconButton(
                key: const ValueKey('agent-foldable-header-new-chat'),
                padding: EdgeInsets.zero,
                onPressed: onCreateConversation,
                icon: Icon(LucideIcons.squarePen, size: 17, color: da.ink),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MobileHeaderSheetRow extends StatelessWidget {
  const _MobileHeaderSheetRow({
    super.key,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final bool enabled;
  final bool destructive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final foreground = !enabled
        ? da.ink3
        : destructive
        ? da.danger
        : da.ink;
    return InkWell(
      borderRadius: da.borderRadiusRibbon,
      onTap: enabled ? onTap : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: <Widget>[
              Icon(
                icon,
                size: 18,
                color: !enabled
                    ? da.ink3
                    : destructive
                    ? da.danger
                    : da.ink2,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      label,
                      style: da.uiTextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: foreground,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: da.uiTextStyle(fontSize: 12, color: da.ink3),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(LucideIcons.chevronRight, size: 15, color: da.ink3),
            ],
          ),
        ),
      ),
    );
  }
}

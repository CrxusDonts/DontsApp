import 'dart:async';

// Shares Flutter Material primitives with the workbench.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/workspace_shell.dart';
import '../../ui/core/ui_core.dart';
import 'agent_status_tag.dart';
import 'agent_workspace_article_flow.dart';
import 'agent_workspace_asset.dart';
import 'agent_workspace_data.dart';
import 'agent_workspace_inspection.dart';
import 'agent_workspace_output_actions.dart';
import 'agent_workspace_text.dart';

class AgentWorkspaceDesktopSecondaryStrip extends StatelessWidget {
  const AgentWorkspaceDesktopSecondaryStrip({
    super.key,
    required this.view,
    required this.docProposals,
    required this.activeProposal,
    required this.activeItem,
    required this.showMultiOutputPills,
    required this.hasActionToolbar,
    required this.canToggleSource,
    required this.hasArticleWriteAction,
    required this.articleSource,
    required this.canSaveSkill,
    required this.savingSkill,
    required this.hasCopyAction,
    required this.hasAsset,
    required this.hasOutputPath,
    required this.outputPath,
    required this.canModify,
    required this.hasStandaloneRefresh,
    required this.copyTarget,
    required this.asset,
    required this.loading,
    required this.approvalMode,
    required this.articleActionBusy,
    required this.onReviewProposal,
    required this.onSelectOutput,
    required this.onWriteArticle,
    required this.onModifyOutput,
    required this.onSaveSkill,
    required this.onRefresh,
  });

  final AgentWorkspaceData? view;
  final List<Map<String, dynamic>> docProposals;
  final Map<String, dynamic>? activeProposal;
  final Map<String, dynamic>? activeItem;
  final bool showMultiOutputPills;
  final bool hasActionToolbar;
  final bool canToggleSource;
  final bool hasArticleWriteAction;
  final AgentWorkspaceArticleSource? articleSource;
  final bool canSaveSkill;
  final bool savingSkill;
  final bool hasCopyAction;
  final bool hasAsset;
  final bool hasOutputPath;
  final String? outputPath;
  final bool canModify;
  final bool hasStandaloneRefresh;
  final String copyTarget;
  final AgentWorkspaceAsset asset;
  final bool loading;
  final String approvalMode;
  final bool articleActionBusy;
  final ValueChanged<Map<String, dynamic>> onReviewProposal;
  final ValueChanged<String?> onSelectOutput;
  final void Function(
    AgentWorkspaceArticleAction action,
    Map<String, dynamic> task,
    AgentWorkspaceArticleSource source,
  )?
  onWriteArticle;
  final void Function(Map<String, dynamic> task, Map<String, dynamic> output)?
  onModifyOutput;
  final ValueChanged<Map<String, dynamic>> onSaveSkill;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final currentView = view;
    final currentItem = activeItem;
    final currentArticleSource = articleSource;
    final currentOutputPath = outputPath;

    final items = DaHorizontalStrip(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (showMultiOutputPills && currentView != null) ...[
              for (final item in docProposals) ...[
                AgentWorkspaceItemPill(
                  key: ValueKey('agent-canvas-proposal-${item['id']}'),
                  icon: LucideIcons.fileDiff,
                  label: '${item['summary'] ?? '变更审阅'}',
                  selected: identical(item, activeProposal),
                  onTap: () => onReviewProposal(item),
                ),
                const SizedBox(width: 4),
              ],
              for (final item in currentView.outputs) ...[
                AgentWorkspaceItemPill(
                  key: ValueKey('agent-canvas-output-${item['id']}'),
                  icon: agentWorkspaceAssetIcon(item),
                  isFile: true,
                  label: '${item['fileName'] ?? '文件'}',
                  badge:
                      classifyWorkspaceOutput(
                            item,
                            taskId: currentView.task['id'],
                            deliveries: currentView.deliveries,
                          ) ==
                          WorkspaceOutputCategory.draft
                      ? '草稿'
                      : item['version'] is int
                      ? 'v${item['version']}'
                      : null,
                  selected:
                      activeProposal == null && identical(item, currentItem),
                  onTap: () => onSelectOutput(item['id'] as String?),
                ),
                const SizedBox(width: 4),
              ],
            ],
          ],
        ),
      ),
    );
    final actions = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 4,
      children: [
        if (canToggleSource) ...[
          AgentWorkspacePreviewMode(
            label: '显示方式',
            primary: '预览',
            showSource: asset.showSource,
            compact: true,
            onChanged: asset.setShowSource,
          ),
          const SizedBox(width: 6),
        ],
        if (hasArticleWriteAction &&
            currentView != null &&
            currentArticleSource != null &&
            onWriteArticle != null) ...[
          AgentWorkspaceArticleMenu(
            compact: true,
            approvalMode: approvalMode,
            busy: articleActionBusy,
            onSelect: (action) =>
                onWriteArticle!(action, currentView.task, currentArticleSource),
          ),
          const SizedBox(width: 4),
        ],
        if (canSaveSkill && currentItem != null)
          WorkspaceIconButton(
            tooltip: '保存为技能',
            icon: LucideIcons.bookmarkPlus,
            size: 30,
            iconSize: 14,
            onPressed: savingSkill ? null : () => onSaveSkill(currentItem),
          ),
        if (hasCopyAction)
          WorkspaceIconButton(
            tooltip: asset.copiedRecently ? '已复制' : '复制',
            icon: asset.copiedRecently ? LucideIcons.check : LucideIcons.copy,
            color: asset.copiedRecently ? da.success : null,
            size: 30,
            iconSize: 14,
            onPressed: asset.loading ? null : () => asset.copy(copyTarget),
          ),
        if (hasAsset && currentItem != null)
          WorkspaceIconButton(
            tooltip: asset.downloading ? '下载中…' : '下载',
            busy: asset.downloading,
            icon: LucideIcons.download,
            size: 30,
            iconSize: 14,
            onPressed: asset.loading || asset.downloading
                ? null
                : () => asset.save(currentItem),
          ),
        if (hasOutputPath && currentOutputPath != null)
          AgentWorkspaceOutputMenu(
            hasText: asset.text != null,
            onModify:
                canModify &&
                    onModifyOutput != null &&
                    currentView != null &&
                    currentItem != null
                ? () => onModifyOutput!(currentView.task, currentItem)
                : null,
            onCopy: () => unawaited(asset.copy(currentOutputPath)),
            onRefresh: onRefresh,
          )
        else if (hasStandaloneRefresh)
          WorkspaceIconButton(
            tooltip: '刷新内容',
            busy: loading,
            icon: LucideIcons.refreshCw,
            size: 30,
            iconSize: 14,
            onPressed: loading ? null : onRefresh,
          ),
        if (asset.actionStatus case final status?) ...[
          const SizedBox(width: 6),
          Semantics(
            liveRegion: true,
            child: AgentStatusTag(
              label: status,
              tone: status.contains('失败')
                  ? DaStatusTone.danger
                  : DaStatusTone.success,
            ),
          ),
        ],
      ],
    );

    return Container(
      decoration: BoxDecoration(
        color: da.glassClear,
        border: Border(top: BorderSide(color: da.hairline, width: 0.5)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: !showMultiOutputPills
          ? actions
          : !hasActionToolbar
          ? items
          : LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 490 ||
                    MediaQuery.textScalerOf(context).scale(14) > 17) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [items, const SizedBox(height: 4), actions],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: items),
                    Container(
                      width: 0.5,
                      height: 16,
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                      color: da.hairline,
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        // Reserve a full selected filename between the two fades.
                        maxWidth: (constraints.maxWidth - 272)
                            .clamp(0, constraints.maxWidth * 0.62)
                            .toDouble(),
                      ),
                      child: actions,
                    ),
                  ],
                );
              },
            ),
    );
  }
}

class AgentWorkspaceTaskSwitcher extends StatelessWidget {
  const AgentWorkspaceTaskSwitcher({
    super.key,
    required this.controller,
    required this.tasks,
    required this.taskId,
    required this.onSelectTask,
  });

  final ShadPopoverController controller;
  final List<Map<String, dynamic>> tasks;
  final String taskId;
  final ValueChanged<String> onSelectTask;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return ShadPopover(
      controller: controller,
      effects: DaMotion.popoverEffectsOf(context),
      reverseDuration: DaMotion.fadeOverlayOf(context),
      padding: const EdgeInsets.all(6),
      popover: (_) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 180, maxWidth: 280),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
              child: Text(
                '切换任务',
                style: da.uiTextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: da.fgMuted,
                ),
              ),
            ),
            for (final t in tasks)
              ListTile(
                dense: true,
                selected: t['id'] == taskId,
                title: Text(
                  '${t['goal'] ?? '任务'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: t['id'] == taskId
                    ? const Icon(LucideIcons.check, size: 14)
                    : null,
                onTap: () {
                  controller.hide();
                  if (t['id'] case final String id) onSelectTask(id);
                },
              ),
          ],
        ),
      ),
      child: WorkspaceIconButton(
        tooltip: '切换任务',
        icon: LucideIcons.chevronsUpDown,
        size: 26,
        iconSize: 13.5,
        onPressed: controller.toggle,
      ),
    );
  }
}

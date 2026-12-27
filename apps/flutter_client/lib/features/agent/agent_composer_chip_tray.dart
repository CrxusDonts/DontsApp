// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_excerpt.dart';
import 'agent_input_uploads.dart';
import 'agent_replace_task_support.dart';
import 'agent_workflow.dart';
import 'agent_workspace_data.dart';

class AgentComposerReplaceBanner extends StatelessWidget {
  const AgentComposerReplaceBanner({
    super.key,
    required this.target,
    required this.disabled,
    required this.onCancel,
  });

  final AgentReplaceTaskTarget target;
  final bool disabled;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Container(
      key: const ValueKey('agent-composer-replace-banner'),
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: da.accentSoft.withValues(alpha: 0.7),
        borderRadius: da.borderRadiusRibbon,
        border: Border.all(color: da.rimFlat, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(LucideIcons.pencil, size: 13, color: da.accentFg),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '正在修改上一条消息',
                  style: da.uiTextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: da.ink,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey('agent-composer-replace-cancel'),
                style: TextButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 24),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: disabled ? null : onCancel,
                child: Text(
                  '取消',
                  style: da.uiTextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: disabled ? da.fgFaint : da.fgMuted,
                  ),
                ),
              ),
            ],
          ),
          if (target.hasSideEffects)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                agentReplaceSideEffectNotice,
                key: const ValueKey(
                  'agent-composer-replace-side-effect-notice',
                ),
                style: da.uiTextStyle(
                  fontSize: 11.5,
                  height: 1.45,
                  color: da.fgMuted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class AgentComposerChipTray extends StatelessWidget {
  const AgentComposerChipTray({
    super.key,
    required this.uploads,
    required this.selectedDocuments,
    required this.selectedCaptures,
    required this.selectedSkills,
    required this.documentId,
    required this.captureId,
    required this.attachedExcerpt,
    required this.workflow,
    required this.targetRefLabel,
    required this.articleSource,
    required this.articleTargetLabel,
    required this.busy,
    required this.preparingSend,
    required this.hasUnresolvedSubmission,
    required this.canSend,
    required this.canRemoveContext,
    required this.onRemoveWorkflow,
    required this.onRemoveExcerpt,
    required this.onRemoveDocument,
    required this.onOpenDocument,
    required this.onRemoveCapture,
    required this.onRemoveSkill,
    required this.onRemoveTargetRef,
    required this.onRemoveArticleSource,
    required this.onRemoveArticleTarget,
  });

  final AgentInputUploads uploads;
  final Map<String, String> selectedDocuments;
  final Map<String, String> selectedCaptures;
  final Map<String, String> selectedSkills;
  final String? documentId;
  final String? captureId;
  final AgentExcerpt? attachedExcerpt;
  final AgentWorkflow? workflow;
  final String? targetRefLabel;
  final AgentWorkspaceArticleSource? articleSource;
  final String? articleTargetLabel;
  final bool busy;
  final bool preparingSend;
  final bool hasUnresolvedSubmission;
  final bool canSend;
  final bool canRemoveContext;
  final VoidCallback onRemoveWorkflow;
  final VoidCallback onRemoveExcerpt;
  final ValueChanged<String> onRemoveDocument;
  final ValueChanged<String>? onOpenDocument;
  final ValueChanged<String> onRemoveCapture;
  final ValueChanged<String> onRemoveSkill;
  final VoidCallback? onRemoveTargetRef;
  final VoidCallback? onRemoveArticleSource;
  final VoidCallback? onRemoveArticleTarget;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final disableDelete =
        preparingSend ||
        (busy && !canSend) ||
        (hasUnresolvedSubmission && !canSend);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          if (documentId != null && workflow == null)
            const AgentComposerChip(icon: LucideIcons.fileText, label: '当前文章'),
          if (captureId != null && workflow == null)
            const AgentComposerChip(icon: LucideIcons.inbox, label: '当前收集'),
          if (targetRefLabel case final targetLabel?)
            AgentComposerChip(
              icon: LucideIcons.gitBranch,
              label: targetLabel,
              accent: true,
              deleteTooltip: '移除修改目标',
              onDeleted: disableDelete ? null : onRemoveTargetRef,
            ),
          if (articleSource case final source?)
            AgentComposerChip(
              icon: LucideIcons.fileOutput,
              label: '来源 · ${source.fileName}',
              fileSuffix: ' · v${source.version}',
              tooltip: '来源 · ${source.fileName} · v${source.version}',
              deleteTooltip: '移除产物来源',
              onDeleted: canRemoveContext ? onRemoveArticleSource : null,
            ),
          if (articleTargetLabel case final targetLabel?)
            AgentComposerChip(
              icon: LucideIcons.filePlus2,
              label: targetLabel,
              tooltip: targetLabel,
              accent: true,
              deleteTooltip: '移除文章目标',
              onDeleted: canRemoveContext ? onRemoveArticleTarget : null,
            ),
          if (workflow case final activeWorkflow?)
            AgentComposerChip(
              icon: LucideIcons.workflow,
              label: activeWorkflow.label,
              accent: true,
              deleteTooltip: '移除专用流程',
              onDeleted: disableDelete ? null : onRemoveWorkflow,
            ),
          if (attachedExcerpt case final excerpt?)
            AgentComposerChip(
              icon: LucideIcons.quote,
              label: '选区 · ${excerpt.text.replaceAll(RegExp(r'\s+'), ' ')}',
              deleteTooltip: '移除选区',
              onDeleted: disableDelete ? null : onRemoveExcerpt,
            ),
          for (final entry in selectedDocuments.entries)
            AgentComposerChip(
              icon: LucideIcons.fileText,
              label: entry.value,
              purpose: '我附带的文章',
              onTap: onOpenDocument == null
                  ? null
                  : () => onOpenDocument!(entry.key),
              deleteTooltip: '移除页面：${entry.value}',
              onDeleted: !canRemoveContext
                  ? null
                  : () => onRemoveDocument(entry.key),
            ),
          for (final entry in selectedCaptures.entries)
            AgentComposerChip(
              icon: LucideIcons.inbox,
              label: entry.value,
              deleteTooltip: '移除收集：${entry.value}',
              onDeleted: !canRemoveContext
                  ? null
                  : () => onRemoveCapture(entry.key),
            ),
          for (final entry in selectedSkills.entries)
            AgentComposerChip(
              icon: LucideIcons.sparkles,
              label: entry.value,
              accent: true,
              deleteTooltip: '移除技能：${entry.value}',
              onDeleted: !canRemoveContext
                  ? null
                  : () => onRemoveSkill(entry.key),
            ),
          for (final attachment in uploads.entries)
            AgentComposerChip(
              key: ValueKey('agent-upload-${attachment.id}'),
              leading: attachment.status == AgentUploadStatus.uploading
                  ? DaSpinner(color: da.primary, label: '正在上传附件')
                  : Icon(
                      attachment.status == AgentUploadStatus.failed
                          ? LucideIcons.rotateCw
                          : attachment.mimeType.startsWith('image/')
                          ? LucideIcons.image
                          : LucideIcons.paperclip,
                      size: 13,
                      color: attachment.status == AgentUploadStatus.failed
                          ? da.danger
                          : da.fgMuted,
                    ),
              label: attachment.filename,
              fileSuffix: switch (attachment.status) {
                AgentUploadStatus.uploading => ' · 上传中',
                AgentUploadStatus.failed => ' · 上传失败',
                _ => '',
              },
              danger: attachment.status == AgentUploadStatus.failed,
              tooltip: attachment.status == AgentUploadStatus.failed
                  ? '上传失败：${attachment.error ?? ''}，点击重试'
                  : '${attachment.filename} · ${daFormatBinaryBytes(attachment.bytes.length)}',
              onTap:
                  attachment.status == AgentUploadStatus.failed &&
                      !hasUnresolvedSubmission &&
                      !busy
                  ? () => uploads.start(attachment.id)
                  : null,
              deleteTooltip: '移除附件：${attachment.filename}',
              onDeleted: busy || hasUnresolvedSubmission
                  ? null
                  : () => uploads.remove(attachment.id),
            ),
        ],
      ),
    );
  }
}

class AgentComposerChip extends StatelessWidget {
  const AgentComposerChip({
    super.key,
    this.icon,
    this.leading,
    this.purpose,
    this.fileSuffix,
    required this.label,
    this.accent = false,
    this.danger = false,
    this.tooltip,
    this.deleteTooltip,
    this.onTap,
    this.onDeleted,
  });

  final IconData? icon;
  final Widget? leading;
  final String label;
  final String? purpose;

  /// Non-null for attachments and versioned outputs, even after upload.
  final String? fileSuffix;
  final bool accent;
  final bool danger;
  final String? tooltip;
  final String? deleteTooltip;
  final VoidCallback? onTap;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final bg = danger
        ? da.dangerTint
        : accent
        ? da.accentSoft
        : da.surface;
    final fg = danger
        ? da.danger
        : accent
        ? da.accentFg
        : da.fg;

    final chipRadius = da.borderRadiusRibbon;
    final style = da.uiTextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      height: 1.2,
      color: fg,
    );
    Widget chip = Container(
      constraints: const BoxConstraints(maxWidth: 220, minHeight: 26),
      padding: EdgeInsets.fromLTRB(8, 2, onDeleted != null ? 4 : 10, 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: chipRadius,
        border: danger || accent
            ? null
            : Border.all(color: da.hairline.withValues(alpha: .65)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (leading != null) ...<Widget>[
            leading!,
            const SizedBox(width: 5),
          ] else if (icon != null) ...<Widget>[
            Icon(icon, size: 13, color: accent ? da.accentFg : da.ink2),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (purpose != null)
                  Text(
                    purpose!,
                    style: da.uiTextStyle(fontSize: 10.5, color: da.ink2),
                  ),
                if (fileSuffix case final suffix?)
                  DaFileName(label, style: style, suffix: suffix)
                else
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
              ],
            ),
          ),
          if (onDeleted != null) ...<Widget>[
            const SizedBox(width: 3),
            DaIconButton(
              icon: LucideIcons.x,
              tooltip: deleteTooltip ?? '移除',
              size: 21,
              iconSize: 12,
              color: danger ? da.danger : da.ink2,
              onPressed: onDeleted,
            ),
          ],
        ],
      ),
    );

    if (onTap != null) {
      chip = Semantics(
        button: true,
        child: InkWell(borderRadius: chipRadius, onTap: onTap, child: chip),
      );
    }
    if (tooltip != null) {
      chip = Tooltip(
        message: tooltip!,
        excludeFromSemantics: fileSuffix != null && !danger,
        child: chip,
      );
    }
    return chip;
  }
}

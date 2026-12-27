// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:dontsapp_client/app/responsive_layout.dart';
import 'package:dontsapp_client/app/workspace_shell.dart';
import 'package:dontsapp_client/platform/window_chrome.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

import 'capture_markdown.dart';
import 'capture_models.dart';
import 'capture_widgets.dart';

/// Top bar for the capture detail view with navigation, copy, and close actions.
class CaptureDetailHeader extends StatelessWidget {
  const CaptureDetailHeader({
    super.key,
    required this.card,
    required this.showBackButton,
    required this.onClose,
    required this.onPrevious,
    required this.onNext,
    required this.onCopyMarkdown,
  });

  final Map<String, dynamic> card;
  final bool showBackButton;
  final VoidCallback onClose;
  final VoidCallback? onPrevious, onNext, onCopyMarkdown;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final trashed = card['trashedAt'] != null;
    final pinned = card['pinned'] == true;
    final status = captureCardStateBadge(card);
    final compact = isCompactViewport(context);
    final sidebarCollapsed =
        !compact && WorkspaceSidebarChromeScope.isCollapsedOf(context);
    final circleBtnStyle = IconButton.styleFrom(
      backgroundColor: da.glassChrome,
      foregroundColor: da.ink,
      disabledForegroundColor: da.ink3,
      shape: CircleBorder(side: BorderSide(color: da.rimFlat, width: 0.5)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: const Size(32, 32),
      padding: EdgeInsets.zero,
    );
    return WindowDragArea(
      child: Container(
        height: kMacTitlebarHeight + 4,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: da.hairline, width: 0.5)),
        ),
        child: Row(
          children: [
            if (showBackButton && sidebarCollapsed) ...[
              const MacTrafficLightSpacer(),
              const SizedBox(width: 36),
            ],
            if (showBackButton) ...[
              ShadButton.ghost(
                size: ShadButtonSize.sm,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                onPressed: onClose,
                leading: Icon(LucideIcons.arrowLeft, size: 14, color: da.ink2),
                child: const Text('返回收集箱'),
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Row(
                children: [
                  Icon(captureKindIcon(card['kind']), size: 15, color: da.ink2),
                  const SizedBox(width: 6),
                  Flexible(
                    child: DaStatusPill(label: status.label, tone: status.tone),
                  ),
                  if (pinned && !trashed) ...[
                    const SizedBox(width: 6),
                    Icon(LucideIcons.pin, size: 13, color: da.accentFg),
                  ],
                ],
              ),
            ),
            IconButton(
              onPressed: onPrevious,
              style: circleBtnStyle,
              icon: const Icon(LucideIcons.chevronLeft, size: 16),
              tooltip: compact ? '上一张卡片' : '上一张卡片 (K)',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
            ),
            const SizedBox(width: 6),
            IconButton(
              onPressed: onNext,
              style: circleBtnStyle,
              icon: const Icon(LucideIcons.chevronRight, size: 16),
              tooltip: compact ? '下一张卡片' : '下一张卡片 (J)',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
            ),
            const SizedBox(width: 6),
            IconButton(
              onPressed: onCopyMarkdown,
              style: circleBtnStyle,
              icon: const Icon(LucideIcons.copy, size: 15),
              tooltip: '复制 Markdown',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
            ),
            if (!showBackButton) ...[
              const SizedBox(width: 6),
              IconButton(
                onPressed: onClose,
                style: circleBtnStyle,
                icon: const Icon(LucideIcons.x, size: 16),
                tooltip: '关闭详情',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Reading/inline-edit title block with metadata subtitle and save status.
class CaptureDetailTitleSection extends StatelessWidget {
  const CaptureDetailTitleSection({
    super.key,
    required this.card,
    required this.trashed,
    required this.busy,
    required this.showTitleEditor,
    required this.titleController,
    required this.titleFocus,
    required this.titleProblem,
    required this.titleConflict,
    required this.titleSaved,
    required this.titleSaving,
    required this.onEnterTitleEdit,
    required this.onTitleChanged,
    required this.onCommitTitle,
    required this.onCancelTitleEdit,
    required this.onSaveTitle,
    required this.onReadLatestTitle,
  });

  final Map<String, dynamic> card;
  final bool trashed;
  final bool busy;
  final bool showTitleEditor;
  final TextEditingController titleController;
  final FocusNode titleFocus;
  final String? titleProblem;
  final bool titleConflict;
  final bool titleSaved;
  final bool titleSaving;
  final VoidCallback onEnterTitleEdit;
  final VoidCallback onTitleChanged;
  final VoidCallback onCommitTitle;
  final VoidCallback onCancelTitleEdit;
  final VoidCallback onSaveTitle;
  final VoidCallback onReadLatestTitle;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final display = captureDisplayTitle(card);
    // The body remains selectable, including any markdown or inline tags.
    final repeatsNote =
        card['kind'] == 'note' && captureAutomaticTitleEnd(card) != null;
    final created = captureFormatTimestamp(card['createdAt']);
    final host = captureSourceHost(card);
    final metaParts = [
      captureKindLabel(card['kind']),
      ?created,
      if (host != null && host != display) host,
    ];

    return Column(
      key: ValueKey('capture-detail-${card['id']}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DaAnimatedSize(
          duration: DaMotion.resolve(context, DaMotion.fluidDuration),
          curve: DaMotion.fluidCurve,
          alignment: Alignment.topLeft,
          child: showTitleEditor
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Focus(
                      canRequestFocus: false,
                      onKeyEvent: (_, event) {
                        const escape = SingleActivator(
                          LogicalKeyboardKey.escape,
                          includeRepeats: false,
                        );
                        final value = titleController.value;
                        if (!escape.accepts(event, HardwareKeyboard.instance) ||
                            (value.isComposingRangeValid &&
                                !value.composing.isCollapsed)) {
                          return KeyEventResult.ignored;
                        }
                        if (!busy && !titleSaving) onCancelTitleEdit();
                        return KeyEventResult.handled;
                      },
                      child: TextField(
                        controller: titleController,
                        focusNode: titleFocus,
                        style: da.uiTextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          height: 1.45,
                          color: da.ink,
                        ),
                        readOnly: busy,
                        maxLength: 300,
                        maxLengthEnforcement:
                            MaxLengthEnforcement.truncateAfterCompositionEnds,
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: '卡片标题',
                          counterText: '',
                          filled: true,
                          fillColor: da.well,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                        onChanged: (_) => onTitleChanged(),
                        onEditingComplete: onCommitTitle,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFieldTapRegion(
                      child: Row(
                        children: [
                          CaptureActionButton(
                            label: '取消',
                            compact: true,
                            onPressed: busy || titleSaving
                                ? null
                                : onCancelTitleEdit,
                          ),
                          const SizedBox(width: 6),
                          CaptureActionButton(
                            label: '保存标题',
                            busyLabel: '正在保存标题',
                            primary: true,
                            compact: true,
                            busy: titleSaving,
                            onPressed: busy ? null : onCommitTitle,
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : repeatsNote
              ? trashed
                    ? const SizedBox.shrink()
                    : Tooltip(
                        message: '编辑标题',
                        child: daButton(
                          variant: ShadButtonVariant.ghost,
                          size: ShadButtonSize.sm,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          onPressed: busy ? null : onEnterTitleEdit,
                          leading: Icon(
                            LucideIcons.pencil,
                            size: 13,
                            color: da.ink2,
                          ),
                          child: Text(
                            '添加标题',
                            style: da.uiTextStyle(
                              fontSize: 13,
                              color: da.ink2,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SelectableText(
                        display,
                        style: da.uiTextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                          letterSpacing: -0.3,
                          color: da.ink,
                        ),
                      ),
                    ),
                    if (!trashed)
                      IconButton(
                        onPressed: busy ? null : onEnterTitleEdit,
                        icon: Icon(
                          LucideIcons.pencil,
                          size: 14,
                          color: da.ink2,
                        ),
                        tooltip: '编辑标题',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        padding: EdgeInsets.zero,
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Flexible(
              child: Text(
                metaParts.join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: da.tabularTextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: da.fgMuted,
                ),
              ),
            ),
            if (titleProblem == null && (titleSaved || titleSaving)) ...[
              const SizedBox(width: 6),
              Semantics(
                liveRegion: true,
                label: titleSaved ? '标题已保存' : '正在保存标题',
                child: Tooltip(
                  message: titleSaved ? '标题已保存' : '正在保存标题…',
                  child: titleSaved
                      ? Icon(LucideIcons.check, size: 13, color: da.success)
                      : DaSpinner(size: 13, color: da.fgMuted),
                ),
              ),
            ],
          ],
        ),
        if (titleProblem case final problem?) ...[
          const SizedBox(height: 8),
          DaBanner(
            message: problem,
            tone: titleConflict ? DaStatusTone.warning : DaStatusTone.danger,
            trailing: !trashed
                ? CaptureActionButton(
                    label: titleConflict ? '读取最新版本' : '重试保存标题',
                    compact: true,
                    onPressed: busy
                        ? null
                        : titleConflict
                        ? onReadLatestTitle
                        : onSaveTitle,
                  )
                : null,
            rounded: true,
            bordered: true,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
        ],
      ],
    );
  }
}

/// Fixed bottom action bar for active or trashed capture detail cards.
class CaptureDetailBottomBar extends StatelessWidget {
  const CaptureDetailBottomBar({
    super.key,
    required this.trashed,
    required this.pinned,
    required this.archived,
    required this.busy,
    required this.onOpenAgent,
    required this.promoting,
    required this.onPromote,
    required this.onCardAction,
  });

  final bool trashed;
  final bool pinned;
  final bool archived;
  final bool busy;
  final VoidCallback onOpenAgent;
  final bool promoting;
  final VoidCallback onPromote;
  final ValueChanged<CaptureCardAction> onCardAction;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(14, 10, 14, 10 + safeBottom),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: da.hairline, width: 0.5)),
      ),
      child: trashed
          ? Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              runSpacing: 6,
              children: [
                CaptureActionButton(
                  label: '恢复',
                  icon: LucideIcons.rotateCcw,
                  onPressed: busy
                      ? null
                      : () => onCardAction(CaptureCardAction.restore),
                ),
                CaptureActionButton(
                  label: '永久删除',
                  icon: LucideIcons.trash2,
                  danger: true,
                  onPressed: busy
                      ? null
                      : () => onCardAction(CaptureCardAction.delete),
                ),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final size = MediaQuery.textScalerOf(context).scale(12);
                      final width = constraints.maxWidth;
                      final showIcons = width >= 90 + 12 * size;
                      final shortAgent = width < 26 + 10 * size;
                      return Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            height: 44,
                            child: Tooltip(
                              message: '用 Agent 整理',
                              child: CaptureActionButton(
                                label: shortAgent ? 'Agent' : '用 Agent 整理',
                                icon: showIcons ? LucideIcons.sparkles : null,
                                primary: true,
                                compact: true,
                                onPressed: busy ? null : onOpenAgent,
                              ),
                            ),
                          ),
                          SizedBox(
                            height: 44,
                            child: CaptureActionButton(
                              label: '转为文章',
                              busy: promoting,
                              busyLabel: '正在转为文章',
                              icon: showIcons ? LucideIcons.fileOutput : null,
                              compact: true,
                              onPressed: busy ? null : onPromote,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                IconButton(
                  onPressed: busy
                      ? null
                      : () => onCardAction(CaptureCardAction.archive),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: const Size(44, 44),
                    padding: EdgeInsets.zero,
                  ),
                  icon: Icon(
                    archived ? LucideIcons.archiveRestore : LucideIcons.archive,
                    size: 16,
                    color: da.fgMuted,
                  ),
                  tooltip: archived ? '取消归档' : '归档',
                  visualDensity: VisualDensity.standard,
                ),
                DaPopupMenuButton<CaptureCardAction>(
                  key: const ValueKey('capture-detail-more-actions'),
                  tooltip: '更多操作',
                  enabled: !busy,
                  padding: EdgeInsets.zero,
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: const Size(44, 44),
                    padding: EdgeInsets.zero,
                  ),
                  icon: Icon(LucideIcons.ellipsis, size: 16, color: da.ink2),
                  onSelected: onCardAction,
                  itemBuilder: (menuContext) => [
                    daPopupMenuItem(
                      menuContext,
                      value: CaptureCardAction.pin,
                      icon: pinned ? LucideIcons.pinOff : LucideIcons.pin,
                      label: pinned ? '取消置顶' : '置顶',
                      height: 34,
                    ),
                    daPopupMenuItem(
                      menuContext,
                      value: CaptureCardAction.trash,
                      icon: LucideIcons.trash2,
                      label: '移入回收站',
                      destructive: true,
                      height: 34,
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// Compact muted section heading with leading icon and optional count badge.
class CaptureDetailSectionHeader extends StatelessWidget {
  const CaptureDetailSectionHeader({
    super.key,
    required this.title,
    required this.icon,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Row(
      children: [
        Icon(icon, size: 13.5, color: da.fgFaint),
        const SizedBox(width: 6),
        Text(
          title,
          style: da.uiTextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: da.fgMuted,
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 6),
          Text(
            trailing!,
            style: da.uiTextStyle(fontSize: 11.5, color: da.fgFaint),
          ),
        ],
      ],
    );
  }
}

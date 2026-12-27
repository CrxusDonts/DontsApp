// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import 'agent_composer_context_menu.dart';
import 'agent_composer_model.dart';
import 'agent_composer_action.dart';
import 'agent_composer_surface.dart';
import 'agent_slash_commands.dart';

class AgentComposerCompactCommandBar extends StatelessWidget {
  const AgentComposerCompactCommandBar({
    super.key,
    required this.text,
    required this.canCompact,
    required this.compacting,
    required this.compactDisabledReason,
  });

  final String text;
  final bool canCompact;
  final bool compacting;
  final String? compactDisabledReason;

  @override
  Widget build(BuildContext context) {
    final parsed = parseAgentSlashCommand(text);
    final da = context.da;
    if (parsed == null) {
      final visual = parseAgentVisualSlashCommand(text);
      if (visual == null) return const SizedBox.shrink();
      final modeLabel = visual.command.modeLabel ?? visual.command.title;
      final hint = visual.argument.isEmpty
          ? '$modeLabel · 输入主题或直接发送整理上一轮回答'
          : '$modeLabel · Enter 发送生成';
      return Container(
        key: const ValueKey('agent-visual-command-bar'),
        margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: da.well.withValues(alpha: 0.65),
          borderRadius: da.borderRadiusRibbon,
        ),
        child: Row(
          children: <Widget>[
            Icon(
              agentSlashCommandIcon(visual.command.id),
              size: 13.5,
              color: da.accentFg,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                hint,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: da.uiTextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: da.ink2,
                ),
              ),
            ),
          ],
        ),
      );
    }
    final Widget leading;
    final String message;
    final Color textColor;
    final String? trailingCounter;

    if (compacting) {
      leading = DaSpinner(color: da.accentFg, label: '正在压缩较早上下文');
      message = '正在压缩较早上下文…';
      textColor = da.ink2;
      trailingCounter = null;
    } else if (!canCompact) {
      leading = Icon(LucideIcons.minimize2, size: 13.5, color: da.ink3);
      message = compactDisabledReason ?? '当前暂不可压缩上下文';
      textColor = da.ink2;
      trailingCounter = null;
    } else if (parsed.isTooLong) {
      leading = Icon(LucideIcons.circleAlert, size: 13.5, color: da.danger);
      message =
          '保留重点最多 $agentCompactInstructionMaxCodePoints 字（当前 ${parsed.instructionCodePoints} / $agentCompactInstructionMaxCodePoints）';
      textColor = da.danger;
      trailingCounter = null;
    } else {
      leading = Icon(LucideIcons.minimize2, size: 13.5, color: da.accentFg);
      message = '压缩上下文 · Enter 立即执行';
      textColor = da.ink2;
      trailingCounter = parsed.instructionCodePoints > 0
          ? '${parsed.instructionCodePoints} / $agentCompactInstructionMaxCodePoints'
          : null;
    }

    return Container(
      key: const ValueKey('agent-compact-command-bar'),
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: parsed.isTooLong && canCompact && !compacting
            ? da.dangerTint
            : da.well.withValues(alpha: 0.65),
        borderRadius: da.borderRadiusRibbon,
      ),
      child: Row(
        children: <Widget>[
          leading,
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: da.uiTextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: textColor,
              ),
            ),
          ),
          if (trailingCounter != null) ...<Widget>[
            const SizedBox(width: 8),
            Text(
              trailingCounter,
              style: da.tabularTextStyle(fontSize: 11.5, color: da.ink2),
            ),
          ],
        ],
      ),
    );
  }
}

class AgentComposerToolbar extends StatelessWidget {
  const AgentComposerToolbar({
    super.key,
    required this.value,
    required this.composerWidth,
    required this.hasSendableContentWithoutText,
    required this.onSupplement,
    required this.supplementLabel,
    required this.canAttachContext,
    required this.captureId,
    required this.busy,
    required this.preparingSend,
    required this.canSend,
    required this.sendLabel,
    required this.onSend,
    required this.activeRunningTask,
    required this.onStopRunningTask,
    required this.stopLabel,
    required this.onPickFiles,
    required this.onPasteImage,
    required this.onOrganizeCapture,
    required this.onPickContext,
    this.readOnly = false,
    this.onToggleReadOnly,
    this.executionPicker,
    required this.approvalControl,
    required this.modelControl,
    required this.contextMeterControl,
    required this.compacting,
    this.scopeKey,
  });

  final TextEditingValue value;
  final double composerWidth;
  final bool hasSendableContentWithoutText;
  final VoidCallback? onSupplement;
  final String supplementLabel;
  final bool canAttachContext;
  final String? captureId;
  final bool busy;
  final bool preparingSend;
  final bool canSend;
  final String sendLabel;
  final VoidCallback onSend;
  final bool activeRunningTask;
  final VoidCallback? onStopRunningTask;
  final String stopLabel;
  final VoidCallback onPickFiles;
  final VoidCallback onPasteImage;
  final VoidCallback? onOrganizeCapture;
  final ValueChanged<String> onPickContext;
  final bool readOnly;
  final VoidCallback? onToggleReadOnly;
  final Widget? executionPicker;
  final Widget? approvalControl;
  final Widget modelControl;
  final Widget? contextMeterControl;
  final bool compacting;

  final Object? scopeKey;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final compact = isCompactViewport(context);
    final hasText = value.text.trim().isNotEmpty;
    final parsedCompact = parseAgentSlashCommand(value.text);
    final isCompactCommand = parsedCompact != null;
    final composing = value.composing.isValid && !value.composing.isCollapsed;
    final showSupplement = hasText && !isCompactCommand && onSupplement != null;
    final supplementButton = showSupplement
        ? TextButton(
            style: TextButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: const Size(0, 28),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              visualDensity: VisualDensity.compact,
              backgroundColor: da.accentSoft,
              shape: const StadiumBorder(),
            ),
            onPressed: composing ? null : onSupplement,
            child: Text(
              supplementLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: da.uiTextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: da.accentFg,
              ),
            ),
          )
        : null;
    final attachments = AgentComposerContextMenu(
      enabled: canAttachContext,
      scopeKey: scopeKey,
      onOrganizeCapture: captureId == null ? null : onOrganizeCapture,
      onPickFiles: onPickFiles,
      onPasteImage: onPasteImage,
      onPickContext: onPickContext,
      readOnly: readOnly,
      onToggleReadOnly: onToggleReadOnly,
    );
    final toolbarRow = AgentComposerLayoutScope(
      composerWidth: composerWidth,
      hasSupplementButton: !compact && supplementButton != null,
      child: Row(
        children: <Widget>[
          if (executionPicker != null)
            Expanded(
              child: AgentComposerControls(
                children: [
                  executionPicker!,
                  modelControl,
                  attachments,
                  ?approvalControl,
                  ?contextMeterControl,
                  if (!compact) ?supplementButton,
                ],
              ),
            )
          else ...[
            attachments,
            const SizedBox(width: 4),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // 附件与发送按钮占用的空间不参与中间控件的布局。
                  final scroll =
                      constraints.maxWidth < (showSupplement ? 380 : 280);
                  final controls = Row(
                    mainAxisSize: scroll ? MainAxisSize.min : MainAxisSize.max,
                    mainAxisAlignment: MainAxisAlignment.start,
                    spacing: 4,
                    children: <Widget>[
                      ?approvalControl,
                      if (scroll)
                        modelControl
                      else
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: modelControl,
                          ),
                        ),
                      ?contextMeterControl,
                      if (!compact) ?supplementButton,
                    ],
                  );
                  if (!scroll) return controls;
                  return Align(
                    alignment: Alignment.centerRight,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      reverse: true,
                      child: controls,
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(width: 8),
          AgentComposerAction(
            value: value,
            hasSendableContentWithoutText: hasSendableContentWithoutText,
            canSend: canSend,
            sendLabel: sendLabel,
            onSend: onSend,
            activeRunningTask: activeRunningTask,
            onStopRunningTask: onStopRunningTask,
            stopLabel: stopLabel,
            busy: busy,
            preparingSend: preparingSend,
            compacting: compacting,
          ),
        ],
      ),
    );

    return Padding(
      padding: agentToolbarInsets,
      child: compact && supplementButton != null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: supplementButton,
                ),
                toolbarRow,
              ],
            )
          : toolbarRow,
    );
  }
}

class AgentReadOnlyBanner extends StatelessWidget {
  const AgentReadOnlyBanner({super.key, required this.onCancel});

  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      icon: const Icon(LucideIcons.eye, size: 15),
      onPressed: onCancel,
      label: const Text('本次只读 · 仅查询和回答　×'),
    ),
  );
}

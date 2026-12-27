// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';

export 'agent_mobile_composer_row.dart';

/// Live state and callbacks backing the mobile single-row composer pill and
/// its `[+]` Control Bottom Sheet.
class AgentMobileComposerConfig {
  const AgentMobileComposerConfig({
    required this.modelSummary,
    required this.bypassApproval,
    required this.contextPct,
    required this.hasContextSnapshot,
    required this.inActiveConversation,
    this.autoCompacting = false,
    required this.onOpenModelSheet,
    required this.onOpenApprovalSheet,
    required this.onOpenContextSheet,
    required this.onApplySkill,
    this.onOpenQuickCapture,
    this.onFillQuickCapturePrompt,
  });

  final String modelSummary;
  final bool bypassApproval;
  final double contextPct;
  final bool hasContextSnapshot;
  final bool inActiveConversation;
  final bool autoCompacting;
  final VoidCallback onOpenModelSheet;
  final VoidCallback onOpenApprovalSheet;
  final VoidCallback onOpenContextSheet;
  final VoidCallback onApplySkill;
  final VoidCallback? onOpenQuickCapture;
  final VoidCallback? onFillQuickCapturePrompt;
}

/// Opens the thumb-friendly native `[+]` Control Bottom Sheet for compact
/// mobile and foldable Agent composers.
Future<void> showAgentMobileComposerSheet(
  BuildContext context, {
  required AgentMobileComposerConfig config,
  required bool canAttachContext,
  bool readOnly = false,
  VoidCallback? onToggleReadOnly,
  required VoidCallback onPickFiles,
  required ValueChanged<String> onPickContext,
  VoidCallback? onOrganizeCapture,
}) {
  return showDaBottomSheet<void>(
    context: context,
    builder: (sheetContext) {
      final da = sheetContext.da;
      void runAfterClose(VoidCallback action) {
        if (sheetContext.mounted) {
          Navigator.of(sheetContext).pop();
        }
        action();
      }

      final actions =
          <
            ({
              Key key,
              IconData icon,
              String label,
              bool accent,
              bool enabled,
              VoidCallback onTap,
            })
          >[
            (
              key: const ValueKey('agent-composer-sheet-quick-capture'),
              icon: LucideIcons.sparkles,
              label: '随手记卡片',
              accent: true,
              enabled:
                  config.onOpenQuickCapture != null ||
                  config.onFillQuickCapturePrompt != null,
              onTap: () => runAfterClose(
                config.onOpenQuickCapture ?? config.onFillQuickCapturePrompt!,
              ),
            ),
            (
              key: const ValueKey('agent-composer-sheet-files'),
              icon: LucideIcons.imagePlus,
              label: '选择图片/文件',
              accent: false,
              enabled: canAttachContext,
              onTap: () => runAfterClose(onPickFiles),
            ),
            (
              key: const ValueKey('agent-composer-sheet-document'),
              icon: LucideIcons.fileText,
              label: '引用文档 (@)',
              accent: false,
              enabled: canAttachContext,
              onTap: () => runAfterClose(() => onPickContext('document')),
            ),
            (
              key: const ValueKey('agent-composer-sheet-capture'),
              icon: LucideIcons.inbox,
              label: '引用收集卡片',
              accent: false,
              enabled: canAttachContext,
              onTap: () => runAfterClose(() => onPickContext('capture')),
            ),
            (
              key: const ValueKey('agent-composer-sheet-skill'),
              icon: LucideIcons.wandSparkles,
              label: '应用技能 (/)',
              accent: false,
              enabled: canAttachContext,
              onTap: () => runAfterClose(config.onApplySkill),
            ),
            if (onOrganizeCapture != null)
              (
                key: const ValueKey('agent-composer-sheet-organize'),
                icon: LucideIcons.filePenLine,
                label: '按卡片生成文章',
                accent: false,
                enabled: canAttachContext,
                onTap: () => runAfterClose(onOrganizeCapture),
              ),
          ];

      final pctLabel = config.hasContextSnapshot
          ? '${(config.contextPct * 100).round()}%'
          : '尚未开始';

      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            key: const ValueKey('agent-mobile-composer-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const DaSheetGrabber(),
              LayoutBuilder(
                builder: (ctx, constraints) {
                  const gap = 10.0;
                  final textScale = MediaQuery.textScalerOf(ctx).scale(12) / 12;
                  final columns =
                      ((constraints.maxWidth + gap) / (110 * textScale + gap))
                          .floor()
                          .clamp(1, 3);
                  final tileWidth =
                      (constraints.maxWidth - gap * (columns - 1)) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: <Widget>[
                      for (final action in actions)
                        SizedBox(
                          width: tileWidth,
                          child: _SheetActionTile(
                            key: action.key,
                            icon: action.icon,
                            label: action.label,
                            accent: action.accent,
                            enabled: action.enabled,
                            onTap: action.onTap,
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              Container(
                decoration: BoxDecoration(
                  color: da.well,
                  borderRadius: da.borderRadiusTile,
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _SheetSettingRow(
                      key: const ValueKey('agent-composer-sheet-model'),
                      icon: LucideIcons.cpu,
                      label: '模型与思考力度',
                      value: config.modelSummary,
                      onTap: () => runAfterClose(config.onOpenModelSheet),
                    ),
                    Divider(
                      height: 0.5,
                      thickness: 0.5,
                      indent: 48,
                      color: da.hairline,
                    ),
                    if (onToggleReadOnly != null)
                      _SheetSettingRow(
                        key: const ValueKey('agent-composer-sheet-readonly'),
                        icon: LucideIcons.eye,
                        iconColor: da.ink2,
                        label: '本次只读',
                        value: readOnly ? '已开启' : '关闭',
                        valueColor: da.ink2,
                        onTap: () => runAfterClose(onToggleReadOnly),
                      ),
                    if (!readOnly)
                      _SheetSettingRow(
                        key: const ValueKey('agent-composer-sheet-approval'),
                        icon: config.bypassApproval
                            ? LucideIcons.zap
                            : LucideIcons.shieldCheck,
                        iconColor: config.bypassApproval
                            ? da.accentFg
                            : da.ink2,
                        label: '审批模式',
                        value: config.bypassApproval ? 'Bypass 免审批' : '默认审批',
                        valueColor: config.bypassApproval
                            ? da.accentFg
                            : da.ink2,
                        onTap: () => runAfterClose(config.onOpenApprovalSheet),
                      ),
                    Divider(
                      height: 0.5,
                      thickness: 0.5,
                      indent: 48,
                      color: da.hairline,
                    ),
                    _SheetSettingRow(
                      key: const ValueKey('agent-composer-sheet-context'),
                      icon: LucideIcons.gauge,
                      label: '上下文用量与压缩',
                      value: pctLabel,
                      valueColor: config.contextPct >= 0.9
                          ? da.danger
                          : config.contextPct >= 0.7
                          ? da.accentFg
                          : da.ink2,
                      onTap: () => runAfterClose(config.onOpenContextSheet),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _SheetActionTile extends StatelessWidget {
  const _SheetActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.accent,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool accent;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Material(
      color: accent ? da.accentSoft : da.well,
      borderRadius: da.borderRadiusTile,
      child: InkWell(
        borderRadius: da.borderRadiusTile,
        onTap: enabled ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 74),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(
                icon,
                size: 20,
                color: !enabled
                    ? da.ink3
                    : accent
                    ? da.accentFg
                    : da.ink2,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: da.uiTextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: enabled ? da.ink : da.ink3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetSettingRow extends StatelessWidget {
  const _SheetSettingRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.iconColor,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;
  final Color? iconColor;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 18, color: iconColor ?? da.ink2),
              const SizedBox(width: 14),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    final name = Text(
                      label,
                      style: da.uiTextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: da.ink,
                      ),
                    );
                    final detail = Text(
                      value,
                      style: da.tabularTextStyle(
                        fontSize: 13.5,
                        color: valueColor ?? da.ink2,
                      ),
                    );
                    if (bounds.maxWidth <
                        MediaQuery.textScalerOf(context).scale(260)) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [name, const SizedBox(height: 2), detail],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: name),
                        const SizedBox(width: 8),
                        Flexible(child: detail),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(width: 4),
              Icon(LucideIcons.chevronRight, size: 15, color: da.ink3),
            ],
          ),
        ),
      ),
    );
  }
}

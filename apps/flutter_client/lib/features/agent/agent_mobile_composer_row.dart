// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_context_meter.dart';
import 'agent_mobile_composer_sheet.dart';
import 'agent_composer_action.dart';

/// Conditional slim top status strip rendered on mobile ONLY when `Bypass`
/// mode is enabled, context usage >= 60%, or a steer/supplement button is live.
class AgentMobileComposerStatusStrip extends StatelessWidget {
  const AgentMobileComposerStatusStrip({
    super.key,
    required this.config,
    this.supplementButton,
  });

  final AgentMobileComposerConfig config;
  final Widget? supplementButton;

  bool get _visible =>
      config.bypassApproval ||
      config.autoCompacting ||
      (config.hasContextSnapshot && config.contextPct >= 0.60) ||
      supplementButton != null;

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final da = context.da;
    final pctInt = (config.contextPct * 100).round();

    return Padding(
      key: const ValueKey('agent-mobile-composer-status-strip'),
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 2),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (config.bypassApproval)
                  InkWell(
                    key: const ValueKey('agent-mobile-status-bypass'),
                    borderRadius: da.borderRadiusRibbon,
                    onTap: config.onOpenApprovalSheet,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: da.warningTint,
                        borderRadius: da.borderRadiusRibbon,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(LucideIcons.zap, size: 12, color: da.warning),
                          const SizedBox(width: 4),
                          Text(
                            'Bypass 免审批',
                            style: da.uiTextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: da.warning,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (config.autoCompacting ||
                    (config.hasContextSnapshot && config.contextPct >= 0.60))
                  InkWell(
                    key: const ValueKey('agent-mobile-status-context'),
                    borderRadius: da.borderRadiusRibbon,
                    onTap: config.onOpenContextSheet,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: da.well,
                        borderRadius: da.borderRadiusRibbon,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          SizedBox.square(
                            dimension: 14,
                            child: config.autoCompacting
                                ? Center(
                                    child: DaSpinner(
                                      size: 12,
                                      color: da.accentFg,
                                      label: '正在自动压缩上下文',
                                    ),
                                  )
                                : TweenAnimationBuilder<double>(
                                    tween: Tween<double>(
                                      end: config.contextPct,
                                    ),
                                    duration: DaMotion.resolve(
                                      context,
                                      DaMotion.fluidDuration,
                                    ),
                                    curve: DaMotion.fluidCurve,
                                    builder: (context, animatedPct, _) =>
                                        CustomPaint(
                                          painter: AgentContextMeterRingPainter(
                                            pct: animatedPct,
                                            trackColor: da.fgMuted.withValues(
                                              alpha: 0.2,
                                            ),
                                            progressColor:
                                                agentContextMeterColor(
                                                  da,
                                                  animatedPct,
                                                ),
                                          ),
                                        ),
                                  ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            config.autoCompacting
                                ? '正在自动压缩上下文…'
                                : '上下文 $pctInt%',
                            style: da.tabularTextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color:
                                  !config.autoCompacting &&
                                      config.contextPct >= 0.9
                                  ? da.danger
                                  : da.ink2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          ?supplementButton,
        ],
      ),
    );
  }
}

/// Shared control row height (dp) for the mobile single-row composer pill.
const double kAgentMobileComposerControlHeight = 40.0;

/// Strictly single-row pill composer row for compact mobile (`< 720dp`) and
/// `FoldableWide` (`>= 720dp` touch, with optional inline slim model pill).
class AgentMobileComposerRow extends StatelessWidget {
  const AgentMobileComposerRow({
    super.key,
    required this.value,
    required this.textField,
    required this.hasSendableContentWithoutText,
    required this.canSend,
    required this.sendLabel,
    required this.onSend,
    required this.activeRunningTask,
    required this.onStopRunningTask,
    required this.stopLabel,
    required this.busy,
    required this.preparingSend,
    required this.compacting,
    required this.onOpenSheet,
    this.inlineModelControl,
  });

  final TextEditingValue value;
  final Widget textField;
  final bool hasSendableContentWithoutText;
  final bool canSend;
  final String sendLabel;
  final VoidCallback onSend;
  final bool activeRunningTask;
  final VoidCallback? onStopRunningTask;
  final String stopLabel;
  final bool busy;
  final bool preparingSend;
  final bool compacting;
  final VoidCallback onOpenSheet;
  final Widget? inlineModelControl;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Padding(
      key: const ValueKey('agent-mobile-composer-row'),
      padding: const EdgeInsets.all(8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          SizedBox(
            width: kAgentMobileComposerControlHeight,
            height: kAgentMobileComposerControlHeight,
            child: IconButton(
              key: const ValueKey('agent-mobile-composer-plus'),
              tooltip: '更多选项与上下文',
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                fixedSize: const Size(
                  kAgentMobileComposerControlHeight,
                  kAgentMobileComposerControlHeight,
                ),
                minimumSize: const Size(
                  kAgentMobileComposerControlHeight,
                  kAgentMobileComposerControlHeight,
                ),
                padding: EdgeInsets.zero,
                backgroundColor: Colors.transparent,
                foregroundColor: da.ink,
                shape: const CircleBorder(),
              ),
              onPressed: onOpenSheet,
              icon: const Icon(
                LucideIcons.plus,
                size: 18,
                semanticLabel: '更多选项与上下文',
              ),
            ),
          ),
          if (inlineModelControl != null) ...<Widget>[
            const SizedBox(width: 6),
            SizedBox(
              height: kAgentMobileComposerControlHeight,
              child: Center(
                widthFactor: 1,
                child: Container(
                  key: const ValueKey('agent-foldable-inline-model-pill'),
                  decoration: BoxDecoration(
                    color: da.well,
                    borderRadius: da.borderRadiusFull,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: inlineModelControl!,
                ),
              ),
            ),
          ],
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: kAgentMobileComposerControlHeight,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                heightFactor: 1.0,
                child: textField,
              ),
            ),
          ),
          SizedBox(
            height: kAgentMobileComposerControlHeight,
            child: Center(
              widthFactor: 1,
              child: AgentComposerAction(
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
                mobile: true,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

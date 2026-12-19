import 'dart:math' as math;

// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import 'agent_composer_model_state.dart';
import 'agent_effort_options.dart';
import 'agent_mobile_layout.dart';
import 'agent_model_picker_panel.dart';
import 'agent_ui_kit.dart';

export 'agent_composer_model_state.dart';
export 'agent_model_picker_panel.dart' show resolveAgentModelPickerState;

/// Opens the native Bottom Sheet (or dialog on desktop) for switching the model
/// and reasoning effort. Reused by both [AgentModelPicker] and the mobile `[+]`
/// composer control sheet.
Future<void> showAgentModelPickerSheet(
  BuildContext context,
  AgentComposerModel model,
) {
  final vm = model.controller;
  return showAgentAdaptiveSheet<void>(
    context: context,
    title: '模型与思考强度',
    scrollable: false,
    contentPadding: EdgeInsets.zero,
    builder: (sheetContext) => ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[model, vm]),
      builder: (ctx, _) => AgentModelPickerPanel(model: model, isSheet: true),
    ),
  );
}

class AgentModelPicker extends StatefulWidget {
  const AgentModelPicker({super.key, required this.model});

  final AgentComposerModel model;

  @override
  State<AgentModelPicker> createState() => _AgentModelPickerState();
}

class _AgentModelPickerState extends State<AgentModelPicker> {
  final _modelPopover = ShadPopoverController();
  bool _hovered = false;
  String? _lastConversationId;

  @override
  void initState() {
    super.initState();
    _attach(widget.model);
  }

  @override
  void didUpdateWidget(covariant AgentModelPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model) {
      _detach(oldWidget.model);
      _attach(widget.model);
      hideShadPopoverSafely(_modelPopover, isMounted: () => mounted);
    }
  }

  void _attach(AgentComposerModel model) {
    _lastConversationId = model.controller.id;
    model.addListener(_syncScope);
    model.controller.addListener(_syncScope);
  }

  void _detach(AgentComposerModel model) {
    model.removeListener(_syncScope);
    model.controller.removeListener(_syncScope);
  }

  void _syncScope() {
    final vm = widget.model.controller;
    final state = resolveAgentModelPickerState(widget.model);
    if (vm.id != _lastConversationId ||
        (!state.isPreConversation && (vm.busy || vm.hasUnresolvedSubmission)) ||
        state.choices.isEmpty) {
      _lastConversationId = vm.id;
      hideShadPopoverSafely(
        _modelPopover,
        isMounted: () => mounted,
        defer: false,
      );
    }
  }

  @override
  void deactivate() {
    hideShadPopoverSafely(_modelPopover, isMounted: () => mounted);
    super.deactivate();
  }

  @override
  void dispose() {
    _detach(widget.model);
    _modelPopover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final vm = model.controller;

    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[model, vm]),
      builder: (context, _) {
        final da = context.da;
        final state = resolveAgentModelPickerState(model);

        if (!state.isPreConversation && !vm.modelLoaded) {
          return ShadButton.ghost(
            size: ShadButtonSize.sm,
            onPressed: vm.loadModels,
            child: Text(
              '加载模型',
              style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
            ),
          );
        }

        final label = state.currentChoice != null
            ? '${state.currentChoice!['name']}'
            : (state.choices.isEmpty ? '默认模型' : '选择模型');
        final disabled =
            !state.isPreConversation &&
            (vm.modelBusy ||
                vm.hasPendingModel ||
                vm.busy ||
                vm.hasUnresolvedSubmission);
        final canOpenMenu = !disabled && state.choices.isNotEmpty;
        final compact = agentUsesTouchUi(context) || isCompactViewport(context);
        final hasReasoningEfforts = state.supportedEfforts.length >= 2;
        final effectiveEffort = state.effortState.effectiveEffort;
        final showEffortSuffixBase =
            hasReasoningEfforts && effectiveEffort != null;
        final shortEffort = effectiveEffort != null
            ? agentEffortShortLabel(effectiveEffort)
            : null;
        final fullSemanticLabel = hasReasoningEfforts
            ? '$label · 思考强度：${shortEffort ?? agentEffortAutoLabel}'
            : label;
        final tooltipLabel = hasReasoningEfforts
            ? '$label · 思考强度 ${shortEffort ?? agentEffortAutoLabel}'
            : '切换模型';
        final scope = AgentComposerLayoutScope.maybeOf(context);

        Widget buildTrigger() {
          return LayoutBuilder(
            builder: (context, constraints) {
              final layoutWidth =
                  scope?.composerWidth ??
                  (constraints.hasBoundedWidth
                      ? constraints.maxWidth
                      : MediaQuery.sizeOf(context).width);
              final squeezedBySupplement =
                  (scope?.hasSupplementButton ?? false) && layoutWidth < 460;
              final narrow = layoutWidth < 380;
              final hideSuffixByWidth =
                  layoutWidth < 320 ||
                  squeezedBySupplement ||
                  (constraints.hasBoundedWidth && constraints.maxWidth < 84);
              final showSuffix = showEffortSuffixBase && !hideSuffixByWidth;
              final targetCap = narrow ? 164.0 : 220.0;
              final maxTriggerWidth = constraints.hasBoundedWidth
                  ? math.min(targetCap, constraints.maxWidth)
                  : targetCap;
              final suffixColor = disabled
                  ? da.fgFaint
                  : state.effortState.isSessionOverride
                  ? da.accentFg
                  : da.ink2;

              return ListenableBuilder(
                listenable: _modelPopover,
                builder: (context, _) {
                  return Semantics(
                    button: true,
                    label: fullSemanticLabel,
                    excludeSemantics: true,
                    child: Tooltip(
                      message: _modelPopover.isOpen ? '' : tooltipLabel,
                      child: MouseRegion(
                        cursor: canOpenMenu
                            ? SystemMouseCursors.click
                            : SystemMouseCursors.basic,
                        onEnter: (_) => setState(() => _hovered = true),
                        onExit: (_) => setState(() => _hovered = false),
                        child: InkWell(
                          key: const ValueKey('agent-model-picker'),
                          borderRadius: da.borderRadiusControl,
                          onTap: canOpenMenu
                              ? () {
                                  Tooltip.dismissAllToolTips();
                                  if (compact) {
                                    showAgentModelPickerSheet(context, model);
                                  } else {
                                    _modelPopover.toggle();
                                  }
                                }
                              : null,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: maxTriggerWidth,
                            ),
                            child: DaAnimatedSurface(
                              duration: DaMotion.fadeFastOf(context),
                              curve: DaMotion.tactileCurve,
                              height: 32,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    (_hovered || _modelPopover.isOpen) &&
                                        canOpenMenu
                                    ? da.hover
                                    : Colors.transparent,
                                borderRadius: da.borderRadiusControl,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  if (vm.modelBusy ||
                                      (!state.isPreConversation &&
                                          vm.reasoningEffortBusy)) ...<Widget>[
                                    DaSpinner(
                                      color: da.accentFg,
                                      label: vm.modelBusy
                                          ? '正在读取模型'
                                          : '正在切换思考强度',
                                    ),
                                    const SizedBox(width: 5),
                                  ],
                                  Flexible(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: da.uiTextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: disabled
                                            ? da.fgFaint
                                            : da.fgMuted,
                                      ),
                                    ),
                                  ),
                                  if (showSuffix &&
                                      shortEffort != null) ...<Widget>[
                                    const SizedBox(width: 3),
                                    Text(
                                      '· $shortEffort',
                                      key: const ValueKey(
                                        'agent-model-effort-suffix',
                                      ),
                                      maxLines: 1,
                                      softWrap: false,
                                      style: da.uiTextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: suffixColor,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(width: 3),
                                  Icon(
                                    LucideIcons.chevronDown,
                                    size: 12,
                                    color: disabled ? da.fgFaint : da.fgMuted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          );
        }

        final trigger = buildTrigger();

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Flexible(
              child: compact
                  ? trigger
                  : ShadPopover(
                      controller: _modelPopover,
                      closeOnTapOutside: true,
                      // In shadcn_ui's ShadAnchorAuto, followerAnchor.y == -1
                      // shifts up by -overlayHeight so the popover floats
                      // strictly above the composer trigger without covering
                      // toolbar controls.
                      anchor: const ShadAnchorAuto(
                        offset: Offset(0, -8),
                        followerAnchor: Alignment.topCenter,
                        targetAnchor: Alignment.topCenter,
                        fallback: ShadAnchorAuto(
                          offset: Offset(0, 8),
                          followerAnchor: Alignment.bottomCenter,
                          targetAnchor: Alignment.bottomCenter,
                        ),
                      ),
                      padding: EdgeInsets.zero,
                      decoration: const ShadDecoration(
                        color: Colors.transparent,
                        border: ShadBorder.none,
                        shadows: <BoxShadow>[],
                      ),
                      popover: (popoverContext) => ListenableBuilder(
                        listenable: Listenable.merge(<Listenable>[model, vm]),
                        builder: (ctx, _) => AgentSoftPanel(
                          key: const ValueKey('agent-model-popover-surface'),
                          floating: true,
                          constraints: const BoxConstraints(
                            minWidth: 236,
                            maxWidth: 320,
                            maxHeight: 420,
                          ),
                          child: AgentModelPickerPanel(
                            model: model,
                            isSheet: false,
                          ),
                        ),
                      ),
                      child: trigger,
                    ),
            ),
            if (vm.hasPendingModel) ...<Widget>[
              const SizedBox(width: 6),
              Text(
                '切换失败',
                style: da.uiTextStyle(fontSize: 11.5, color: da.danger),
              ),
              ShadButton.ghost(
                size: ShadButtonSize.sm,
                onPressed: vm.modelBusy
                    ? null
                    : () => vm.chooseModel('', retry: true),
                child: const Text('重试切换'),
              ),
            ],
          ],
        );
      },
    );
  }
}

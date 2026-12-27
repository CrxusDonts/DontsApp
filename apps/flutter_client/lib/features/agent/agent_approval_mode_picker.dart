// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import 'agent_controller.dart';
import 'agent_mobile_layout.dart';
import 'agent_ui_kit.dart';

/// Opens the native approval-mode selector sheet. Reused by both
/// [AgentApprovalModePicker] and the mobile `[+]` composer control sheet.
Future<void> showAgentApprovalModeSheet(
  BuildContext context,
  AgentController controller,
) {
  return showAgentAdaptiveSheet<void>(
    context: context,
    title: '本对话执行与写入审批策略',
    scrollable: true,
    builder: (sheetContext) => ListenableBuilder(
      listenable: controller,
      builder: (ctx, _) {
        final da = ctx.da;
        final bypass = controller.approvalMode == 'bypass';
        Future<void> select(String nextMode) async {
          if (sheetContext.mounted) {
            Navigator.of(sheetContext).pop();
          }
          if (nextMode != controller.approvalMode) {
            await controller.setApprovalMode(nextMode);
          }
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (controller.approvalModeError case final err?)
              Container(
                margin: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: da.dangerTint,
                  borderRadius: da.borderRadiusMenuItem,
                ),
                child: Text(
                  err,
                  style: da.uiTextStyle(fontSize: 11.5, color: da.danger),
                ),
              ),
            _ApprovalOptionRow(
              icon: LucideIcons.shieldCheck,
              iconColor: da.ink2,
              title: '默认审批',
              description: '新建、修改文章和外部写入前先暂停确认',
              selected: !bypass,
              checkColor: da.accentFg,
              onTap: () => select('default'),
            ),
            const SizedBox(height: 4),
            _ApprovalOptionRow(
              icon: LucideIcons.zap,
              iconColor: da.accentFg,
              title: 'Bypass 免审批',
              description: '文章写入、收集和已授权操作自动执行；提问澄清与新授权仍暂停',
              selected: bypass,
              checkColor: da.accentFg,
              onTap: () => select('bypass'),
            ),
          ],
        );
      },
    ),
  );
}

class AgentApprovalModePicker extends StatefulWidget {
  const AgentApprovalModePicker({super.key, required this.controller});

  final AgentController controller;

  @override
  State<AgentApprovalModePicker> createState() =>
      _AgentApprovalModePickerState();
}

class _AgentApprovalModePickerState extends State<AgentApprovalModePicker> {
  final _popover = ShadPopoverController();
  bool _hovered = false;
  String? _lastConversationId;

  @override
  void initState() {
    super.initState();
    _lastConversationId = widget.controller.id;
    widget.controller.addListener(_syncScope);
  }

  @override
  void didUpdateWidget(covariant AgentApprovalModePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncScope);
      _lastConversationId = widget.controller.id;
      widget.controller.addListener(_syncScope);
      hideShadPopoverSafely(_popover, isMounted: () => mounted);
    }
  }

  void _syncScope() {
    if (widget.controller.id != _lastConversationId ||
        widget.controller.approvalModeBusy) {
      _lastConversationId = widget.controller.id;
      hideShadPopoverSafely(_popover, isMounted: () => mounted, defer: false);
    }
  }

  @override
  void deactivate() {
    hideShadPopoverSafely(_popover, isMounted: () => mounted);
    super.deactivate();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncScope);
    _popover.dispose();
    super.dispose();
  }

  Future<void> _selectMode(String nextMode, {VoidCallback? close}) async {
    (close ?? _popover.hide)();
    if (nextMode != widget.controller.approvalMode) {
      await widget.controller.setApprovalMode(nextMode);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ensureDaShadTheme(context, child: Builder(builder: _buildBody));
  }

  Widget _buildBody(BuildContext context) {
    final da = context.da;
    final compact = agentUsesTouchUi(context) || isCompactViewport(context);
    final vm = widget.controller;
    final mode = vm.approvalMode;
    final bypass = mode == 'bypass';
    final disabled = vm.approvalModeBusy;
    final pillColor = bypass
        ? da.warningTint
        : (_hovered && !disabled ? da.hover : Colors.transparent);
    final fgColor = disabled
        ? da.ink3
        : bypass
        ? da.warning
        : da.ink2;
    final triggerLabel = compact
        ? (bypass ? 'Bypass' : '审批')
        : (bypass ? 'Bypass 免审批' : '默认审批');

    Widget buildOptions({bool showHeader = true, VoidCallback? close}) =>
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (showHeader) ...<Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                child: Text(
                  '本对话执行与写入审批策略',
                  style: da.uiTextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: da.fgMuted,
                  ),
                ),
              ),
            ],
            if (vm.approvalModeError case final err?)
              Container(
                margin: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: da.dangerTint,
                  borderRadius: da.borderRadiusMenuItem,
                ),
                child: Text(
                  err,
                  style: da.uiTextStyle(fontSize: 11.5, color: da.danger),
                ),
              ),
            if (showHeader) ...<Widget>[
              Divider(height: 0.5, thickness: 0.5, color: da.hairline),
              const SizedBox(height: 4),
            ],
            _ApprovalOptionRow(
              icon: LucideIcons.shieldCheck,
              iconColor: da.ink2,
              title: '默认审批',
              description: '新建、修改文章和外部写入前先暂停确认',
              selected: !bypass,
              checkColor: da.accentFg,
              onTap: () => _selectMode('default', close: close),
            ),
            const SizedBox(height: 4),
            _ApprovalOptionRow(
              icon: LucideIcons.zap,
              iconColor: da.accentFg,
              title: 'Bypass 免审批',
              description: '文章写入、收集和已授权操作自动执行；提问澄清与新授权仍暂停',
              selected: bypass,
              checkColor: da.accentFg,
              onTap: () => _selectMode('bypass', close: close),
            ),
          ],
        );

    final trigger = Tooltip(
      message: bypass ? '当前为 Bypass 免审批模式，点击切换' : '当前为默认审批模式，点击切换',
      child: MouseRegion(
        cursor: disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          key: const ValueKey('agent-approval-mode-picker'),
          borderRadius: da.borderRadiusControl,
          onTap: disabled
              ? null
              : () {
                  if (compact) {
                    showAgentApprovalModeSheet(context, vm);
                  } else {
                    _popover.toggle();
                  }
                },
          child: Semantics(
            button: true,
            label: bypass ? 'Bypass 免审批' : '默认审批',
            child: DaAnimatedSurface(
              duration: DaMotion.fadeFastOf(context),
              curve: DaMotion.tactileCurve,
              height: 32,
              padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8),
              decoration: BoxDecoration(
                color: pillColor,
                borderRadius: da.borderRadiusControl,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (vm.approvalModeBusy) ...<Widget>[
                    DaSpinner(color: fgColor, label: '正在切换审批模式'),
                    const SizedBox(width: 4),
                  ] else ...<Widget>[
                    Icon(
                      bypass ? LucideIcons.zap : LucideIcons.shieldCheck,
                      size: 13,
                      color: fgColor,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      triggerLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: da.uiTextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: fgColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(LucideIcons.chevronDown, size: 11.5, color: fgColor),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (compact) return trigger;

    return ShadPopover(
      controller: _popover,
      anchor: const ShadAnchorAuto(
        offset: Offset(0, -6),
        followerAnchor: Alignment.topCenter,
        targetAnchor: Alignment.topCenter,
        fallback: ShadAnchorAuto(
          offset: Offset(0, 6),
          followerAnchor: Alignment.bottomCenter,
          targetAnchor: Alignment.bottomCenter,
        ),
      ),
      padding: const EdgeInsets.all(8),
      popover: (_) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 236, maxWidth: 268),
        child: buildOptions(),
      ),
      child: trigger,
    );
  }
}

class _ApprovalOptionRow extends StatefulWidget {
  const _ApprovalOptionRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.description,
    required this.selected,
    required this.checkColor,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String description;
  final bool selected;
  final Color checkColor;
  final VoidCallback onTap;

  @override
  State<_ApprovalOptionRow> createState() => _ApprovalOptionRowState();
}

class _ApprovalOptionRowState extends State<_ApprovalOptionRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return ensureDaShadTheme(context, child: Builder(builder: _buildBody));
  }

  Widget _buildBody(BuildContext context) {
    final da = context.da;
    final compact = agentUsesTouchUi(context) || isCompactViewport(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: compact ? 48 : 0),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 8,
            vertical: compact ? 10 : 7,
          ),
          decoration: BoxDecoration(
            color: _hovered || widget.selected ? da.hover : Colors.transparent,
            borderRadius: da.borderRadiusMenuItem,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(widget.icon, size: 15, color: widget.iconColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            widget.title,
                            style: da.uiTextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: da.fg,
                            ),
                          ),
                        ),
                        if (widget.selected)
                          Icon(
                            LucideIcons.check,
                            size: 13.5,
                            color: widget.checkColor,
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.description,
                      style: da.uiTextStyle(
                        fontSize: 11,
                        height: 1.35,
                        color: da.fgMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

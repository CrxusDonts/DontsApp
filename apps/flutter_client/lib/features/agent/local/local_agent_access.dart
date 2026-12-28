// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../app/responsive_layout.dart';
import '../../../ui/core/ui_core.dart';
import '../agent_mobile_layout.dart';
import '../agent_ui_kit.dart';
import 'local_agent_storage.dart';

String localAccessLabel(LocalAccess access) =>
    access == LocalAccess.execute ? '可执行 · Shell' : access.label;

const localShellNotice =
    '任意 Shell 命令可修改或删除项目文件。批准整条命令后不会逐个文件再确认。命令不能联网，输出经服务端发给模型。退出码非零、停止或超时都不会回滚。';

/// Aligns with Cloud Agent's [AgentApprovalModePicker]: a calm borderless
/// toolbar pill in read mode, subtle accent tint when armed for edits, warm
/// warning tint when armed for Shell commands, and a rich popover listing the
/// exact permission scope before selection.
class LocalAccessMenu extends StatefulWidget {
  const LocalAccessMenu({
    super.key,
    required this.value,
    required this.enabled,
    required this.shellAvailable,
    this.shellUnavailable = false,
    required this.onChanged,
  });

  final LocalAccess value;
  final bool enabled;
  final bool shellAvailable;
  final bool shellUnavailable;
  final ValueChanged<LocalAccess> onChanged;

  @override
  State<LocalAccessMenu> createState() => _LocalAccessMenuState();
}

class _LocalAccessMenuState extends State<LocalAccessMenu> {
  final _popover = ShadPopoverController();
  bool _hovered = false;

  @override
  void didUpdateWidget(covariant LocalAccessMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.shellAvailable != widget.shellAvailable) {
      hideShadPopoverSafely(_popover, isMounted: () => mounted);
    }
  }

  @override
  void deactivate() {
    hideShadPopoverSafely(_popover, isMounted: () => mounted);
    super.deactivate();
  }

  @override
  void dispose() {
    _popover.dispose();
    super.dispose();
  }

  void _select(LocalAccess next, {VoidCallback? close}) {
    (close ?? _popover.hide)();
    widget.onChanged(next);
  }

  Future<void> _openSheet(BuildContext context) {
    return showAgentAdaptiveSheet<void>(
      context: context,
      title: '本轮项目权限',
      scrollable: true,
      builder: (sheetContext) => _buildOptions(
        sheetContext,
        showHeader: false,
        close: () {
          if (sheetContext.mounted) Navigator.of(sheetContext).pop();
        },
      ),
    );
  }

  Widget _buildOptions(
    BuildContext context, {
    bool showHeader = true,
    VoidCallback? close,
  }) {
    final da = context.da;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
            child: Text(
              '本轮项目权限 · 发送后恢复只读',
              style: da.uiTextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: da.fgMuted,
              ),
            ),
          ),
          Divider(height: 0.5, thickness: 0.5, color: da.hairline),
          const SizedBox(height: 4),
        ],
        _AccessOptionRow(
          icon: LucideIcons.eye,
          iconColor: da.ink2,
          title: LocalAccess.read.label,
          description: '浏览目录、搜索和读取项目文件',
          selected: widget.value == LocalAccess.read,
          checkColor: da.accentFg,
          onTap: () => _select(LocalAccess.read, close: close),
        ),
        const SizedBox(height: 4),
        _AccessOptionRow(
          icon: LucideIcons.filePenLine,
          iconColor: da.accentFg,
          title: LocalAccess.edit.label,
          description: '新建或修改文件前逐项预览确认',
          selected: widget.value == LocalAccess.edit,
          checkColor: da.accentFg,
          onTap: () => _select(LocalAccess.edit, close: close),
        ),
        if (widget.shellAvailable) ...[
          const SizedBox(height: 4),
          _AccessOptionRow(
            icon: LucideIcons.terminal,
            iconColor: da.warning,
            title: '可执行 · 任意 Shell（/bin/sh）',
            description: '每条命令需单独确认。$localShellNotice',
            descriptionColor: da.warning,
            selected: widget.value == LocalAccess.execute,
            checkColor: da.warning,
            onTap: () => _select(LocalAccess.execute, close: close),
          ),
        ] else if (widget.shellUnavailable) ...[
          const SizedBox(height: 6),
          Divider(height: 0.5, thickness: 0.5, color: da.hairline),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
            child: Text(
              '当前环境不支持隔离命令。',
              style: da.uiTextStyle(fontSize: 11, color: da.fgMuted),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ensureDaShadTheme(context, child: Builder(builder: _buildBody));
  }

  Widget _buildBody(BuildContext context) {
    final da = context.da;
    final compact = agentUsesTouchUi(context) || isCompactViewport(context);
    final disabled = !widget.enabled;
    final (icon, bg, fg) = switch (widget.value) {
      LocalAccess.read => (
        LucideIcons.eye,
        _hovered && !disabled ? da.hover : Colors.transparent,
        disabled ? da.ink3 : da.ink2,
      ),
      LocalAccess.edit => (
        LucideIcons.filePenLine,
        da.accentSoft,
        disabled ? da.ink3 : da.accentFg,
      ),
      LocalAccess.execute => (
        LucideIcons.terminal,
        da.warningTint,
        disabled ? da.ink3 : da.warning,
      ),
    };
    final trigger = Tooltip(
      message: '项目权限',
      child: MouseRegion(
        cursor: disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          key: const ValueKey('local-access-picker'),
          borderRadius: da.borderRadiusControl,
          onTap: disabled
              ? null
              : () {
                  if (compact) {
                    _openSheet(context);
                  } else {
                    _popover.toggle();
                  }
                },
          child: Semantics(
            button: true,
            label: '项目权限 · ${localAccessLabel(widget.value)}',
            child: DaAnimatedSurface(
              duration: DaMotion.fadeFastOf(context),
              curve: DaMotion.tactileCurve,
              height: 32,
              padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: da.borderRadiusControl,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 13, color: fg),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      localAccessLabel(widget.value),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: da.uiTextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(LucideIcons.chevronDown, size: 11.5, color: fg),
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
      closeOnTapOutside: true,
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
      popover: (popoverContext) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 260, maxWidth: 324),
        child: _buildOptions(popoverContext),
      ),
      child: trigger,
    );
  }
}

class _AccessOptionRow extends StatefulWidget {
  const _AccessOptionRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.description,
    this.descriptionColor,
    required this.selected,
    required this.checkColor,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String description;
  final Color? descriptionColor;
  final bool selected;
  final Color checkColor;
  final VoidCallback onTap;

  @override
  State<_AccessOptionRow> createState() => _AccessOptionRowState();
}

class _AccessOptionRowState extends State<_AccessOptionRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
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
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(widget.icon, size: 15, color: widget.iconColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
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
                        height: 1.4,
                        color: widget.descriptionColor ?? da.fgMuted,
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

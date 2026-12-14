// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import 'agent_ui_kit.dart';

class AgentComposerContextMenu extends StatefulWidget {
  const AgentComposerContextMenu({
    super.key,
    required this.enabled,
    required this.onOrganizeCapture,
    required this.onPickFiles,
    required this.onPasteImage,
    required this.onPickContext,
    this.readOnly = false,
    this.onToggleReadOnly,
    this.scopeKey,
  });

  final bool enabled;
  final VoidCallback? onOrganizeCapture;
  final VoidCallback onPickFiles, onPasteImage;
  final ValueChanged<String> onPickContext;
  final bool readOnly;
  final VoidCallback? onToggleReadOnly;
  final Object? scopeKey;

  @override
  State<AgentComposerContextMenu> createState() =>
      _AgentComposerContextMenuState();
}

class _AgentComposerContextMenuState extends State<AgentComposerContextMenu> {
  final _contextPopover = ShadPopoverController();

  @override
  void didUpdateWidget(covariant AgentComposerContextMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!widget.enabled && oldWidget.enabled) ||
        widget.scopeKey != oldWidget.scopeKey) {
      hideShadPopoverSafely(_contextPopover, isMounted: () => mounted);
    }
  }

  @override
  void deactivate() {
    hideShadPopoverSafely(_contextPopover, isMounted: () => mounted);
    super.deactivate();
  }

  @override
  void dispose() {
    _contextPopover.dispose();
    super.dispose();
  }

  Widget _buildOptions({required VoidCallback close}) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      if (widget.onToggleReadOnly != null)
        _ComposerContextOption(
          icon: LucideIcons.eye,
          label: widget.readOnly ? '取消本次只读' : '本次只读',
          onTap: () {
            close();
            widget.onToggleReadOnly?.call();
          },
        ),
      if (widget.onOrganizeCapture != null && !widget.readOnly)
        _ComposerContextOption(
          icon: LucideIcons.fileText,
          label: '按卡片生成文章',
          onTap: () {
            close();
            widget.onOrganizeCapture?.call();
          },
        ),
      _ComposerContextOption(
        icon: LucideIcons.upload,
        label: '添加本地文件',
        onTap: () {
          close();
          widget.onPickFiles();
        },
      ),
      _ComposerContextOption(
        icon: LucideIcons.clipboardPaste,
        label: '粘贴图片',
        onTap: () {
          close();
          widget.onPasteImage();
        },
      ),
      _ComposerContextOption(
        icon: LucideIcons.fileText,
        label: '添加页面',
        onTap: () {
          close();
          widget.onPickContext('document');
        },
      ),
      _ComposerContextOption(
        icon: LucideIcons.inbox,
        label: '添加收集卡片',
        onTap: () {
          close();
          widget.onPickContext('capture');
        },
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final compact = isCompactViewport(context);

    final trigger = AgentSoftIconButton(
      tooltip: '添加上下文',
      icon: LucideIcons.plus,
      iconSize: 18,
      onPressed: !widget.enabled
          ? null
          : () {
              if (!compact) {
                _contextPopover.toggle();
                return;
              }
              showAgentAdaptiveSheet<void>(
                context: context,
                title: '添加上下文',
                builder: (sheetContext) => _buildOptions(
                  close: () => Navigator.of(sheetContext).pop(),
                ),
              );
            },
    );
    if (compact) return trigger;

    return ShadPopover(
      controller: _contextPopover,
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
      padding: const EdgeInsets.all(6),
      popover: (_) => SizedBox(
        width: 176,
        child: _buildOptions(close: _contextPopover.hide),
      ),
      child: trigger,
    );
  }
}

class _ComposerContextOption extends StatelessWidget {
  const _ComposerContextOption({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final compact = isCompactViewport(context);
    return InkWell(
      onTap: onTap,
      borderRadius: da.borderRadiusMenuItem,
      child: Container(
        constraints: BoxConstraints(minHeight: compact ? 44 : 34),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: <Widget>[
            Icon(icon, size: compact ? 16 : 14, color: da.fgMuted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: da.uiTextStyle(
                  fontSize: compact ? 14 : 13,
                  color: da.fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

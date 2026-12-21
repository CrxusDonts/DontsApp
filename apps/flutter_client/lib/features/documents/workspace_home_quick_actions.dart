// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';

class WorkspaceHomeQuickActions extends StatelessWidget {
  const WorkspaceHomeQuickActions({
    super.key,
    required this.compact,
    required this.onCreate,
    required this.onImportMarkdown,
    this.onImportHtml,
    this.onQuickCapture,
    this.onShowAllDocuments,
    this.onSearch,
    this.onAskAgent,
    this.onOpenCaptures,
  });

  final bool compact;
  final VoidCallback onCreate;
  final VoidCallback onImportMarkdown;
  final VoidCallback? onImportHtml;
  final VoidCallback? onQuickCapture;
  final VoidCallback? onShowAllDocuments;
  final VoidCallback? onSearch;
  final VoidCallback? onAskAgent;
  final VoidCallback? onOpenCaptures;

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[
      _QuickActionTile(
        icon: LucideIcons.filePlus2,
        label: '新建页面',
        amber: true,
        compact: compact,
        onTap: onCreate,
      ),
      if (onQuickCapture != null)
        _QuickActionTile(
          icon: LucideIcons.penLine,
          label: '随手记',
          compact: compact,
          onTap: onQuickCapture!,
        ),
      _ImportQuickActionTile(
        compact: compact,
        hasHtml: onImportHtml != null,
        onImportMarkdown: onImportMarkdown,
        onImportHtml: () => onImportHtml?.call(),
      ),
      if (onAskAgent != null)
        _QuickActionTile(
          icon: LucideIcons.sparkles,
          label: '问 Agent',
          compact: compact,
          onTap: onAskAgent!,
        )
      else if (onShowAllDocuments != null)
        _QuickActionTile(
          icon: LucideIcons.files,
          label: '全部页面',
          compact: compact,
          onTap: onShowAllDocuments!,
        )
      else if (onOpenCaptures != null)
        _QuickActionTile(
          icon: LucideIcons.inbox,
          label: '收集箱',
          compact: compact,
          onTap: onOpenCaptures!,
        ),
    ];

    final gap = compact ? 10.0 : 12.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 310 && tiles.length > 2) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: tiles[0]),
                  SizedBox(width: gap),
                  Expanded(child: tiles[1]),
                ],
              ),
              SizedBox(height: gap),
              Row(
                children: [
                  for (var i = 2; i < tiles.length; i++) ...[
                    if (i > 2) SizedBox(width: gap),
                    Expanded(child: tiles[i]),
                  ],
                ],
              ),
            ],
          );
        }
        return Semantics(
          container: true,
          label: '快捷操作',
          child: Row(
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) SizedBox(width: gap),
                Expanded(child: tiles[i]),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _QuickActionTile extends StatefulWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.amber = false,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool amber;
  final bool compact;

  @override
  State<_QuickActionTile> createState() => _QuickActionTileState();
}

class _QuickActionTileState extends State<_QuickActionTile> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final tile = DaGlassPanel(
      radius: da.radiusTile,
      height: widget.compact ? 68 : 76,
      child: DaAnimatedSurface(
        duration: DaMotion.fadeOverlayOf(context),
        curve: DaMotion.snappyCurve,
        decoration: BoxDecoration(
          color: _hovered || _pressed ? da.hover : Colors.transparent,
          borderRadius: da.borderRadiusTile,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                widget.icon,
                size: 21,
                color: widget.amber ? da.amber : da.ink2,
              ),
              const SizedBox(height: 6),
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: da.uiTextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  height: 1.2,
                  color: da.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Semantics(
      button: true,
      label: widget.label,
      child: DaPressFeedback(
        variant: DaPressVariant.capsule,
        onTap: widget.onTap,
        onHoverChanged: (hovered) => setState(() => _hovered = hovered),
        onPressedChanged: (pressed) => setState(() => _pressed = pressed),
        child: tile,
      ),
    );
  }
}

class _ImportQuickActionTile extends StatefulWidget {
  const _ImportQuickActionTile({
    required this.compact,
    required this.hasHtml,
    required this.onImportMarkdown,
    required this.onImportHtml,
  });

  final bool compact;
  final bool hasHtml;
  final VoidCallback onImportMarkdown;
  final VoidCallback onImportHtml;

  @override
  State<_ImportQuickActionTile> createState() => _ImportQuickActionTileState();
}

class _ImportQuickActionTileState extends State<_ImportQuickActionTile> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final reduced = DaMotion.isReduced(context);
    final engaged = _pressed && !reduced;
    Widget tile = DaGlassPanel(
      radius: da.radiusTile,
      height: widget.compact ? 68 : 76,
      child: DaAnimatedSurface(
        duration: DaMotion.fadeOverlayOf(context),
        curve: DaMotion.snappyCurve,
        decoration: BoxDecoration(
          color: _hovered || _pressed ? da.hover : Colors.transparent,
          borderRadius: da.borderRadiusTile,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(LucideIcons.upload, size: 21, color: da.ink2),
              const SizedBox(height: 6),
              Text(
                '导入',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: da.uiTextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  height: 1.2,
                  color: da.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!reduced) {
      tile = AnimatedScale(
        scale: engaged ? 0.97 : 1.0,
        duration: DaMotion.tactileDuration,
        curve: DaMotion.tactileCurve,
        child: AnimatedOpacity(
          opacity: engaged ? 0.72 : 1.0,
          duration: DaMotion.fadeFastOf(context),
          curve: DaMotion.tactileCurve,
          child: tile,
        ),
      );
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Listener(
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: DaPopupMenuButton<bool>(
          tooltip: '导入',
          padding: EdgeInsets.zero,
          onSelected: (html) =>
              html ? widget.onImportHtml() : widget.onImportMarkdown(),
          itemBuilder: (menuContext) => [
            daPopupMenuItem<bool>(
              menuContext,
              value: false,
              icon: LucideIcons.fileUp,
              label: '导入 Markdown',
            ),
            if (widget.hasHtml)
              daPopupMenuItem<bool>(
                menuContext,
                value: true,
                icon: LucideIcons.code,
                label: '导入 HTML',
              ),
          ],
          child: tile,
        ),
      ),
    );
  }
}

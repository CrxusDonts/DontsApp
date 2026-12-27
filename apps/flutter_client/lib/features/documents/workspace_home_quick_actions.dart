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
        emphasized: true,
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
    this.emphasized = false,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool emphasized;
  final bool compact;

  @override
  State<_QuickActionTile> createState() => _QuickActionTileState();
}

class _QuickActionTileState extends State<_QuickActionTile> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tile = _ActionSurface(
      icon: widget.icon,
      label: widget.label,
      compact: widget.compact,
      active: _hovered || _pressed,
      emphasized: widget.emphasized,
    );

    return Semantics(
      button: true,
      label: widget.label,
      child: DaPressFeedback(
        focusRadius: context.da.borderRadiusTile,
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
    final reduced = DaMotion.isReduced(context);
    final engaged = _pressed && !reduced;
    Widget tile = _ActionSurface(
      icon: LucideIcons.upload,
      label: '导入',
      compact: widget.compact,
      active: _hovered || _pressed,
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
          borderRadius: context.da.borderRadiusTile,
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

/// Import and direct actions use one layout. Switch to a stacked label when
/// the available tile width cannot fit a scaled label beside its icon.
class _ActionSurface extends StatelessWidget {
  const _ActionSurface({
    required this.label,
    required this.icon,
    required this.compact,
    required this.active,
    this.emphasized = false,
  });

  final IconData icon;
  final String label;
  final bool compact;
  final bool active;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scaled = MediaQuery.textScalerOf(context).scale(14);
        final stacked = compact || constraints.maxWidth < 70 + scaled * 4;
        final glyph = Icon(
          icon,
          size: 18,
          color: emphasized ? da.accentFg : da.ink2,
        );
        final title = Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: da.uiTextStyle(
            fontSize: stacked ? 13 : 14,
            fontWeight: FontWeight.w500,
            height: 1.25,
          ),
        );
        return DaAnimatedSurface(
          duration: DaMotion.fadeOverlayOf(context),
          curve: DaMotion.snappyCurve,
          padding: EdgeInsets.symmetric(
            horizontal: stacked ? 4 : 12,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: active ? da.well : da.surface,
            border: Border.all(color: active ? da.control : da.hairline),
            borderRadius: da.borderRadiusTile,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: stacked ? 46 : 38),
            child: stacked
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [glyph, const SizedBox(height: 6), title],
                  )
                : Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: emphasized
                              ? da.accentSoft
                              : (active ? da.surface : da.well),
                          borderRadius: da.borderRadiusRibbon,
                        ),
                        child: glyph,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: title),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

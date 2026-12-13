// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:dontsapp_client/ui/core/ui_core.dart';

import 'capture_models.dart';

/// Native capsule button with Glow primary CTA, frosted glass secondary,
/// quiet hover state, and zero Material ripple.
class CaptureActionButton extends StatefulWidget {
  const CaptureActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.danger = false,
    this.busy = false,
    this.busyLabel,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool primary;
  final bool danger;
  final bool busy;
  final String? busyLabel;
  final bool compact;

  @override
  State<CaptureActionButton> createState() => _CaptureActionButtonState();
}

class _CaptureActionButtonState extends State<CaptureActionButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final reduced = DaMotion.isReduced(context);
    final enabled = widget.onPressed != null && !widget.busy;

    final Color bg;
    final Color fg;
    final Color border;
    final List<BoxShadow>? shadows;
    if (widget.primary) {
      bg = !enabled
          ? da.glow.withValues(alpha: 0.45)
          : _hovered
          ? da.glowHover
          : da.glow;
      fg = enabled ? da.onGlow : da.onGlow.withValues(alpha: 0.55);
      border = da.rimFlat;
      shadows = enabled ? da.shadowGlass : null;
    } else if (widget.danger) {
      bg = _hovered && enabled ? da.dangerTint : da.glassChrome;
      fg = enabled ? da.danger : da.danger.withValues(alpha: 0.45);
      border = da.danger.withValues(alpha: enabled ? 0.3 : 0.14);
      shadows = da.shadowGlass;
    } else {
      bg = _hovered && enabled ? da.well : da.glassChrome;
      fg = enabled ? da.ink : da.ink3;
      border = da.rimFlat;
      shadows = da.shadowGlass;
    }

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: enabled ? widget.onPressed : null,
        child: Semantics(
          button: true,
          enabled: enabled,
          label: widget.busy
              ? (widget.busyLabel ?? widget.label)
              : widget.label,
          excludeSemantics: true,
          liveRegion: widget.busy,
          child: AnimatedScale(
            scale: _pressed && enabled && !reduced ? 0.98 : 1.0,
            duration: DaMotion.pressOf(context),
            curve: DaMotion.curve,
            child: AnimatedContainer(
              duration: DaMotion.overlayOf(context),
              curve: DaMotion.curve,
              height: widget.compact ? 30 : 34,
              padding: EdgeInsets.symmetric(
                horizontal: widget.compact ? 12 : 14,
              ),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: da.borderRadiusFull,
                border: Border.all(color: border, width: 0.5),
                boxShadow: shadows,
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: DaBusyLabel(
                  busy: widget.busy,
                  label: widget.label,
                  busyLabel: widget.busyLabel ?? widget.label,
                  leading: widget.icon == null
                      ? null
                      : Icon(widget.icon, size: 14, color: fg),
                  style: da.uiTextStyle(
                    fontSize: widget.compact ? 12 : 13,
                    fontWeight: widget.primary
                        ? FontWeight.w600
                        : FontWeight.w500,
                    height: 1.2,
                    color: fg,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Native capsule tag chip with optional filter click, AI badge, and delete button.
class CaptureTagChip extends StatefulWidget {
  const CaptureTagChip({
    super.key,
    required this.label,
    this.prefix = '#',
    this.suggested = false,
    this.active = false,
    this.onTap,
    this.onDelete,
    this.deleteTooltip,
  });

  final String label;
  final String prefix;
  final bool suggested;
  final bool active;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  final String? deleteTooltip;

  @override
  State<CaptureTagChip> createState() => _CaptureTagChipState();
}

class _CaptureTagChipState extends State<CaptureTagChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final bg = widget.suggested
        ? da.accentSoft
        : widget.active
        ? da.segmentThumb
        : _hovered && widget.onTap != null
        ? Color.alphaBlend(da.hover, da.well)
        : da.well;
    final fg = widget.suggested
        ? da.accentFg
        : widget.active
        ? da.ink
        : da.ink2;

    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: DaAnimatedSurface(
        duration: DaMotion.fastOf(context),
        curve: DaMotion.curve,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: da.borderRadiusFull,
          border: widget.active
              ? Border.all(color: da.rimFlat, width: 0.5)
              : null,
          boxShadow: widget.active ? da.shadowSegment : const <BoxShadow>[],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  10,
                  4.5,
                  widget.onDelete == null ? 10 : 4,
                  4.5,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.suggested) ...[
                      Icon(LucideIcons.sparkles, size: 11, color: da.amber),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      '${widget.prefix}${widget.label}',
                      style: da.uiTextStyle(
                        fontSize: 12,
                        fontWeight: widget.active
                            ? FontWeight.w600
                            : FontWeight.w500,
                        height: 1.25,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (widget.onDelete != null)
              Tooltip(
                message: widget.deleteTooltip ?? '移除标签 ${widget.label}',
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onDelete,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(2, 4, 7, 4),
                      child: Icon(LucideIcons.x, size: 11, color: da.ink3),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Controlled floating frosted-glass capsule toast (undo receipts & quick confirmations).
///
/// Works identically inside [ShadApp] and standalone [MaterialApp] widget tests.
class CaptureFloatingToast extends StatelessWidget {
  const CaptureFloatingToast({
    super.key,
    required this.notice,
    required this.onDismiss,
  });

  final CaptureToastNotice notice;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Material(
      color: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: DaGlassCapsule(
          material: DaGlassMaterial.chrome,
          shadows: da.shadowOverlay,
          padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  notice.message,
                  style: da.uiTextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                    color: da.ink,
                  ),
                ),
              ),
              if (notice.actionLabel != null && notice.onAction != null) ...[
                const SizedBox(width: 12),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: notice.onAction,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: da.glow,
                        borderRadius: da.borderRadiusFull,
                      ),
                      child: Text(
                        notice.actionLabel!,
                        style: da.uiTextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                          color: da.onGlow,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: onDismiss,
                  child: Tooltip(
                    message: '关闭通知',
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(LucideIcons.x, size: 14, color: da.ink2),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Native glass skeleton card list used during initial inbox loading.
class CaptureLoadingSkeleton extends StatelessWidget {
  const CaptureLoadingSkeleton({
    super.key,
    required this.masonry,
    required this.width,
  });

  final bool masonry;
  final double width;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final columns = masonry ? (width >= 840 ? 3 : (width >= 540 ? 2 : 1)) : 1;
    Widget card(int lines) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DaGlassPanel(
        radius: da.radiusPanel,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 12,
                  decoration: BoxDecoration(
                    color: da.well,
                    borderRadius: da.borderRadiusFull,
                  ),
                ),
                const Spacer(),
                Container(
                  width: 24,
                  height: 12,
                  decoration: BoxDecoration(
                    color: da.well,
                    borderRadius: da.borderRadiusFull,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '这是一条正在加载中的收藏卡片标题占位内容',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: da.uiTextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < lines; i++) ...[
              Text(
                i == lines - 1
                    ? '用于保持安静阅读加载节奏的简短摘要占位。'
                    : '卡片正文摘要占位行，模拟收集箱真实阅读密度与行距节奏。',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: da.uiTextStyle(fontSize: 12.5, color: da.ink2),
              ),
              if (i + 1 < lines) const SizedBox(height: 4),
            ],
          ],
        ),
      ),
    );

    if (columns == 1) {
      return DaSkeleton(
        enabled: true,
        child: Column(children: [card(2), card(3), card(2)]),
      );
    }

    return DaSkeleton(
      enabled: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var col = 0; col < columns; col++) ...[
            if (col > 0) const SizedBox(width: 12),
            Expanded(
              child: Column(
                children: [card(col.isEven ? 3 : 2), card(col.isEven ? 2 : 3)],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

import 'dart:math' as math;

// Shares Flutter Material primitives with workspace screens and toast helpers.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../app/workspace_navigation.dart';
import 'da_motion.dart';
import 'da_overlay.dart';
import 'da_status.dart';
import 'da_tokens.dart';

/// Shows a lightweight Native floating capsule toast notification using
/// [ShadToaster] when available, falling back to an identically styled
/// floating capsule [SnackBar] inside isolated tests.
///
/// Uses [DaTokens.readingSurfaceSolid] (zero `BackdropFilter`) so toasts stay
/// crisp over embedded `EditorView`s, and automatically clears the `62px`
/// mobile floating bottom navigation bar on compact viewports.
void showDaToast(
  BuildContext context,
  String message, {
  DaStatusTone tone = DaStatusTone.neutral,
  Duration? duration,
  String? actionLabel,
  VoidCallback? onAction,
  bool? showCloseIcon,
}) {
  final da = context.da;
  final compact = isCompactViewport(context);
  final bottomPadding = MediaQuery.maybePaddingOf(context)?.bottom ?? 0.0;
  final bottomOffset =
      bottomPadding + (compact ? kWorkspaceMobileBottomNavClearance : 20.0);
  final effectiveDuration =
      duration ??
      (tone == DaStatusTone.danger
          ? const Duration(seconds: 4)
          : const Duration(milliseconds: 2800));
  final hasAction = actionLabel != null && onAction != null;
  final displayClose = showCloseIcon ?? hasAction;

  final (
    Color bg,
    Color fg,
    Color borderColor,
    IconData? icon,
    Color iconColor,
  ) = switch (tone) {
    DaStatusTone.danger => (
      Color.alphaBlend(da.dangerTint, da.readingSurfaceSolid),
      da.danger,
      da.danger.withValues(alpha: 0.36),
      LucideIcons.circleAlert,
      da.danger,
    ),
    DaStatusTone.warning => (
      da.readingSurfaceSolid,
      da.ink,
      daOverlayRimColor(da),
      LucideIcons.triangleAlert,
      da.amber,
    ),
    DaStatusTone.success => (
      da.readingSurfaceSolid,
      da.ink,
      daOverlayRimColor(da),
      LucideIcons.circleCheck,
      da.success,
    ),
    DaStatusTone.primary => (
      da.readingSurfaceSolid,
      da.ink,
      daOverlayRimColor(da),
      LucideIcons.sparkles,
      da.amber,
    ),
    DaStatusTone.neutral => (
      da.readingSurfaceSolid,
      da.ink,
      daOverlayRimColor(da),
      null,
      da.ink2,
    ),
  };

  Widget buildContent({required VoidCallback onDismiss}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (icon != null) ...<Widget>[
          Icon(icon, size: 15, color: iconColor),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            message,
            style: da.uiTextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              height: 1.35,
              color: fg,
            ),
          ),
        ),
        if (hasAction) ...<Widget>[
          const SizedBox(width: 12),
          _DaToastActionPill(
            label: actionLabel,
            onPressed: () {
              onDismiss();
              onAction();
            },
          ),
        ],
        if (displayClose) ...<Widget>[
          const SizedBox(width: 6),
          _DaToastCloseButton(onPressed: onDismiss),
        ],
      ],
    );
  }

  final toaster = ShadToaster.maybeOf(context);
  if (toaster != null) {
    final horizontalEnd = displayClose ? 10.0 : (hasAction ? 10.0 : 16.0);
    toaster.show(
      ShadToast(
        alignment: Alignment.bottomCenter,
        offset: Offset(16, bottomOffset),
        duration: effectiveDuration,
        backgroundColor: bg,
        radius: da.borderRadiusFull,
        shadows: da.shadowGlass,
        constraints: const BoxConstraints(maxWidth: 440),
        border: ShadBorder.all(
          color: borderColor,
          radius: da.borderRadiusFull,
          width: 0.5,
        ),
        padding: EdgeInsets.fromLTRB(16, 9, horizontalEnd, 9),
        mainAxisSize: MainAxisSize.min,
        closeIcon: const SizedBox.shrink(),
        animateIn: DaMotion.toastInEffects(context),
        animateOut: DaMotion.toastOutEffects(context),
        description: buildContent(onDismiss: () => toaster.hide()),
      ),
    );
    return;
  }

  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final viewportWidth = MediaQuery.maybeSizeOf(context)?.width;
  final floatBottomLeft = viewportWidth != null && viewportWidth >= 600;
  final snackMargin = floatBottomLeft
      ? EdgeInsets.fromLTRB(16, 0, math.max(16.0, viewportWidth - 280.0), 12)
      : EdgeInsets.fromLTRB(16, 0, 16, bottomOffset);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: buildContent(onDismiss: messenger.hideCurrentSnackBar),
        duration: effectiveDuration,
        behavior: SnackBarBehavior.floating,
        backgroundColor: bg,
        elevation: da.brightness == Brightness.light ? 8 : 0,
        padding: EdgeInsets.fromLTRB(
          16,
          9,
          displayClose || hasAction ? 10 : 16,
          9,
        ),
        margin: snackMargin,
        shape: RoundedRectangleBorder(
          borderRadius: da.borderRadiusFull,
          side: BorderSide(color: borderColor, width: 0.5),
        ),
      ),
    );
}

class _DaToastActionPill extends StatefulWidget {
  const _DaToastActionPill({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  State<_DaToastActionPill> createState() => _DaToastActionPillState();
}

class _DaToastActionPillState extends State<_DaToastActionPill> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final reduced = DaMotion.isReduced(context);
    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: AnimatedScale(
            scale: _pressed && !reduced ? 0.97 : 1.0,
            duration: DaMotion.pressOf(context),
            curve: DaMotion.curve,
            child: AnimatedContainer(
              duration: DaMotion.overlayOf(context),
              curve: DaMotion.curve,
              decoration: BoxDecoration(
                color: _hovered ? da.glowHover : da.glow,
                borderRadius: da.borderRadiusFull,
                border: Border.all(color: da.rimFlat, width: 0.5),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              child: Text(
                widget.label,
                style: da.uiTextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                  color: da.onGlow,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DaToastCloseButton extends StatefulWidget {
  const _DaToastCloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  State<_DaToastCloseButton> createState() => _DaToastCloseButtonState();
}

class _DaToastCloseButtonState extends State<_DaToastCloseButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final reduced = DaMotion.isReduced(context);
    return Semantics(
      button: true,
      label: '关闭提示',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: AnimatedScale(
            scale: _pressed && !reduced ? 0.94 : 1.0,
            duration: DaMotion.pressOf(context),
            curve: DaMotion.curve,
            child: DaAnimatedSurface(
              duration: DaMotion.overlayOf(context),
              curve: DaMotion.curve,
              decoration: BoxDecoration(
                color: _hovered ? da.well : Colors.transparent,
                shape: BoxShape.circle,
              ),
              padding: const EdgeInsets.all(5),
              child: Icon(
                LucideIcons.x,
                size: 14,
                color: _hovered ? da.ink : da.ink2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Shares Flutter Material primitives with workspace screens and banner helpers.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'da_status.dart';
import 'da_tokens.dart';

/// Compact Native notice banner replacing Material alert wrappers and
/// feature-local alert/error banners.
class DaBanner extends StatelessWidget {
  const DaBanner({
    super.key,
    required this.message,
    this.tone = DaStatusTone.warning,
    this.icon,
    this.trailing,
    this.onDismiss,
    this.margin,
    this.rounded = false,
    this.bordered = false,
    this.borderRadius,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
  });

  final String message;
  final DaStatusTone tone;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onDismiss;
  final EdgeInsetsGeometry? margin;
  final bool rounded;
  final bool bordered;
  final BorderRadiusGeometry? borderRadius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final (Color bg, Color fg, IconData fallbackIcon) = switch (tone) {
      DaStatusTone.danger => (
        da.dangerTint,
        da.danger,
        LucideIcons.circleAlert,
      ),
      DaStatusTone.warning => (
        da.warningTint,
        da.accentFg,
        LucideIcons.triangleAlert,
      ),
      DaStatusTone.success => (
        da.successTint,
        da.success,
        LucideIcons.circleCheck,
      ),
      DaStatusTone.primary => (da.well, da.ink, LucideIcons.sparkles),
      DaStatusTone.neutral => (da.well, da.ink2, LucideIcons.info),
    };

    return Semantics(
      liveRegion: true,
      child: Container(
        width: rounded ? null : double.infinity,
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: rounded ? (borderRadius ?? da.borderRadiusTile) : null,
          border: rounded
              ? (bordered
                    ? Border.all(color: fg.withValues(alpha: 0.22), width: 0.5)
                    : null)
              : Border(bottom: BorderSide(color: da.hairline, width: 0.5)),
        ),
        child: trailing == null
            ? Row(
                children: <Widget>[
                  Icon(icon ?? fallbackIcon, size: 15, color: fg),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      message,
                      style: da.uiTextStyle(
                        fontSize: rounded ? 13 : 13.5,
                        fontWeight: rounded ? FontWeight.w400 : FontWeight.w500,
                        height: rounded ? 1.4 : 1.35,
                        color: fg,
                      ),
                    ),
                  ),
                  if (onDismiss != null)
                    IconButton(
                      onPressed: onDismiss,
                      icon: Icon(LucideIcons.x, size: 14, color: fg),
                      tooltip: '关闭提示',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 26,
                      ),
                      padding: EdgeInsets.zero,
                    ),
                ],
              )
            : LayoutBuilder(
                builder: (context, constraints) {
                  final stackTrailing =
                      constraints.hasBoundedWidth && constraints.maxWidth < 420;
                  final messageRow = Row(
                    crossAxisAlignment: stackTrailing
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    children: <Widget>[
                      Padding(
                        padding: EdgeInsets.only(top: stackTrailing ? 2 : 0),
                        child: Icon(icon ?? fallbackIcon, size: 15, color: fg),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          message,
                          style: da.uiTextStyle(
                            fontSize: rounded ? 13 : 13.5,
                            fontWeight: rounded
                                ? FontWeight.w400
                                : FontWeight.w500,
                            height: rounded ? 1.4 : 1.35,
                            color: fg,
                          ),
                        ),
                      ),
                      if (!stackTrailing) ...<Widget>[
                        const SizedBox(width: 10),
                        trailing!,
                      ],
                      if (onDismiss != null)
                        IconButton(
                          onPressed: onDismiss,
                          icon: Icon(LucideIcons.x, size: 14, color: fg),
                          tooltip: '关闭提示',
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(
                            minWidth: 26,
                            minHeight: 26,
                          ),
                          padding: EdgeInsets.zero,
                        ),
                    ],
                  );
                  if (!stackTrailing) return messageRow;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      messageRow,
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.only(left: 24),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: trailing!,
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

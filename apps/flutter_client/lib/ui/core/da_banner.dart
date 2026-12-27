import 'package:flutter/widgets.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'da_icon_button.dart';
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

  const DaBanner.notice({
    super.key,
    required this.message,
    this.tone = DaStatusTone.danger,
    this.icon,
    this.trailing,
    this.onDismiss,
    this.margin = const EdgeInsets.only(bottom: 14),
  }) : rounded = true,
       bordered = true,
       borderRadius = null,
       padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10);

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
    final (:bg, :fg) = tone.colors(da);
    final fallbackIcon = switch (tone) {
      DaStatusTone.danger => LucideIcons.circleAlert,
      DaStatusTone.warning => LucideIcons.triangleAlert,
      DaStatusTone.success => LucideIcons.circleCheck,
      DaStatusTone.primary => LucideIcons.sparkles,
      DaStatusTone.neutral => LucideIcons.info,
    };

    Widget content({required bool stacked}) {
      final row = Row(
        crossAxisAlignment: stacked
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Padding(
            padding: EdgeInsets.only(top: stacked ? 2 : 0),
            child: Icon(icon ?? fallbackIcon, size: 15, color: fg),
          ),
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
          if (trailing != null && !stacked) ...[
            const SizedBox(width: 10),
            trailing!,
          ],
          if (onDismiss != null)
            DaIconButton(
              icon: LucideIcons.x,
              iconSize: 14,
              size: 26,
              color: fg,
              tooltip: '关闭提示',
              onPressed: onDismiss,
            ),
        ],
      );
      if (!stacked) return row;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          row,
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: Align(alignment: Alignment.centerLeft, child: trailing!),
          ),
        ],
      );
    }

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
        // Material alerts ask for intrinsic width. Only action rows need to
        // switch layout based on the available width.
        child: trailing == null
            ? content(stacked: false)
            : LayoutBuilder(
                builder: (_, constraints) =>
                    content(stacked: constraints.maxWidth < 420),
              ),
      ),
    );
  }
}

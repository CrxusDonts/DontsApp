// Shares Flutter Material Theme/Tooltip semantics with workspace pages.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';

export '../../app/workspace_theme.dart' show ensureDaShadTheme;

/// Formats an ISO-8601 timestamp into a readable local Chinese datetime string
/// (`2026年11月24日 14:30`). Falls back gracefully to the raw string if not
/// parseable as ISO-8601.
String formatChineseDateTime(Object? raw) => daFormatChineseDateTime(raw);

/// Native page section title + muted subtitle header.
class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader({
    super.key,
    required this.title,
    this.description,
    this.trailing,
  });

  final String title;
  final String? description;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: da.uiTextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    letterSpacing: -0.35,
                    color: da.fg,
                  ),
                ),
                if (description != null) ...<Widget>[
                  const SizedBox(height: 5),
                  Text(
                    description!,
                    style: da.uiTextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: da.fgMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 12),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Editorial inline callout banner replacing Material's heavy `MaterialBanner`.
class SettingsNoticeBanner extends StatelessWidget {
  const SettingsNoticeBanner({
    super.key,
    required this.message,
    this.tone = DaStatusTone.danger,
    this.action,
    this.margin = const EdgeInsets.only(bottom: 14),
  });

  final String message;
  final DaStatusTone tone;
  final Widget? action;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final (Color bg, Color fg, Color border, IconData icon) = switch (tone) {
      DaStatusTone.danger => (
        da.dangerTint,
        da.danger,
        da.danger.withValues(alpha: 0.2),
        LucideIcons.circleAlert,
      ),
      DaStatusTone.warning => (
        da.warningTint,
        da.accentFg,
        da.amber.withValues(alpha: 0.25),
        LucideIcons.triangleAlert,
      ),
      DaStatusTone.success => (
        da.successTint,
        da.success,
        da.success.withValues(alpha: 0.2),
        LucideIcons.circleCheck,
      ),
      DaStatusTone.primary => (
        da.accentSoft,
        da.accentFg,
        da.amber.withValues(alpha: 0.25),
        LucideIcons.info,
      ),
      DaStatusTone.neutral => (
        da.well,
        da.fgMuted,
        da.hairline,
        LucideIcons.info,
      ),
    };

    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: da.borderRadiusTile,
        border: Border.all(color: border, width: 0.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: da.uiTextStyle(fontSize: 12.5, height: 1.45, color: fg),
            ),
          ),
          if (action != null) ...<Widget>[const SizedBox(width: 10), action!],
        ],
      ),
    );
  }
}

/// Editorial form field label placed above inputs inside settings/blog forms.
class SettingsFieldLabel extends StatelessWidget {
  const SettingsFieldLabel(this.label, {super.key, this.helper});

  final String label;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: <Widget>[
          Text(
            label,
            style: da.uiTextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: da.fg,
            ),
          ),
          if (helper != null) ...<Widget>[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                helper!,
                style: da.uiTextStyle(fontSize: 11.5, color: da.fgFaint),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

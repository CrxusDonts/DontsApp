import '../../ui/core/ui_core.dart';

export '../../app/workspace_theme.dart' show ensureDaShadTheme;

/// Formats an ISO-8601 timestamp into a readable local Chinese datetime string
/// (`2026年11月24日 14:30`). Falls back gracefully to the raw string if not
/// parseable as ISO-8601.
String formatChineseDateTime(Object? raw) => daFormatChineseDateTime(raw);

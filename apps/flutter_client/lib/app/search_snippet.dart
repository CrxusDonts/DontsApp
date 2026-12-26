import 'package:flutter/widgets.dart';

TextSpan searchSnippetSpan(String text, String query, Color highlight) {
  if (query.isEmpty) return TextSpan(text: text);
  final match = RegExp(
    RegExp.escape(query),
    caseSensitive: false,
    unicode: true,
  ).firstMatch(text);
  if (match == null) return TextSpan(text: text);
  final prefix = text.substring(0, match.start);
  final source =
      RegExp(r'^(追记|摘要|图片说明|标签) · ').firstMatch(prefix)?.group(0) ?? '';
  final context = prefix
      .substring(source.length)
      .characters
      .takeLast(12)
      .toString();
  return TextSpan(
    children: [
      TextSpan(text: prefix == '$source$context' ? prefix : '$source…$context'),
      TextSpan(
        text: match.group(0),
        style: TextStyle(backgroundColor: highlight.withValues(alpha: 0.2)),
      ),
      TextSpan(text: text.substring(match.end)),
    ],
  );
}

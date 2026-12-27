import '../../ui/core/da_formatters.dart';
import 'capture_models.dart';

String captureExportMarkdown(Map<String, dynamic> detail) {
  final snapshot = detail['snapshot'] as Map?;
  final source = daNonEmptyString(detail['sourceUrl']);
  final tags = (detail['tags'] as List? ?? [])
      .whereType<Map>()
      .map((tag) => daNonEmptyString(tag['name']))
      .nonNulls;
  final summary = captureEnrichmentSummary(detail);
  final hasReadable = captureHasReadableSnapshot(detail);
  final bookmark = detail['kind'] == 'link' && !hasReadable;
  final description = bookmark ? captureBookmarkDescription(detail) : null;
  final readable = hasReadable
      ? daNonEmptyString(snapshot?['readableMarkdown'])
      : null;
  final raw = daNonEmptyString(detail['rawText']);
  final entries = (detail['entries'] as List? ?? []).whereType<Map>();
  final sections = [
    '# ${captureDisplayTitle(detail)}',
    if (source != null) '来源: $source',
    if (tags.isNotEmpty) '标签: ${tags.map((tag) => '#$tag').join(' ')}',
    if (summary != null) '## 摘要\n\n$summary',
    if (readable != null)
      '## 正文\n\n$readable'
    else if (raw != null &&
        (!bookmark ||
            source == null ||
            daParseSafeExternalUri(raw) != daParseSafeExternalUri(source)))
      '## 内容\n\n$raw',
    if (description != null) '## 网页简介\n\n$description',
    if (entries.isNotEmpty) ...[
      '## 追记',
      for (final entry in entries) _entryLine(entry),
    ],
  ];
  return sections.join('\n\n');
}

String captureDisplayTitle(Map<String, dynamic> card) {
  final display = daNonEmptyString(card['displayTitle']);
  final displayUri = Uri.tryParse(display ?? '');
  final source = Uri.tryParse(daNonEmptyString(card['sourceUrl']) ?? '');
  final snapshotTitle = daNonEmptyString((card['snapshot'] as Map?)?['title']);
  return daNonEmptyString(card['title']) ??
      (card['kind'] == 'link' ? snapshotTitle : null) ??
      (displayUri?.hasScheme == true ? null : display) ??
      snapshotTitle ??
      daNonEmptyString(card['sourceHostname']) ??
      _host(source) ??
      _host(displayUri) ??
      display ??
      '无标题卡片';
}

/// Only a complete first line can serve as a stand-in for a missing title.
/// A shortened display title must not remove words from the preview.
int? captureAutomaticTitleEnd(Map<String, dynamic> card) {
  if (daNonEmptyString(card['title']) != null) return null;
  final raw = daNonEmptyString(card['rawText']);
  if (raw == null) return null;
  final lineBreak = raw.indexOf(RegExp(r'[\r\n]'));
  final end = lineBreak < 0 ? raw.length : lineBreak;
  return raw.substring(0, end).trim() == captureDisplayTitle(card) ? end : null;
}

String capturePreviewText(Map<String, dynamic> card) {
  final raw = daNonEmptyString(card['rawText']) ?? '';
  final end = captureAutomaticTitleEnd(card);
  return end == null || end == raw.length ? raw : raw.substring(end).trimLeft();
}

/// Old notes do not carry format metadata. Require paired fences or a table
/// header and separator before defaulting to formatted reading.
bool captureHasMarkdownBlocks(String text) {
  String? fence;
  String previous = '';
  final separator = RegExp(r'^\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)+\|?$');
  for (final line in text.split('\n')) {
    final trimmed = line.trim();
    if (fence != null) {
      if (trimmed == fence) return true;
    } else if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
      fence = trimmed.substring(0, 3);
    } else if (previous.contains('|') && separator.hasMatch(trimmed)) {
      return true;
    }
    previous = trimmed;
  }
  return false;
}

String? captureBookmarkDescription(Map<String, dynamic> card) {
  final description = daNonEmptyString(
    (card['snapshot'] as Map?)?['description'],
  );
  return description == captureDisplayTitle(card) ||
          description == daNonEmptyString(card['sourceUrl'])
      ? null
      : description;
}

String? captureEnrichmentSummary(Map<String, dynamic> card) {
  final enrichment = card['enrichment'] as Map?;
  return enrichment?['status'] == 'ready'
      ? daNonEmptyString(enrichment?['summary'])
      : null;
}

String? _host(Uri? uri) => uri == null || uri.host.isEmpty ? null : uri.host;

String _entryLine(Map entry) {
  final time = daNonEmptyString(entry['createdAt']);
  return '- ${time == null ? '' : '($time) '}${entry['body'] ?? ''}';
}

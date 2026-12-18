import 'package:flutter/foundation.dart';

typedef SubscriptionJson = Map<String, dynamic>;

enum SubscriptionView {
  all('全部'),
  unread('未读'),
  starred('星标');

  const SubscriptionView(this.label);
  final String label;
}

typedef SubscriptionScope = ({
  String? groupId,
  String? sourceId,
  bool archived,
});

const allSubscriptionSources = (groupId: null, sourceId: null, archived: false);
const archivedSubscriptionSources = (
  groupId: null,
  sourceId: null,
  archived: true,
);

@immutable
class SubscriptionGroup {
  const SubscriptionGroup(this.id, this.name);

  factory SubscriptionGroup.fromJson(SubscriptionJson json) =>
      SubscriptionGroup(json['id'] as String, json['name'] as String);

  final String id, name;
}

@immutable
class SubscriptionSource {
  SubscriptionSource.fromJson(SubscriptionJson json)
    : id = json['id'] as String,
      title = json['title'] as String,
      feedUrl = json['feedUrl'] as String,
      siteUrl = json['siteUrl'] as String?,
      groupId = json['groupId'] as String?,
      active = json['active'] as bool,
      unreadCount = json['unreadCount'] as int,
      lastSuccessAt = _instant(json['lastSuccessAt']),
      lastError = json['lastError'] as String?,
      refreshing = json['refreshing'] as bool;

  final String id, title, feedUrl;
  final String? siteUrl, groupId, lastError;
  final bool active, refreshing;
  final int unreadCount;
  final DateTime? lastSuccessAt;

  SubscriptionScope get scope =>
      (sourceId: id, groupId: null, archived: !active);
}

@immutable
class SubscriptionOverview {
  const SubscriptionOverview({this.sources = const [], this.groups = const []});

  factory SubscriptionOverview.fromJson(SubscriptionJson json) =>
      SubscriptionOverview(
        groups: (json['groups'] as List)
            .cast<SubscriptionJson>()
            .map(SubscriptionGroup.fromJson)
            .toList(),
        sources: (json['sources'] as List)
            .cast<SubscriptionJson>()
            .map(SubscriptionSource.fromJson)
            .toList(),
      );

  final List<SubscriptionGroup> groups;
  final List<SubscriptionSource> sources;

  SubscriptionSource? source(String? id) =>
      sources.where((source) => source.id == id).firstOrNull;
  SubscriptionGroup? group(String? id) =>
      groups.where((group) => group.id == id).firstOrNull;

  String title(SubscriptionScope scope) =>
      source(scope.sourceId)?.title ??
      group(scope.groupId)?.name ??
      (scope.archived ? '已退订' : '全部来源');

  int unread(SubscriptionScope scope) => sources
      .where(
        (source) =>
            source.active != scope.archived &&
            (scope.sourceId == null || source.id == scope.sourceId) &&
            (scope.groupId == null || source.groupId == scope.groupId),
      )
      .fold(0, (sum, source) => sum + source.unreadCount);
}

@immutable
class SubscriptionCandidate {
  SubscriptionCandidate.fromJson(SubscriptionJson json)
    : title = json['title'] as String,
      feedUrl = json['feedUrl'] as String,
      siteUrl = json['siteUrl'] as String?,
      recentTitles = (json['recentTitles'] as List).cast<String>();

  final String title, feedUrl;
  final String? siteUrl;
  final List<String> recentTitles;
}

@immutable
class SubscriptionEntry {
  SubscriptionEntry.fromJson(SubscriptionJson json)
    : id = json['id'] as String,
      sourceId = json['sourceId'] as String,
      sourceTitle = json['sourceTitle'] as String,
      title = json['title'] as String,
      author = json['author'] as String?,
      url = subscriptionHttpUri(json['url']),
      publishedAt = _instant(json['publishedAt']),
      discoveredAt = DateTime.parse(json['discoveredAt'] as String).toLocal(),
      preview = json['preview'] as String,
      contentKind = _parseContentKind(json['contentKind']),
      read = json['read'] as bool,
      starred = json['starred'] as bool,
      captureId = json['captureId'] as String?,
      captureTrashed = json['captureTrashed'] as bool;

  SubscriptionEntry._saved(
    SubscriptionEntry entry,
    this.captureId,
    this.captureTrashed,
  ) : id = entry.id,
      sourceId = entry.sourceId,
      sourceTitle = entry.sourceTitle,
      title = entry.title,
      author = entry.author,
      url = entry.url,
      publishedAt = entry.publishedAt,
      discoveredAt = entry.discoveredAt,
      preview = entry.preview,
      contentKind = entry.contentKind,
      read = entry.read,
      starred = entry.starred;

  final String id, sourceId, sourceTitle, title, preview;
  final String? author, captureId;
  final SubscriptionContentKind? contentKind;
  final Uri? url;
  final DateTime? publishedAt;
  final DateTime discoveredAt;
  final bool read, starred, captureTrashed;

  SubscriptionEntry saved(SubscriptionSaved saved) =>
      SubscriptionEntry._saved(this, saved.captureId, saved.trashed);
}

typedef SubscriptionPage = ({
  List<SubscriptionEntry> items,
  String? nextCursor,
});

enum SubscriptionContentKind { body, summary, link }

@immutable
class SubscriptionDetail {
  const SubscriptionDetail({
    required this.entry,
    required this.version,
    required this.kind,
    required this.markdown,
    this.extractedMarkdown,
  });

  factory SubscriptionDetail.fromJson(SubscriptionJson json) =>
      SubscriptionDetail(
        entry: SubscriptionEntry.fromJson(json['entry'] as SubscriptionJson),
        version: json['version'] as String,
        kind: SubscriptionContentKind.values.byName(
          json['contentKind'] as String,
        ),
        markdown: json['markdown'] as String,
        extractedMarkdown: json['extractedMarkdown'] as String?,
      );

  final SubscriptionEntry entry;
  final String version, markdown;
  final SubscriptionContentKind kind;
  final String? extractedMarkdown;

  SubscriptionDetail withEntry(SubscriptionEntry next) => SubscriptionDetail(
    entry: next,
    version: version,
    kind: kind,
    markdown: markdown,
    extractedMarkdown: extractedMarkdown,
  );

  bool needsExcerpt(bool extracted) {
    final text = extracted ? extractedMarkdown ?? '' : markdown;
    final isBody = extracted || kind == SubscriptionContentKind.body;
    return entry.url != null && isBody
        ? text.length > 120000
        : text.runes.length > 20000;
  }
}

typedef SubscriptionSaved = ({String captureId, bool trashed});
typedef SubscriptionBatch = ({String id, int count});
typedef SubscriptionOpmlExport = ({String opmlXml, int sourceCount});
typedef SubscriptionOpmlImportFailure = ({
  String title,
  String feedUrl,
  String reason,
});
typedef SubscriptionOpmlImportResult = ({
  int total,
  int added,
  int reactivated,
  int skipped,
  List<SubscriptionOpmlImportFailure> failed,
});

typedef SubscriptionParagraphSlice = ({
  int index,
  int start,
  int end,
  String preview,
});

SubscriptionContentKind? _parseContentKind(Object? raw) {
  if (raw is! String) return null;
  for (final kind in SubscriptionContentKind.values) {
    if (kind.name == raw) return kind;
  }
  return null;
}

DateTime? _instant(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;

Uri? subscriptionHttpUri(Object? raw) {
  final uri = raw is String ? Uri.tryParse(raw.trim()) : null;
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.authority.contains('@') ||
      (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  return uri;
}

Uri? normalizeSubscriptionInputUri(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final hasScheme =
      trimmed.contains('://') ||
      trimmed.startsWith('//') ||
      RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(trimmed);
  return subscriptionHttpUri(hasScheme ? trimmed : 'https://$trimmed');
}

int estimateSubscriptionReadingMinutes(String markdown) {
  final stripped = markdown
      .replaceAll(RegExp(r'```[\s\S]*?```'), ' ')
      .replaceAll(RegExp(r'[#>*_`\[\]()!-]'), ' ');
  final cjk = RegExp(
    r'[\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]',
  ).allMatches(stripped).length;
  final latinWords = stripped
      .replaceAll(RegExp(r'[\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]'), ' ')
      .trim()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .length;
  final minutes = (cjk / 320 + latinWords / 220).round();
  return minutes < 1 ? 1 : minutes;
}

List<SubscriptionParagraphSlice> splitSubscriptionMarkdownParagraphs(
  String markdown,
) {
  final slices = <SubscriptionParagraphSlice>[];
  final separator = RegExp(r'\r?\n\r?\n+');
  var last = 0;
  for (final match in separator.allMatches(markdown)) {
    if (match.start > last) {
      final raw = markdown.substring(last, match.start);
      if (raw.trim().isNotEmpty) {
        slices.add((
          index: slices.length,
          start: last,
          end: match.start,
          preview: raw.replaceAll(RegExp(r'\s+'), ' ').trim(),
        ));
      }
    }
    last = match.end;
  }
  if (last < markdown.length) {
    final raw = markdown.substring(last);
    if (raw.trim().isNotEmpty) {
      slices.add((
        index: slices.length,
        start: last,
        end: markdown.length,
        preview: raw.replaceAll(RegExp(r'\s+'), ' ').trim(),
      ));
    }
  }
  return slices;
}

String leadingSubscriptionExcerpt(String markdown, {int maxRunes = 20000}) {
  final runes = markdown.runes.toList(growable: false);
  if (runes.length <= maxRunes) return markdown;
  final candidate = String.fromCharCodes(runes.take(maxRunes));
  final lastBreak = candidate.lastIndexOf('\n\n');
  if (lastBreak > candidate.length ~/ 2) {
    return candidate.substring(0, lastBreak).trimRight();
  }
  return candidate.trimRight();
}

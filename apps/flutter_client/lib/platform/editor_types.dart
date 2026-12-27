import 'package:dio/dio.dart' show CancelToken;
// Shares Flutter Material primitives with EditorView loading overlay.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/session.dart';
import '../ui/core/ui_core.dart' show DaSkeleton, DaTokensBuildContext;

class EditorAppearance extends InheritedWidget {
  const EditorAppearance({
    super.key,
    required this.serif,
    required this.wide,
    required super.child,
  });

  final bool serif;
  final bool wide;

  static EditorAppearance? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EditorAppearance>();

  @override
  bool updateShouldNotify(EditorAppearance oldWidget) =>
      serif != oldWidget.serif || wide != oldWidget.wide;
}

class EditorSnapshot {
  const EditorSnapshot({required this.content, this.title, this.dirty});

  final Map<String, dynamic> content;
  final String? title;
  final bool? dirty;
}

enum EditorInsertMode { cursor, append, replace }

enum EditorInsertResult {
  inserted,
  staleSelection,
  unavailable,
  invalid,
  unknown,
}

class EditorExcerpt {
  const EditorExcerpt({
    required this.text,
    this.prompt,
    this.autoSend = false,
    this.id,
    this.editorSession,
  });

  final String text;
  final String? prompt;
  final bool autoSend;
  final int? id;
  final String? editorSession;

  String quoteWith(String question) {
    final quote = text
        .replaceAll(RegExp(r'\r\n?'), '\n')
        .split('\n')
        .map((line) => '> $line')
        .join('\n');
    return '$quote\n\n$question';
  }
}

typedef EditorDocumentPreview = ({String title, String excerpt});

typedef EditorDocumentPreviewLoader = Future<EditorDocumentPreview?> Function(
  String documentId,
  CancelToken cancelToken,
);

Map<String, Object?> editorClipboardScope(SessionController? session) {
  final account = session?.account;
  if (session == null || account == null || session.reauthenticationRequired) {
    return {};
  }
  return {'workspaceId': account.id, 'origin': session.api.origin};
}

Future<List<Map<String, String>>> findEditorLinkDocuments(
  ApiClient api,
  String query,
) async {
  final term = query.trim();
  final result = term.isEmpty
      ? await api.get('/api/v1/documents', query: {'limit': 12})
      : await api.get(
          '/api/v1/search',
          query: {'q': term, 'scope': 'documents', 'limit': 12},
        );
  final rows = term.isEmpty
      ? (result is List ? result : const <Object?>[])
      : (result is Map && result['items'] is List
            ? result['items'] as List
            : const <Object?>[]);
  return [
    for (final item in rows.whereType<Map>().take(12))
      if ((term.isEmpty ? item['id'] : item['documentId']) case final String id
          when id.isNotEmpty && (term.isEmpty || item['type'] == 'document'))
        {
          'documentId': id,
          'label':
              item['title'] is String && (item['title'] as String).isNotEmpty
              ? item['title'] as String
              : '无标题',
        },
  ];
}

/// Keep the loading surface opaque while WebKit replaces an article. Its
/// geometry follows the title and reading column in editor-host/editor.css.
class EditorLoadingSkeleton extends StatelessWidget {
  const EditorLoadingSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final wide = EditorAppearance.of(context)?.wide ?? false;
    return Positioned.fill(
      child: ColoredBox(
        color: da.readingSurfaceSolid,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth <= 600;
            return SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                compact ? 20 : 40,
                compact ? 62 : 76,
                compact ? 20 : 40,
                16,
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 900 : 680),
                  child: Semantics(
                    label: '正在打开正文',
                    excludeSemantics: true,
                    child: DaSkeleton(
                      enabled: true,
                      enableSwitchAnimation: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 24,
                            width: 220,
                            decoration: BoxDecoration(
                              color: da.hairline,
                              borderRadius: da.borderRadiusRibbon,
                            ),
                          ),
                          const SizedBox(height: 24),
                          for (final fraction in [1.0, 0.94, 0.56]) ...[
                            FractionallySizedBox(
                              widthFactor: fraction,
                              child: Container(
                                height: 12,
                                decoration: BoxDecoration(
                                  color: da.well,
                                  borderRadius: da.borderRadiusRibbon,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

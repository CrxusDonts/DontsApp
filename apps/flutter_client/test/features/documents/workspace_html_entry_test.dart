import 'package:dio/dio.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/features/documents/documents_screen.dart';
import 'package:dontsapp_client/features/documents/workspace_home.dart';
import 'package:dontsapp_client/ui/core/da_labeled_field.dart';
import 'package:dontsapp_client/ui/core/da_motion.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/device_clock.dart';

class _Api extends ApiClient {
  _Api() : super(origin: Uri.parse('https://example.test'));
  int treeReads = 0;
  Map<String, dynamic>? created;

  @override
  Future<Object?> get(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    if (path == '/api/v1/navigation') return {'recent': []};
    if (path == '/api/v1/workspace/activity') {
      return {
        'from': '2026-11-03',
        'to': '2026-12-02',
        'editedPages': 0,
        'newCaptures': 0,
        'activeDays': 0,
        'activeConversations': 0,
        'modelRequests': 0,
        'knownTokens': 0,
        'unknownRequests': 0,
        'topModel': null,
        'days': [],
      };
    }
    expect(path, '/api/v1/document-tree');
    treeReads++;
    return [
      {'id': 'parent', 'title': '父页面', 'position': 0},
      {'id': 'child', 'title': '子页面', 'parentId': 'parent', 'position': 0},
    ];
  }

  @override
  Future<Object?> post(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    final body = Map<String, dynamic>.from(data as Map);
    if (path == '/api/v1/assets/uploads') {
      return <String, dynamic>{
        'status': 'completed',
        'asset': <String, dynamic>{...body, 'id': 'html-asset'},
      };
    }
    expect(path, '/api/v1/documents');
    created = body;
    return {'id': 'imported'};
  }
}

void main() {
  mockDeviceClock();
  setUp(() => DaMotion.disableContinuousAnimations = true);
  tearDown(() => DaMotion.disableContinuousAnimations = false);
  testWidgets('workspace home exposes the HTML import action', (tester) async {
    var called = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkspaceHome(
            api: _Api(),
            onCreate: () {},
            onImport: () {},
            onOpenDocument: (_) {},
            onImportHtml: () => called = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('导入'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入 HTML'));
    await tester.pumpAndSettle();
    expect(called, isTrue);
  });

  testWidgets('HTML import creates a page at the selected tree destination', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _Api();
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DocumentsScreen(
            api: api,
            authenticatedScope: () => 'account',
            onOpenDocument: opened.add,
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('导入'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入 HTML'));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('html-import-destination')));
    await tester.pumpAndSettle();
    final search = find.widgetWithText(TextField, '搜索页面或路径');
    await tester.enterText(search, '父页面');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.descendant(
        of: find.widgetWithText(DaLabeledField, 'HTML 源码'),
        matching: find.byType(TextField),
      ),
      '<title>导入页面</title><p>正文</p>',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(api.created?['parentId'], 'child');
    final editor = api.created?['content']['editor'] as Map;
    final block = (editor['content'] as List).single as Map;
    expect(block['type'], 'htmlEmbed');
    expect(block['attrs']['assetId'], 'html-asset');
    expect(api.treeReads, 3);
    expect(opened, ['imported']);
  });
}

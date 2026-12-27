import 'dart:async';

import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:dontsapp_client/app/workspace_shad_theme.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/features/blog/blog_shares_pane.dart';
import 'package:dontsapp_client/features/blog/document_share_dialog.dart';

class _FakeShareApi extends ApiClient {
  _FakeShareApi() : super(origin: Uri.parse('https://app.ddonts.com'));

  Map<String, dynamic>? share;
  List<Map<String, dynamic>> items = [];
  Completer<List<Map<String, dynamic>>>? pending;
  int reads = 0;
  int upsertCalls = 0;
  int rotateCalls = 0;
  int deleteCalls = 0;
  Map<String, dynamic>? lastBody;

  @override
  Future<Object?> get(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    if (path == '/api/v1/shares') {
      reads++;
      return pending?.future ?? items;
    }
    if (path.startsWith('/api/v1/shares/documents/')) return share;
    return null;
  }

  @override
  Future<Object?> put(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    upsertCalls++;
    lastBody = Map<String, dynamic>.from(data! as Map);
    final rev = ((share?['revision'] as int?) ?? 0) + 1;
    share = {
      'id': 'share-1',
      'documentId': 'doc-1',
      'token': 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmno_0',
      'url': 'https://app.ddonts.com/s/ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmno_0',
      'enabled': lastBody!['enabled'] as bool,
      'expired': false,
      'expiresAt': lastBody!['expirationPolicy'] == 'until'
          ? lastBody!['expiresAt']
          : null,
      'revision': rev,
      'createdAt': '2026-12-07T08:00:00Z',
      'updatedAt': '2026-12-07T08:00:00Z',
    };
    return share;
  }

  @override
  Future<Object?> post(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    rotateCalls++;
    final rev = ((share?['revision'] as int?) ?? 1) + 1;
    share = {
      ...?share,
      'token': 'ZYXWVUTSRQPONMLKJIHGFEDCBAzyxwvutsrqponml_9',
      'url': 'https://app.ddonts.com/s/ZYXWVUTSRQPONMLKJIHGFEDCBAzyxwvutsrqponml_9',
      'revision': rev,
    };
    return share;
  }

  @override
  Future<Object?> delete(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    deleteCalls++;
    share = null;
    items = [];
    return null;
  }
}

Widget _wrap(Widget child) => MaterialApp(
  home: Builder(
    builder: (context) =>
        ensureDaShadTheme(context, child: Scaffold(body: child)),
  ),
);

Map<String, dynamic> _item(
  String title, {
  bool documentActive = true,
  bool enabled = true,
  bool expired = false,
}) => {
  'id': title,
  'documentId': 'doc-$title',
  'documentTitle': title,
  'documentActive': documentActive,
  'token': 'local-sample-value',
  'url': 'https://example.invalid/s/local-sample-value',
  'enabled': enabled,
  'expired': expired,
  'expiresAt': expired ? '2026-10-03T08:00:00Z' : null,
  'revision': 1,
  'createdAt': '2026-09-07T08:00:00Z',
  'updatedAt': '2026-09-07T08:00:00Z',
};

void main() {
  testWidgets('search, link status and focus survive resizing the workspace', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(1160, 810);
    final api = _FakeShareApi()
      ..items = [
        _item('从河岸走进老城区，周末的四条散步路线与沿途书店的阅读清单（十二月修订版）'),
        _item('关闭的分享', enabled: false),
        _item('阅读计划', expired: true),
        _item('走访笔记', documentActive: false, expired: true),
      ];
    await tester.pumpWidget(_wrap(BlogSharesPane(api: api, active: true)));
    await tester.pumpAndSettle();
    expect(find.text('永久有效'), findsOneWidget);
    expect(find.text('未设置到期时间'), findsOneWidget);
    expect(find.textContaining('已过期'), findsNWidgets(2));
    expect(find.text('恢复原文后可管理分享'), findsOneWidget);
    expect(find.byTooltip('复制分享链接'), findsOneWidget);
    final status = find.byKey(const ValueKey('blog-share-status'));
    final search = find.byKey(const ValueKey('blog-share-search'));
    await tester.tap(status);
    await tester.pumpAndSettle();
    await tester.tap(find.text('原文在回收站').last);
    await tester.pumpAndSettle();
    expect(find.text('走访笔记'), findsOneWidget);
    expect(find.text('关闭的分享'), findsNothing);
    expect(find.text('阅读计划'), findsNothing);
    await tester.enterText(find.byType(EditableText), '阅读');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的分享链接'), findsOneWidget);
    final before = FocusManager.instance.primaryFocus;
    expect(tester.getCenter(search).dx, lessThan(tester.getCenter(status).dx));
    tester.view.physicalSize = const Size(320, 760);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, same(before));
    expect(
      tester.getBottomLeft(search).dy,
      lessThan(tester.getTopLeft(status).dy),
    );
    await tester.tap(find.byTooltip('清空分享搜索'));
    await tester.pumpAndSettle();
    expect(find.text('走访笔记'), findsOneWidget);
    await tester.tap(status);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('走访笔记'), findsOneWidget);
    expect(api.reads, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a narrow enlarged view all link types fit without overflow', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(320, 720);
    final api = _FakeShareApi()
      ..items = [
        _item('从河岸走进老城区，周末的四条散步路线与沿途书店的阅读清单（十二月修订版）'),
        _item('关闭的分享', enabled: false),
        _item('阅读计划', expired: true),
        _item('走访笔记', documentActive: false),
      ];
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.4)),
            child: BlogSharesPane(api: api, active: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('恢复原文后可管理分享'),
      190,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('恢复原文后可管理分享'), findsOneWidget);
  });

  testWidgets(
    'late results never cross an API change or expose the old search',
    (tester) async {
      final old = _FakeShareApi()..items = [_item('旧文章')];
      final next = _FakeShareApi()..items = [_item('另一篇文章')];
      Widget pane(_FakeShareApi api) =>
          _wrap(BlogSharesPane(api: api, active: true));
      await tester.pumpWidget(pane(old));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '旧文');
      await tester.pumpAndSettle();
      final pending = Completer<List<Map<String, dynamic>>>();
      old.pending = pending;
      await tester.tap(find.byTooltip('刷新分享链接'));
      await tester.pump();
      await tester.pumpWidget(pane(old));
      expect(old.reads, 2);
      await tester.pumpWidget(pane(next));
      await tester.pumpAndSettle();
      expect(find.text('另一篇文章'), findsOneWidget);
      expect(find.text('旧文'), findsNothing);
      pending.complete([_item('迟到的旧文章')]);
      await tester.pumpAndSettle();
      expect(find.text('另一篇文章'), findsOneWidget);
      expect(find.text('迟到的旧文章'), findsNothing);
    },
  );

  testWidgets('DocumentShareDialog enables, rotates, and deletes share', (
    tester,
  ) async {
    final api = _FakeShareApi();
    var flushed = false;
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDocumentShareDialog(
              context,
              api: api,
              documentId: 'doc-1',
              documentTitle: '设计文档',
              beforeShare: () async {
                flushed = true;
                return true;
              },
            ),
            child: const Text('打开分享'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开分享'));
    await tester.pumpAndSettle();

    expect(find.text('分享文章'), findsOneWidget);
    expect(find.text('未分享'), findsOneWidget);

    await tester.tap(find.byType(ShadSwitch));
    await tester.pumpAndSettle();

    expect(flushed, isTrue);
    expect(api.upsertCalls, 1);
    expect(find.text('分享中'), findsOneWidget);
    expect(
      find.text(
        'https://app.ddonts.com/s/ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmno_0',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('重置链接'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认重置'));
    await tester.pumpAndSettle();

    expect(api.rotateCalls, 1);
    expect(
      find.text(
        'https://app.ddonts.com/s/ZYXWVUTSRQPONMLKJIHGFEDCBAzyxwvutsrqponml_9',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认删除'));
    await tester.pumpAndSettle();

    expect(api.deleteCalls, 1);
    expect(find.text('未分享'), findsOneWidget);
  });

  testWidgets('BlogSharesPane renders share items and toggles active share', (
    tester,
  ) async {
    final api = _FakeShareApi()
      ..items = [
        {
          'id': 'share-1',
          'documentId': 'doc-1',
          'documentTitle': '周报总结',
          'documentActive': true,
          'token': 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmno_0',
          'url': 'https://app.ddonts.com/s/ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmno_0',
          'enabled': true,
          'expired': false,
          'expiresAt': null,
          'revision': 1,
          'createdAt': '2026-12-07T08:00:00Z',
          'updatedAt': '2026-12-07T08:00:00Z',
        },
      ];

    await tester.pumpWidget(_wrap(BlogSharesPane(api: api, active: true)));
    await tester.pumpAndSettle();

    expect(find.text('周报总结'), findsOneWidget);
    expect(find.text('分享中'), findsOneWidget);

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    expect(api.upsertCalls, 1);
    expect(api.lastBody?['enabled'], isFalse);
    expect(find.text('已关闭'), findsOneWidget);
  });
}

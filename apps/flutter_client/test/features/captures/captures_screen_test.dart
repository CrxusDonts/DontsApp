import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/data/asset_service.dart';
import 'package:dontsapp_client/data/platform_image_decoder.dart';
import 'package:file_selector/file_selector.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:dontsapp_client/app/workspace_shell.dart';
import 'package:dontsapp_client/features/captures/capture_card_tile.dart';
import 'package:dontsapp_client/features/captures/capture_detail_metadata.dart';
import 'package:dontsapp_client/features/captures/capture_quick_bar.dart';
import 'package:dontsapp_client/features/captures/capture_widgets.dart';
import 'package:dontsapp_client/features/captures/captures_screen.dart';
import 'package:dontsapp_client/features/captures/capture_sidebar.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/labeled_field.dart';

const _documentId = 'b0000000-0000-4000-8000-000000000003';
const _captureId = 'a0000000-0000-4000-8000-000000000002';

class FakeApi extends ApiClient {
  FakeApi() : super(origin: Uri.parse('https://example.com'));
  Completer<Object?>? pendingPromotion;
  bool created = false;
  bool hasTag = false;
  bool hasReader = false;
  Map<String, dynamic>? snapshotOverride;
  String? captureKind, source;
  bool hasEnrichment = false;
  bool readerPending = false;
  bool hasImage = false;
  int imageCount = 1;
  bool hasEntry = false;
  bool twoCaptures = false;
  bool trashed = false;
  bool deleted = false;
  bool loseDeleteReply = false;
  bool pinned = false;
  bool? archived;
  int revision = 1;
  int detailReads = 0;
  String? title;
  String rawText = 'hello';
  final assignedTags = <String>[];
  final availableTags = <String>[];
  Completer<Map<String, dynamic>>? pendingDetailRead;
  Map<String, dynamic>? lastQuery;
  final listQueries = <Map<String, dynamic>>[];
  FutureOr<Object?> Function(Map<String, dynamic>)? listResponse;
  int randomReads = 0;
  int statsReads = 0;
  Map<String, int> stats = const {
    'total': 13,
    'pinned': 1,
    'archived': 2,
    'trashed': 0,
  };
  final List<Map<String, dynamic>> createBodies = [];
  bool failCreate = false;
  bool malformedReceipt = false;
  bool failPatch = false;
  final List<Map<String, dynamic>> patches = [];
  final List<String> mutations = [];
  @override
  Future<Object?> get(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    if (path == '/api/v1/captures') {
      lastQuery = query;
      final request = Map<String, dynamic>.of(query ?? {});
      listQueries.add(request);
      if (listResponse case final response?) return response(request);
      if (query?['view'] == 'random') {
        randomReads++;
        return {
          'items': [
            {...card, 'displayTitle': '随机卡片 $randomReads'},
          ],
          'nextCursor': null,
        };
      }
      return {
        'items': created && !deleted && (query?['view'] == 'trashed') == trashed
            ? [
                card,
                if (twoCaptures)
                  {...card, 'id': 'other', 'displayTitle': '另一张'},
              ]
            : [],
        'nextCursor': null,
      };
    }
    if (path.endsWith('/stats')) {
      statsReads++;
      return stats;
    }
    if (path.endsWith('/other')) {
      return {...card, 'id': 'other', 'displayTitle': '另一张', 'snapshot': null};
    }
    if (path == '/api/v1/captures/tags') {
      return {
        'items': [
          for (final name in availableTags) {'name': name, 'count': 1},
        ],
      };
    }
    detailReads++;
    final pending = pendingDetailRead;
    pendingDetailRead = null;
    if (pending != null) return pending.future;
    return card;
  }

  Map<String, dynamic> get card => {
    'id': _captureId,
    'title': title,
    'displayTitle': title ?? 'hello',
    'rawText': rawText,
    'kind': captureKind ?? (hasImage ? 'image' : 'note'),
    'revision': revision,
    'pinned': pinned,
    'archived': archived,
    'trashedAt': trashed ? '2026-01-01' : null,
    'tags': [
      if (hasTag) {'name': '灵感', 'origin': 'user'},
      for (final name in assignedTags) {'name': name, 'origin': 'user'},
    ],
    'entries': hasEntry
        ? [
            {'id': 'entry', 'body': '原追记', 'createdAt': '2026-01-01T09:00:00Z'},
          ]
        : [],
    'assets': hasImage
        ? [
            for (var i = 0; i < imageCount; i++)
              {
                'assetId': i == 0 ? 'private-asset' : 'private-asset-${i + 1}',
                'width': i + 1,
                'height': 1,
              },
          ]
        : [],
    if (hasReader || source != null)
      'sourceUrl': source ?? 'https://example.com',
    'entryCount': hasEntry ? 1 : 0,
    if (hasReader || hasEnrichment)
      'enrichment': {
        'status': readerPending ? 'pending' : 'ready',
        if (!readerPending) 'summary': '一段摘要',
      },
    if (snapshotOverride != null)
      'snapshot': snapshotOverride
    else if (hasReader)
      'snapshot': {
        'status': readerPending ? 'pending' : 'ready',
        'hasReadableContent': !readerPending,
        if (!readerPending) 'readableMarkdown': '# 可读文章\n\n正文段落',
      },
  };
  @override
  Future<Object?> patch(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    patches.add(Map<String, dynamic>.from(data as Map));
    if (failPatch) {
      failPatch = false;
      throw const ApiException(
        message: '版本冲突',
        statusCode: 409,
        code: 'revision_conflict',
      );
    }
    final change = data;
    if (change['pinned'] case final bool value) pinned = value;
    if (change['archived'] case final bool value) archived = value;
    if (change['title'] case final String value) title = value;
    if (change['clearTitle'] == true) title = null;
    revision++;
    return card;
  }

  @override
  Future<Object?> post(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    if (path.endsWith('/promote-document')) {
      mutations.add(path);
      if (pendingPromotion case final pending?) return pending.future;
      return {'documentId': _documentId, 'title': '文章'};
    }
    if (path.endsWith('/tags')) {
      assignedTags.add((data as Map)['name'] as String);
      revision++;
      return card;
    }
    if (path.endsWith('/refresh-snapshot')) {
      mutations.add(path);
      return card;
    }
    if (path.endsWith('/re-enrich')) {
      mutations.add(path);
      hasEnrichment = true;
      readerPending = true;
      return card;
    }
    if (path.endsWith('/entries')) {
      mutations.add(path);
      return card;
    }
    if (path.endsWith('/trash') || path.endsWith('/restore')) {
      mutations.add(path);
      trashed = path.endsWith('/trash');
      return card;
    }
    createBodies.add(Map<String, dynamic>.from(data as Map));
    if (failCreate) {
      failCreate = false;
      throw Exception('unknown');
    }
    created = true;
    if (malformedReceipt) return {};
    return {'id': _captureId, 'revision': revision, 'capture': card};
  }

  @override
  Future<Object?> delete(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    mutations.add('DELETE $path');
    if (path.contains('/tags/')) {
      hasTag = false;
      revision++;
      return card;
    }
    if (deleted) throw const ApiException(message: '未找到', statusCode: 404);
    expect(trashed, isTrue);
    deleted = true;
    if (loseDeleteReply) throw const ApiException(message: '连接断开');
    return null;
  }
}

class FakeAssets extends AssetService {
  FakeAssets(super.api, {this.onRead});
  final Future<Uint8List> Function(String id)? onRead;
  Uint8List? imageBytes;
  final List<String?> operations = [];
  final List<String> reads = [];
  @override
  Future<Uint8List> read(String id) async {
    reads.add(id);
    if (onRead != null) return onRead!(id);
    return imageBytes ?? Uint8List.fromList([1]);
  }

  @override
  Future<Map<String, dynamic>> upload({
    required String filename,
    required String mimeType,
    required Uint8List bytes,
    required String kind,
    String? operationId,
  }) async {
    operations.add(operationId);
    return {'id': 'asset-id'};
  }
}

class CaptureLayoutPreferences extends Fake implements SharedPreferencesAsync {
  final values = <String, bool>{};

  @override
  Future<bool?> getBool(String key) async => values[key];

  @override
  Future<void> setBool(String key, bool value) async {
    values[key] = value;
  }
}

void main() {
  Finder detailScroll() => find
      .descendant(
        of: find.byKey(const ValueKey('capture-detail-scroll-$_captureId')),
        matching: find.byType(Scrollable),
      )
      .first;

  Future<void> mount(
    WidgetTester tester,
    FakeApi api, {
    AssetService? assets,
    SharedPreferencesAsync? layoutPreferences,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            assetService: assets,
            layoutPreferences: layoutPreferences,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('quick capture uses one keyboard stop per action and editor', (
    tester,
  ) async {
    await mount(tester, FakeApi());
    Future<void> tab() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }

    final quick = find.byType(CaptureQuickBar);
    final fields = find.descendant(
      of: quick,
      matching: find.byType(EditableText),
    );
    final body = tester.widget<EditableText>(fields.first);
    final tags = tester.widget<EditableText>(fields.last);
    body.focusNode.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tab();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    final primary = FocusManager.instance.primaryFocus?.context;
    expect(
      find.ancestor(
        of: find.text('收集'),
        matching: find.byElementPredicate((element) => element == primary),
      ),
      findsOneWidget,
    );
    await tab();
    expect(body.focusNode.hasPrimaryFocus, isTrue);
    await tab();
    expect(tags.focusNode.hasPrimaryFocus, isTrue);
    await tab();
    expect(tags.focusNode.hasFocus, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('capture types share one row or two balanced rows', (
    tester,
  ) async {
    for (final (width, scale, columns) in [
      (248.0, 1.0, 4),
      (200.0, 1.0, 2),
      (248.0, 1.4, 2),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: SizedBox(
                  width: width,
                  child: CaptureSidebar(
                    view: 'all',
                    kind: '',
                    tag: '',
                    counts: const {},
                    tags: const [],
                    onView: (_) {},
                    onKind: (_) {},
                    onTag: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final positions = [
        for (final label in ['想法', '链接', '摘录', '图片'])
          tester.getCenter(find.text(label)),
      ];
      expect(positions[0].dy, positions[1].dy);
      expect(positions[2].dy, positions[3].dy);
      expect(
        positions[2].dy,
        columns == 4 ? equals(positions[0].dy) : greaterThan(positions[0].dy),
      );
      if (columns == 2) expect(positions[2].dx, closeTo(positions[0].dx, 1));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('inbox layout adapts and restores the saved time flow', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(940, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = FakeApi()
      ..created = true
      ..twoCaptures = true;
    final preferences = CaptureLayoutPreferences();
    await mount(tester, api, layoutPreferences: preferences);
    expect(find.text('瀑布流'), findsOneWidget);
    expect(find.text('更早'), findsNothing);
    final first = find.byKey(
      const ValueKey('capture-card-actions-$_captureId'),
    );
    final second = find.byKey(const ValueKey('capture-card-actions-other'));
    expect(
      tester.getCenter(second).dx,
      greaterThan(tester.getCenter(first).dx),
    );

    await tester.binding.setSurfaceSize(const Size(480, 760));
    await tester.pumpAndSettle();
    expect(tester.getCenter(second).dx, tester.getCenter(first).dx);
    expect(
      tester.getCenter(second).dy,
      greaterThan(tester.getCenter(first).dy),
    );
    await tester.binding.setSurfaceSize(const Size(940, 760));
    await tester.pumpAndSettle();
    await tester.tap(find.text('时间流'));
    await tester.pumpAndSettle();
    expect(find.text('更早'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await mount(tester, api, layoutPreferences: preferences);
    expect(find.text('更早'), findsOneWidget);
  });

  testWidgets('empty inbox explains the selected view', (tester) async {
    final api = FakeApi()
      ..listResponse = (_) => {'items': [], 'nextCursor': null};
    await mount(tester, api);
    expect(find.text('收集箱还是空的'), findsOneWidget);
    final quick = find.widgetWithText(TextField, '粘贴链接、留下摘录，或写下一个念头…');
    await tester.enterText(quick, '整理周末路线');
    for (final (label, title) in [
      ('归档', '归档列表是空的'),
      ('回收站', '收集回收站是空的'),
      ('置顶', '还没有星标置顶'),
      ('随便看看', '暂无可供回顾的收集'),
    ]) {
      await tester.tap(find.byKey(const ValueKey('capture-view-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      if (label == '回收站') {
        expect(quick, findsNothing);
        expect(find.text('收集'), findsNothing);
      } else {
        expect(tester.widget<TextField>(quick).controller?.text, '整理周末路线');
      }
    }
  });

  testWidgets('random inbox fetches a fresh batch with the same filters', (
    tester,
  ) async {
    final api = FakeApi()..created = true;
    await mount(tester, api);
    await tester.enterText(
      find.widgetWithText(TextField, '搜索标题、正文或标签…'),
      '关键字',
    );
    await tester.tap(find.byKey(const ValueKey('capture-view-select')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('随便看看').last);
    await tester.pumpAndSettle();
    expect(find.text('随机卡片 1'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
    expect(api.lastQuery, {'view': 'random', 'limit': 24, 'q': '关键字'});
    await tester.tap(find.text('换一批'));
    await tester.pumpAndSettle();
    expect(find.text('随机卡片 1'), findsNothing);
    expect(find.text('随机卡片 2'), findsOneWidget);
    expect(api.lastQuery, {'view': 'random', 'limit': 24, 'q': '关键字'});
  });

  testWidgets('external save reloads the sidebar with the cards', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 940));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = FakeApi();
    final key = GlobalKey<CapturesScreenState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            key: key,
            api: api,
            sidebarHeader: const Text('工作区'),
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(api.statsReads, 1);
    api.stats = {...api.stats, 'total': 14};
    api.availableTags.add('散步');
    api.created = true;
    await key.currentState!.load();
    await tester.pumpAndSettle();
    expect(api.statsReads, 2);
    final all = find.byKey(const ValueKey('capture-filter-view-all'));
    expect(find.descendant(of: all, matching: find.text('14')), findsOneWidget);
    expect(find.byKey(const ValueKey('capture-filter-tag-散步')), findsOneWidget);
    await key.currentState!.load(more: true);
    await tester.pumpAndSettle();
    expect(api.statsReads, 2);
  });

  testWidgets(
    'sidebar loads counts and filters by view, type and account tag',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 940));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = FakeApi()
        ..created = true
        ..availableTags.add('侧栏标签');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CapturesScreen(
              api: api,
              sidebarHeader: const Text('测试导航'),
              onOpenDocument: (_) {},
              onOpenAgent: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final allView = find.byKey(const ValueKey('capture-filter-view-all'));
      expect(
        find.descendant(of: allView, matching: find.text('13')),
        findsOneWidget,
      );
      final tag = find.byKey(const ValueKey('capture-filter-tag-侧栏标签'));
      expect(
        find.descendant(of: tag, matching: find.text('1')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('capture-filter-kind-note')));
      await tester.pumpAndSettle();
      await tester.tap(tag);
      await tester.pumpAndSettle();
      expect(api.lastQuery, {
        'view': 'all',
        'kind': 'note',
        'tag': '侧栏标签',
        'limit': 24,
      });
      await tester.enterText(
        find.widgetWithText(TextField, '搜索标题、正文或标签…'),
        '当前关键词',
      );
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('capture-filter-view-random')),
      );
      await tester.pumpAndSettle();
      expect(api.lastQuery, {'view': 'random', 'limit': 24, 'q': '当前关键词'});
      expect(api.statsReads, 1);
      await tester.tap(tag);
      await tester.pumpAndSettle();
      expect(api.lastQuery, containsPair('tag', '侧栏标签'));
      await tester.tap(find.byTooltip('清除标签筛选'));
      await tester.pumpAndSettle();
      expect(api.lastQuery!.containsKey('tag'), isFalse);
      await tester.tap(allView);
      await tester.pumpAndSettle();
      api.stats = const {'total': 13, 'pinned': 2, 'archived': 2, 'trashed': 0};
      await tester.tap(find.byTooltip('卡片操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('置顶'));
      await tester.pumpAndSettle();
      final pinned = find.byKey(const ValueKey('capture-filter-view-pinned'));
      expect(
        find.descendant(of: pinned, matching: find.text('2')),
        findsOneWidget,
      );
      expect(api.statsReads, 2);
    },
  );

  testWidgets(
    'sidebar filter confirms before leaving an unsent capture entry',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 940));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = FakeApi()..created = true;
      var closedAgent = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CapturesScreen(
              api: api,
              sidebarHeader: const Text('测试导航'),
              onOpenDocument: (_) {},
              onOpenAgent: (_) {},
              onCloseAgent: () => closedAgent++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('hello'));
      await tester.pumpAndSettle();
      final entry = find.widgetWithText(TextField, '添加追记');
      await tester.ensureVisible(entry);
      await tester.enterText(entry, '还在编辑的内容');
      final archived = find.byKey(
        const ValueKey('capture-filter-view-archived'),
      );
      await tester.tap(archived);
      await tester.pumpAndSettle();
      await tester.tap(find.text('继续编辑'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(entry).controller!.text, '还在编辑的内容');
      expect(api.lastQuery, containsPair('view', 'all'));
      expect(closedAgent, 0);

      await tester.tap(archived);
      await tester.pumpAndSettle();
      await tester.tap(find.text('放弃并离开'));
      await tester.pumpAndSettle();
      expect(api.lastQuery, containsPair('view', 'archived'));
      expect(entry, findsNothing);
      expect(closedAgent, 1);
    },
  );

  testWidgets(
    'debounces inbox search until composition finishes and clears it',
    (tester) async {
      final api = FakeApi();
      await mount(tester, api);
      final search = find.widgetWithText(TextField, '搜索标题、正文或标签…');
      final initial = tester.getRect(search);
      await tester.showKeyboard(search);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'sou',
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange(start: 0, end: 3),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(api.listQueries, hasLength(1));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(tester.widget<TextField>(search).controller!.text, 'sou');

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '收集',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
      await tester.pump(const Duration(milliseconds: 219));
      expect(api.listQueries, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();
      expect(api.lastQuery, containsPair('q', '收集'));
      expect(tester.getRect(search), initial, reason: '清空按钮不能推移搜索框和收集列表');
      final input = find.descendant(
        of: search,
        matching: find.byType(EditableText),
      );
      expect(
        tester.getCenter(input).dy,
        closeTo(tester.getCenter(find.byTooltip('清空搜索')).dy, 1),
      );
      expect(api.listQueries, hasLength(2));
      expect(find.text('没有匹配的收集'), findsOneWidget);

      await tester.tap(find.byTooltip('清空搜索'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(api.lastQuery!.containsKey('q'), isFalse);
      expect(api.listQueries, hasLength(3));

      await tester.enterText(search, '稍后搜索');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(api.listQueries, hasLength(3));

      await tester.enterText(search, List.filled(201, '🗂').join());
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('搜索最多 200 字。'), findsOneWidget);
      expect(api.listQueries, hasLength(3));
    },
  );

  testWidgets(
    'a stale inbox search cannot replace newer results or its cursor',
    (tester) async {
      final old = Completer<Object?>();
      final api = FakeApi();
      api.listResponse = (query) {
        if (query['q'] == '过时') return old.future;
        if (query['q'] == '当前') {
          return {
            'items': [
              {
                ...api.card,
                'id': query['cursor'] == null ? 'current' : 'page-two',
                'displayTitle': query['cursor'] == null ? '当前搜索结果' : '下一页结果',
              },
            ],
            'nextCursor': query['cursor'] == null ? 'current-page' : null,
          };
        }
        return {'items': [], 'nextCursor': null};
      };
      await mount(tester, api);
      final search = find.widgetWithText(TextField, '搜索标题、正文或标签…');
      await tester.enterText(search, '过时');
      await tester.pump(const Duration(milliseconds: 220));
      expect(api.lastQuery, containsPair('q', '过时'));
      await tester.enterText(search, '当前');
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      expect(find.text('当前搜索结果'), findsOneWidget);

      old.complete({
        'items': [
          {...api.card, 'displayTitle': '不应显示的旧结果'},
        ],
        'nextCursor': 'obsolete-page',
      });
      await tester.pumpAndSettle();
      expect(find.text('不应显示的旧结果'), findsNothing);
      await tester.enterText(find.widgetWithText(TextField, '标签'), '尚未应用的标签');
      await tester.ensureVisible(find.text('加载更多'));
      await tester.tap(find.text('加载更多'));
      await tester.pumpAndSettle();
      expect(api.lastQuery, {
        'view': 'all',
        'limit': 24,
        'q': '当前',
        'cursor': 'current-page',
      });
      expect(find.text('下一页结果'), findsOneWidget);
    },
  );

  testWidgets('refreshes a pending list card without opening its detail', (
    tester,
  ) async {
    final api = FakeApi()
      ..created = true
      ..captureKind = 'link'
      ..hasReader = true
      ..readerPending = true
      ..revision = 3;
    await mount(tester, api);
    expect(find.text('正在生成快照'), findsOneWidget);
    expect(find.text('正在生成摘要'), findsOneWidget);

    api
      ..readerPending = false
      ..hasEntry = true
      ..revision = 2;
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pumpAndSettle();
    expect(find.text('正在生成快照'), findsOneWidget);
    expect(find.text('一段摘要'), findsNothing);

    api.revision = 3;
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pumpAndSettle();
    expect(find.text('正在生成快照'), findsNothing);
    expect(find.text('正在生成摘要'), findsNothing);
    expect(find.text('站内可读'), findsOneWidget);
    expect(find.text('一段摘要'), findsOneWidget);
    expect(find.text('原追记'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('capture-detail-$_captureId')),
      findsNothing,
    );
    expect(api.detailReads, 2);
    await tester.pump(const Duration(seconds: 5));
    expect(api.detailReads, 2);
  });

  testWidgets('opens a safe source from the card independently of its detail', (
    tester,
  ) async {
    final api = FakeApi()
      ..created = true
      ..captureKind = 'link'
      ..source = 'https://example.com/reference';
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    String? opened;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (
      call,
    ) async {
      if (call.method == 'launch') opened = call.arguments['url'] as String;
      return true;
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        launcher,
        null,
      );
    });
    await mount(tester, api);
    await tester.tap(find.byTooltip('打开原始链接'));
    await tester.pumpAndSettle();
    expect(opened, api.source);
    expect(api.detailReads, 0);
    api.source = 'https://user:password@example.com/reference';
    await tester.tap(find.byTooltip('刷新'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('打开原始链接'), findsNothing);
  });

  testWidgets('drops a delayed card poll after refreshing its list', (
    tester,
  ) async {
    final api = FakeApi()
      ..created = true
      ..captureKind = 'link'
      ..hasReader = true
      ..readerPending = true;
    await mount(tester, api);
    final delayed = api.pendingDetailRead = Completer<Map<String, dynamic>>();
    await tester.pump(const Duration(milliseconds: 2500));
    expect(api.detailReads, 1);
    await tester.tap(find.byTooltip('刷新'));
    await tester.pumpAndSettle();
    delayed.complete({...api.card, 'revision': 9, 'displayTitle': '过期轮询响应'});
    await tester.pumpAndSettle();
    expect(find.text('过期轮询响应'), findsNothing);
    expect(find.text('正在生成快照'), findsOneWidget);
  });

  testWidgets('operates on list cards without opening the detail', (
    tester,
  ) async {
    final api = FakeApi()
      ..created = true
      ..hasTag = true;
    await mount(tester, api);
    Future<void> cardAction(String label) async {
      await tester.tap(find.byTooltip('卡片操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    Future<void> showView(String label) async {
      await tester.tap(find.byKey(const ValueKey('capture-view-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await cardAction('置顶');
    expect(api.patches.last, {'pinned': true, 'baseRevision': 1});
    await cardAction('归档');
    expect(api.patches.last, {'archived': true, 'baseRevision': 2});
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(api.patches.last, {'archived': false, 'baseRevision': 3});
    await tester.tap(find.byTooltip('移除标签 灵感'));
    await tester.pumpAndSettle();
    expect(api.hasTag, isFalse);
    await cardAction('移入回收站');
    expect(find.text('hello'), findsNothing);
    await showView('回收站');
    await cardAction('恢复');
    expect(api.trashed, isFalse);
    await showView('全部');
    await cardAction('移入回收站');
    await showView('回收站');
    await cardAction('永久删除');
    await tester.tap(find.text('确认永久删除'));
    await tester.pumpAndSettle();
    expect(api.deleted, isTrue);
    expect(api.detailReads, 0);
  });

  testWidgets(
    'updates pending snapshot and comprehension and preserves input',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1100, 1000);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final api = FakeApi()
        ..created = true
        ..hasReader = true
        ..readerPending = true
        ..revision = 4;
      await mount(tester, api);
      await tester.tap(find.text('hello').first);
      await tester.pumpAndSettle();
      expect(find.text('网页快照：处理中'), findsOneWidget);
      final entry = find.widgetWithText(TextField, '添加追记');
      await tester.ensureVisible(entry);
      await tester.enterText(entry, '正在写的追记');
      api
        ..readerPending = false
        ..revision = 3;
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pumpAndSettle();
      expect(find.text('AI 摘要：处理中'), findsOneWidget);
      api.revision = 5;
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pumpAndSettle();
      expect(find.text('AI 摘要'), findsOneWidget);
      expect(find.text('一段摘要'), findsAtLeastNWidgets(1));
      await tester.scrollUntilVisible(entry, 140, scrollable: detailScroll());
      expect(tester.widget<TextField>(entry).controller!.text, '正在写的追记');
      expect(api.detailReads, 3);
      await tester.pump(const Duration(seconds: 10));
      expect(api.detailReads, 3);
    },
  );

  testWidgets('ignores a pending detail reply after selecting another card', (
    tester,
  ) async {
    final api = FakeApi()
      ..created = true
      ..hasReader = true
      ..readerPending = true
      ..twoCaptures = true;
    await mount(tester, api);
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    final delayed = api.pendingDetailRead = Completer<Map<String, dynamic>>();
    await tester.pump(const Duration(milliseconds: 2500));
    expect(api.detailReads, 2);
    await tester.tap(find.byTooltip('下一张卡片 (J)'));
    await tester.pumpAndSettle();
    api.readerPending = false;
    delayed.complete(api.card);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('capture-detail-other')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('capture-detail-$_captureId')),
      findsNothing,
    );
  });

  testWidgets('copies the same complete Markdown as Web from the detail', (
    tester,
  ) async {
    final api = FakeApi()
      ..created = true
      ..hasTag = true
      ..hasEntry = true
      ..hasReader = true;
    await mount(tester, api);
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.tap(find.byTooltip('复制 Markdown'));
    await tester.pumpAndSettle();
    expect(
      copied,
      '# hello\n\n来源: https://example.com\n\n标签: #灵感\n\n## 摘要\n\n一段摘要\n\n## 正文\n\n# 可读文章\n\n正文段落\n\n## 追记\n\n- (2026-01-01T09:00:00Z) 原追记',
    );
  });

  testWidgets('browses neighbouring captures from buttons and keyboard', (
    tester,
  ) async {
    await mount(
      tester,
      FakeApi()
        ..created = true
        ..twoCaptures = true,
    );
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    IconButton navigationButton(String tooltip) => tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == tooltip,
      ),
    );
    expect(navigationButton('上一张卡片 (K)').onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.pumpAndSettle();
    expect(navigationButton('下一张卡片 (J)').onPressed, isNull);
    await tester.tap(find.byTooltip('上一张卡片 (K)'));
    await tester.pumpAndSettle();
    expect(navigationButton('上一张卡片 (K)').onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭详情'), findsNothing);
  });

  testWidgets(
    'permanent delete needs confirmation and reconciles a lost reply',
    (tester) async {
      final api = FakeApi()
        ..created = true
        ..trashed = true
        ..loseDeleteReply = true;
      await mount(tester, api);
      await tester.tap(find.byKey(const ValueKey('capture-view-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('回收站').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('hello').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('永久删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(api.mutations, isEmpty);
      await tester.tap(find.text('永久删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认永久删除'));
      await tester.pumpAndSettle();
      expect(find.textContaining('结果未确认'), findsOneWidget);
      await tester.tap(find.text('确认永久删除'));
      await tester.pumpAndSettle();
      expect(
        api.mutations,
        List.filled(2, 'DELETE /api/v1/captures/$_captureId'),
      );
      expect(find.text('hello'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    },
  );

  testWidgets('creates a capture, opens detail and promotes it', (
    tester,
  ) async {
    final api = FakeApi();
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (id) => opened = id,
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('收集'));
    await tester.pumpAndSettle();
    await tester.enterText(labeledTextField('文字'), 'hello');
    await tester.pump();
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('保存')),
    );
    await tester.pumpAndSettle();
    expect(find.text('hello'), findsWidgets);
    await tester.tap(find.text('转为文章'));
    await tester.pumpAndSettle();
    expect(opened, _documentId);
  });
  testWidgets('promotion keeps unsent annotations in the selected card', (
    tester,
  ) async {
    final api = FakeApi()..created = true;
    await mount(tester, api);
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    for (final (label, hint) in [
      ('添加追记', '请先提交或清空追记，再转为文章。'),
      ('添加标签', '请先添加或清空标签，再转为文章。'),
    ]) {
      final field = find.widgetWithText(TextField, label);
      await tester.enterText(field, '未提交内容');
      await tester.tap(find.text('转为文章'));
      await tester.pumpAndSettle();
      expect(find.text(hint), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, '未提交内容');
      expect(api.mutations, isEmpty);
      await tester.enterText(field, '');
    }
    await tester.tap(find.text('转为文章'));
    await tester.pumpAndSettle();
    expect(api.mutations.single, endsWith('/promote-document'));
  });

  testWidgets('a promotion cannot navigate after the account changes', (
    tester,
  ) async {
    final pending = Completer<Object?>();
    final api = FakeApi()
      ..created = true
      ..pendingPromotion = pending;
    var scope = 'first';
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            initialCaptureId: _captureId,
            authenticatedScope: () => scope,
            onOpenDocument: (id) => opened = id,
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('转为文章'));
    await tester.pump();
    expect(find.bySemanticsLabel('正在转为文章'), findsOneWidget);
    final entry = find.widgetWithText(TextField, '添加追记');
    expect(tester.widget<TextField>(entry).readOnly, isTrue);
    scope = 'second';
    pending.complete({'documentId': _documentId, 'title': '文章'});
    await tester.pumpAndSettle();
    expect(opened, isNull);
  });

  testWidgets('narrow window returns from detail to the list', (tester) async {
    tester.view.physicalSize = const Size(600, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = FakeApi()..created = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    expect(find.text('返回收集箱'), findsOneWidget);
    await tester.tap(find.text('返回收集箱'));
    await tester.pumpAndSettle();
    expect(find.text('hello'), findsOneWidget);
  });
  testWidgets(
    'quick capture submits on Enter and keeps Shift Enter for newline',
    (tester) async {
      final api = FakeApi();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CapturesScreen(
              api: api,
              onOpenDocument: (_) {},
              onOpenAgent: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final input = find.widgetWithText(TextField, '粘贴链接、留下摘录，或写下一个念头…');
      await tester.enterText(input, '快速记录');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(api.created, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(api.created, isTrue);
    },
  );
  testWidgets('card tag filters the list without opening detail', (
    tester,
  ) async {
    final api = FakeApi()
      ..created = true
      ..hasTag = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('#灵感'));
    await tester.pumpAndSettle();
    expect(api.lastQuery?['tag'], '灵感');
    expect(
      find.byKey(const ValueKey('capture-detail-$_captureId')),
      findsNothing,
    );
  });
  testWidgets('quick attachment retry retains draft and operation', (
    tester,
  ) async {
    final api = FakeApi()..failCreate = true;
    final assets = FakeAssets(api);
    final key = GlobalKey<CapturesScreenState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            key: key,
            api: api,
            assetService: assets,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => key.currentState!.addQuickFiles([
        XFile.fromData(
          Uint8List.fromList([1, 2, 3]),
          name: 'picture.png',
          path: 'picture.png',
          mimeType: 'image/png',
        ),
        XFile.fromData(Uint8List(0), name: 'empty.png', path: 'empty.png'),
      ]),
    );
    await tester.pumpAndSettle();
    expect(key.currentState!.quickError, contains('empty.png'));
    expect(
      find.byTooltip('picture.png'),
      findsOneWidget,
      reason:
          '${key.currentState!.quickError} files=${key.currentState!.quickFiles.map((f) => f.file.name).toList()} busy=${key.currentState!.quickSaving} state=${identityHashCode(key.currentState)}',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('picture.png'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(assets.operations.length, 1);
    expect(api.createBodies.length, 2);
    expect(api.createBodies[0], api.createBodies[1]);
    expect(find.byTooltip('picture.png'), findsNothing);
  });
  testWidgets('N focuses quick capture without stealing keys from search', (
    tester,
  ) async {
    final api = FakeApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.pump();
    final quick = tester.widget<TextField>(
      find.widgetWithText(TextField, '粘贴链接、留下摘录，或写下一个念头…'),
    );
    expect(quick.focusNode!.hasFocus, isTrue);
    final search = find.widgetWithText(TextField, '搜索标题、正文或标签…');
    await tester.tap(search);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.pump();
    expect(quick.focusNode!.hasFocus, isFalse);
  });
  testWidgets('clipboard image is staged without overwriting text', (
    tester,
  ) async {
    final api = FakeApi();
    final key = GlobalKey<CapturesScreenState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            key: key,
            api: api,
            clipboardImage: () async => Uint8List.fromList([1, 2]),
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, '粘贴链接、留下摘录，或写下一个念头…'),
      '保留文字',
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(find.text('截图.png'), findsOneWidget);
    expect(key.currentState!.quickText.text, '保留文字');
  });
  testWidgets('archive undo uses confirmed revision', (tester) async {
    final api = FakeApi()..created = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('归档'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(api.patches, [
      {'archived': true, 'baseRevision': 1},
      {'archived': false, 'baseRevision': 2},
    ]);
  });
  testWidgets('trash undo restores the same capture', (tester) async {
    final api = FakeApi()..created = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('capture-detail-more-actions')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移入回收站'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(api.mutations, [
      '/api/v1/captures/$_captureId/trash',
      '/api/v1/captures/$_captureId/restore',
    ]);
  });
  testWidgets('dropped file is read and staged in quick capture', (
    tester,
  ) async {
    final api = FakeApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final target = tester.widget<DropTarget>(find.byType(DropTarget));
    target.onDragDone!(
      DropDoneDetails(
        files: [
          DropItemFile.fromData(
            Uint8List.fromList([1, 2]),
            path: 'note.txt',
            name: 'note.txt',
            mimeType: 'text/plain',
          ),
        ],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('note.txt'), findsOneWidget);
  });
  testWidgets('link detail switches between reader and original input', (
    tester,
  ) async {
    final api = FakeApi()
      ..created = true
      ..hasReader = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    expect(find.text('站内阅读'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byType(GptMarkdown),
      100,
      scrollable: detailScroll(),
    );
    expect(
      tester.widget<GptMarkdown>(find.byType(GptMarkdown)).data,
      contains('可读文章'),
    );
    await tester.scrollUntilVisible(
      find.text('原始输入 / 快照'),
      -100,
      scrollable: detailScroll(),
    );
    await tester.tap(find.text('原始输入 / 快照'));
    await tester.pumpAndSettle();
    expect(find.byType(GptMarkdown), findsNothing);
  });
  testWidgets('shows snapshot title and description in raw view', (
    tester,
  ) async {
    final api = FakeApi()
      ..created = true
      ..captureKind = 'link'
      ..title = '我的文章'
      ..source = 'https://example.com/article'
      ..snapshotOverride = {
        'status': 'ready',
        'hasReadableContent': true,
        'readableMarkdown': '# 提取的正文',
        'title': '抓取的网页标题',
        'description': '抓取的网页描述',
      };
    await mount(tester, api);
    await tester.tap(find.text('我的文章').first);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SelectableText, '抓取的网页描述'), findsNothing);
    await tester.tap(find.text('原始输入 / 快照'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.widgetWithText(SelectableText, '抓取的网页标题'),
      100,
      scrollable: detailScroll(),
    );
    expect(find.widgetWithText(SelectableText, '抓取的网页标题'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.widgetWithText(SelectableText, '抓取的网页描述'),
      100,
      scrollable: detailScroll(),
    );
    expect(find.widgetWithText(SelectableText, '抓取的网页描述'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('站内阅读'),
      -100,
      scrollable: detailScroll(),
    );
    await tester.tap(find.text('站内阅读'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SelectableText, '抓取的网页描述'), findsNothing);
  });

  testWidgets('directory defaults to a bookmark and preserves raw snapshot', (
    tester,
  ) async {
    final api = FakeApi()
      ..created = true
      ..captureKind = 'link'
      ..source = 'https://example.com/directory'
      ..snapshotOverride = {
        'status': 'ready',
        'hasReadableContent': false,
        'readableMarkdown': 'Shots / Apps / Motion',
        'title': '动效目录',
        'description': '站点简介',
      };
    await mount(tester, api);
    await tester.tap(find.text('动效目录').first);
    await tester.pumpAndSettle();
    expect(find.text('书签'), findsOneWidget);
    expect(find.text('站内阅读'), findsNothing);
    expect(find.byType(GptMarkdown), findsNothing);
    expect(find.widgetWithText(SelectableText, '站点简介'), findsOneWidget);
    expect(find.text('打开原链接'), findsOneWidget);
    await tester.tap(find.text('原始输入 / 快照'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<GptMarkdown>(find.byType(GptMarkdown)).data,
      'Shots / Apps / Motion',
    );
    await tester.tap(find.byTooltip('关闭详情'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('动效目录').first);
    await tester.pumpAndSettle();
    expect(find.byType(GptMarkdown), findsNothing);
  });

  testWidgets('failed snapshot leaves an actionable bookmark', (tester) async {
    final api = FakeApi()
      ..created = true
      ..captureKind = 'link'
      ..source = 'https://example.com/article'
      ..snapshotOverride = {'status': 'failed', 'hasReadableContent': false};
    await mount(tester, api);
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    expect(find.text('书签'), findsOneWidget);
    expect(find.text('打开原链接'), findsOneWidget);
    expect(find.byType(GptMarkdown), findsNothing);
  });

  testWidgets('image card requests the authenticated asset service', (
    tester,
  ) async {
    final api = FakeApi()
      ..created = true
      ..hasImage = true;
    final assets = FakeAssets(api);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            assetService: assets,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(assets.reads, ['private-asset']);
  });

  testWidgets('lists four image previews and navigates all detail images', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1060, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final api = FakeApi()
      ..created = true
      ..hasImage = true
      ..imageCount = 5;
    final assets = FakeAssets(api);
    await mount(tester, api, assets: assets);
    expect(find.text('+1'), findsOneWidget);
    expect(assets.reads, [
      'private-asset',
      'private-asset-2',
      'private-asset-3',
      'private-asset-4',
    ]);
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    expect(find.text('1 / 5 · 1×1'), findsOneWidget);
    final previous = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == '上一张图片',
    );
    expect(tester.widget<IconButton>(previous).onPressed, isNull);
    await tester.tap(find.byTooltip('下一张图片'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 5 · 2×1'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('capture-asset-private-asset-2')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('capture-asset-private-asset')),
      findsNothing,
    );
    await tester.tap(find.byTooltip('查看第 5 张图片'));
    await tester.pumpAndSettle();
    expect(find.text('5 / 5 · 5×1'), findsOneWidget);
    expect(assets.reads.where((id) => id == 'private-asset-5'), hasLength(1));
    expect(find.byTooltip('保存附件'), findsOneWidget);
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(find.text('4 / 5 · 4×1'), findsOneWidget);
  });

  testWidgets(
    'opens a private original and supports keyboard zoom and closing',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1060, 940);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final api = FakeApi()
        ..created = true
        ..hasImage = true;
      final assets = FakeAssets(api)
        ..imageBytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGM4ISL5HwAEkgH18UHs7wAAAABJRU5ErkJggg==',
        );
      await mount(tester, api, assets: assets);
      await tester.tap(find.text('hello').first);
      await tester.pumpAndSettle();
      final open = find.byTooltip('放大查看图片');
      for (
        var attempt = 0;
        attempt < 20 && open.evaluate().isEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pumpAndSettle();
      }
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pumpAndSettle();
      expect(find.text('125%'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.pumpAndSettle();
      expect(find.text('75%'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(assets.reads, ['private-asset']);
    },
  );
  testWidgets('quick form edits extracted tags and retries same request', (
    tester,
  ) async {
    final api = FakeApi()..failCreate = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final input = find.widgetWithText(TextField, '粘贴链接、留下摘录，或写下一个念头…');
    await tester.enterText(input, '记录 #Flutter #中文');
    await tester.pump();
    expect(find.text('#Flutter'), findsOneWidget);
    await tester.tap(find.byTooltip('移除标签：Flutter'));
    await tester.enterText(find.widgetWithText(TextField, '添加收集标签'), '手动');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('#Flutter'), findsNothing);
    expect(find.text('#手动'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('#手动'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(api.createBodies.length, 2);
    expect(api.createBodies[0], api.createBodies[1]);
    expect(api.createBodies.first['rawText'], '记录 #Flutter #中文');
    expect(api.createBodies.first['tags'], ['手动', '中文']);
  });
  for (final inDialog in [false, true]) {
    testWidgets(
      'unconfirmed capture keeps the ${inDialog ? 'full' : 'inline'} draft until retry',
      (tester) async {
        final api = FakeApi()..malformedReceipt = true;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CapturesScreen(
                api: api,
                onOpenDocument: (_) {},
                onOpenAgent: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (inDialog) {
          await tester.tap(find.text('收集'));
          await tester.pumpAndSettle();
        }
        final input = labeledTextField(inDialog ? '文字' : '粘贴链接、留下摘录，或写下一个念头…');
        final save = inDialog
            ? find.descendant(
                of: find.byType(AlertDialog),
                matching: find.text('保存'),
              )
            : find.text('保存');
        await tester.enterText(input, '保留这条');
        await tester.pump();
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(input).controller!.text, '保留这条');
        expect(find.textContaining('保存结果未确认'), findsOneWidget);
        api.malformedReceipt = false;
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(api.createBodies, hasLength(2));
        expect(api.createBodies.first, api.createBodies.last);
      },
    );
  }
  testWidgets('Mac 收集弹窗覆盖工作区，二次确认和主表单共享窗口中心', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = FakeApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              const SizedBox(width: 260),
              Expanded(
                child: Navigator(
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => CapturesScreen(
                      api: api,
                      isMobile: false,
                      onOpenDocument: (_) {},
                      onOpenAgent: (_) {},
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('收集'));
    await tester.pumpAndSettle();
    final form = find.widgetWithText(AlertDialog, '快速收集');
    final raw = labeledTextField('文字');
    expect(tester.getCenter(form).dx, closeTo(500, 1));
    expect(tester.widget<TextField>(raw).autofocus, isTrue);
    Future<void> escape() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }

    await escape();
    expect(form, findsNothing);
    await tester.tap(find.text('收集'));
    await tester.pumpAndSettle();
    final controller = tester.widget<TextField>(raw).controller!;
    controller.value = const TextEditingValue(
      text: 'zhou',
      selection: TextSelection.collapsed(offset: 4),
      composing: TextRange(start: 0, end: 4),
    );
    await tester.pump();
    await escape();
    expect(form, findsOneWidget);
    expect(find.text('收集内容尚未保存'), findsNothing);
    await tester.enterText(raw, '沿河散步 #周末');
    await tester.pumpAndSettle();
    await escape();
    expect(find.text('收集内容尚未保存'), findsOneWidget);
    await escape();
    expect(find.text('收集内容尚未保存'), findsNothing);
    expect(controller.text, '沿河散步 #周末');
    await tester.pumpAndSettle();
    await tester.binding.setSurfaceSize(const Size(820, 540));
    await tester.pumpAndSettle();
    final heading = find.text('快速收集');
    final save = find.descendant(of: form, matching: find.text('保存'));
    final top = tester.getTopLeft(heading);
    final bottom = tester.getBottomRight(save);
    final tag = labeledTextField('添加表单标签');
    await tester.ensureVisible(tag);
    await tester.tap(tag);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(tag).decoration?.hintText, '添加表单标签');
    expect(tester.getTopLeft(heading), top);
    expect(tester.getBottomRight(save), bottom);
    expect(heading.hitTestable(), findsOneWidget);
    expect(save.hitTestable(), findsOneWidget);
    expect(tester.widget<TextField>(raw).controller!.text, '沿河散步 #周末');
    await tester.binding.setSurfaceSize(const Size(1000, 700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    final guard = find.widgetWithText(AlertDialog, '收集内容尚未保存');
    expect(tester.getCenter(guard).dx, closeTo(500, 1));
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(raw).controller!.text, '沿河散步 #周末');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃并离开'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(api.createBodies, isEmpty);
  });

  testWidgets('full capture form sends extracted and manually added tags', (
    tester,
  ) async {
    final api = FakeApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('收集'));
    await tester.pumpAndSettle();
    await tester.enterText(labeledTextField('文字'), '内容 #项目');
    await tester.pump();
    expect(find.text('#项目'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '添加表单标签'), '自选');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('保存')),
    );
    await tester.pumpAndSettle();
    expect(api.createBodies.single['tags'], ['自选', '项目']);
  });

  testWidgets(
    'expanding a quick capture submits its title and first entry atomically',
    (tester) async {
      final api = FakeApi()..failCreate = true;
      final assets = FakeAssets(api);
      final key = GlobalKey<CapturesScreenState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CapturesScreen(
              key: key,
              api: api,
              assetService: assets,
              onOpenDocument: (_) {},
              onOpenAgent: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final quick = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.hintText == '粘贴链接、留下摘录，或写下一个念头…',
      );
      await tester.enterText(quick, '  行内材料 #摘录  ');
      await tester.enterText(find.widgetWithText(TextField, '添加收集标签'), '手动');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.runAsync(
        () => key.currentState!.addQuickFiles([
          XFile.fromData(
            Uint8List.fromList([1, 2]),
            name: 'reference.txt',
            path: 'reference.txt',
          ),
        ]),
      );
      await tester.pumpAndSettle();

      Future<void> expand() async {
        await tester.tap(find.byTooltip('标题、追记与图片'));
        await tester.pumpAndSettle();
      }

      Finder inForm(Finder finder) =>
          find.descendant(of: find.byType(AlertDialog), matching: finder);
      await expand();
      expect(inForm(find.byTooltip('reference.txt')), findsOneWidget);
      expect(inForm(find.text('#手动')), findsOneWidget);
      await tester.tap(inForm(find.text('取消')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(quick).controller!.text, '  行内材料 #摘录  ');
      expect(find.byTooltip('reference.txt'), findsOneWidget);

      await expand();
      final title = inForm(labeledTextField('自定义标题'));
      final entry = inForm(labeledTextField('首条追记'));
      await tester.ensureVisible(title);
      await tester.enterText(title, List.filled(301, '🗂').join());
      await tester.tap(inForm(find.text('保存')));
      await tester.pumpAndSettle();
      expect(inForm(find.text('自定义标题最多 300 字。')), findsOneWidget);
      expect(api.createBodies, isEmpty);
      expect(assets.operations, isEmpty);
      await tester.enterText(title, '  行内标题  ');
      await tester.ensureVisible(entry);
      await tester.enterText(entry, '  初始追记 🗂️  ');
      await tester.tap(inForm(find.text('保存')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(entry).controller!.text, '  初始追记 🗂️  ');
      await tester.tap(inForm(find.text('保存')));
      await tester.pumpAndSettle();
      expect(api.createBodies.length, 2);
      expect(api.createBodies[0], api.createBodies[1]);
      expect(api.createBodies[0], containsPair('title', '行内标题'));
      expect(api.createBodies[0], containsPair('entry', '初始追记 🗂️'));
      expect(api.createBodies[0], containsPair('rawText', '  行内材料 #摘录  '));
      expect(api.createBodies[0], containsPair('tags', ['手动', '摘录']));
      expect(assets.operations.length, 1);
      expect(api.mutations, isEmpty);
      expect(tester.widget<TextField>(quick).controller!.text, isEmpty);
      expect(find.byTooltip('reference.txt'), findsNothing);
    },
  );
  testWidgets(
    'shared departure guard preserves tag-only draft when cancelled',
    (tester) async {
      final api = FakeApi();
      final key = GlobalKey<CapturesScreenState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CapturesScreen(
              key: key,
              api: api,
              onOpenDocument: (_) {},
              onOpenAgent: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '添加收集标签'), '待整理');
      final leaving = key.currentState!.canLeave();
      await tester.pumpAndSettle();
      expect(find.text('收集内容尚未保存'), findsOneWidget);
      await tester.tap(find.text('继续编辑'));
      await tester.pumpAndSettle();
      expect(await leaving, isFalse);
      expect(key.currentState!.quickTagInput.text, '待整理');
    },
  );
  testWidgets('uncommitted tag input is not discarded by saving capture', (
    tester,
  ) async {
    final api = FakeApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, '粘贴链接、留下摘录，或写下一个念头…'),
      '想法',
    );
    await tester.enterText(find.widgetWithText(TextField, '添加收集标签'), '待确认');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(api.createBodies, isEmpty);
    expect(find.text('请先添加或清空标签输入。'), findsOneWidget);
  });
  for (final explicit in [false, true]) {
    testWidgets(
      'multiline note keeps the original text and only an explicit title ($explicit)',
      (tester) async {
        const original = 'hello\n第二行 #折叠屏\n追加一行';
        final api = FakeApi()
          ..created = true
          ..rawText = original
          ..title = explicit ? 'hello' : null;
        await mount(tester, api);
        await tester.tap(find.text('hello').first);
        await tester.pumpAndSettle();
        expect(find.text('添加标题'), explicit ? findsNothing : findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) => w is SelectableText && w.data == original,
          ),
          findsOneWidget,
        );
        expect(api.patches, isEmpty);
      },
    );
  }

  testWidgets(
    'title cancellation keeps the card open and never saves on blur',
    (tester) async {
      final api = FakeApi()..created = true;
      await mount(tester, api);
      await tester.tap(find.text('hello').first);
      await tester.pumpAndSettle();
      final input = find.widgetWithText(TextField, '卡片标题');
      for (final cancelWithKey in [true, false]) {
        await tester.tap(find.byTooltip('编辑标题'));
        await tester.pumpAndSettle();
        await tester.enterText(input, '临时标题');
        if (cancelWithKey) {
          tester.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: '临时标题',
              selection: TextSelection.collapsed(offset: 4),
              composing: TextRange(start: 0, end: 4),
            ),
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(tester.widget<TextField>(input).controller!.text, '临时标题');
          await tester.enterText(input, '返程的笔记');
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          await tester.tap(find.text('取消'), kind: PointerDeviceKind.mouse);
        }
        await tester.pumpAndSettle();
        expect(api.patches, isEmpty);
        expect(input, findsNothing);
        expect(find.text('添加标题'), findsOneWidget);
      }
    },
  );

  testWidgets('inline title saves on submit and blur after composition', (
    tester,
  ) async {
    final api = FakeApi()..created = true;
    await mount(tester, api);
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '卡片标题'), findsNothing);
    expect(find.text('添加标题'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is SelectableText && w.data == 'hello'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('编辑标题'));
    await tester.pumpAndSettle();
    final title = find.widgetWithText(TextField, '卡片标题');
    await tester.enterText(title, '初稿标题');
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '初稿标题',
        selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 0, end: 4),
      ),
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(api.patches, isEmpty);
    await tester.enterText(title, '已提交标题');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(api.patches, [
      {'title': '已提交标题', 'baseRevision': 1},
    ]);
    await tester.tap(find.byTooltip('编辑标题'));
    await tester.pumpAndSettle();
    await tester.enterText(title, '');
    await tester.tap(find.widgetWithText(TextField, '搜索标题、正文或标签…'));
    await tester.pumpAndSettle();
    expect(api.patches.last, {'clearTitle': true, 'baseRevision': 2});
  });

  testWidgets(
    'inline title keeps conflict text and retries on the latest revision',
    (tester) async {
      final api = FakeApi()
        ..created = true
        ..failPatch = true;
      await mount(tester, api);
      await tester.tap(find.text('hello').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('编辑标题'));
      await tester.pumpAndSettle();
      final title = find.widgetWithText(TextField, '卡片标题');
      await tester.enterText(title, '新标题');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(title).controller!.text, '新标题');
      await tester.tap(find.text('转为文章'));
      await tester.pumpAndSettle();
      expect(api.mutations, isEmpty);
      expect(find.text('请先保存卡片标题，再转为文章。'), findsOneWidget);
      api
        ..revision = 4
        ..title = 'Web 标题';
      await tester.tap(find.text('读取最新版本'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(title).controller!.text, '新标题');
      await tester.tap(find.text('重试保存标题'));
      await tester.pumpAndSettle();
      expect(api.patches.last, {'title': '新标题', 'baseRevision': 4});
    },
  );

  testWidgets(
    'a confirmed tag allows closing the detail before the inbox refresh finishes',
    (tester) async {
      final api = FakeApi()..created = true;
      await mount(tester, api);
      await tester.tap(find.text('hello').first);
      await tester.pumpAndSettle();
      final field = find.widgetWithText(TextField, '添加标签');
      await tester.scrollUntilVisible(field, 100, scrollable: detailScroll());
      final refresh = Completer<Object?>();
      final before = api.listQueries.length;
      api.listResponse = (_) => refresh.future;
      await tester.enterText(field, '读书笔记');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(api.assignedTags, ['读书笔记']);
      expect(api.listQueries.length, greaterThan(before));
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      await tester.tap(find.byTooltip('关闭详情'));
      for (var frame = 0; frame < 15; frame++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(find.byTooltip('关闭详情'), findsNothing);
      expect(find.text('#读书笔记'), findsOneWidget);
      refresh.complete({
        'items': [api.card],
        'nextCursor': null,
      });
      await tester.pumpAndSettle();
      expect(find.byTooltip('关闭详情'), findsNothing);
      expect(find.text('#读书笔记'), findsOneWidget);
    },
  );

  testWidgets(
    'tag keyboard selection stays explicit and Escape preserves input',
    (tester) async {
      final api = FakeApi()
        ..created = true
        ..availableTags.addAll(['灵感记录', '灵感收集']);
      await mount(tester, api);
      await tester.tap(find.text('hello').first);
      await tester.pumpAndSettle();
      final field = find.widgetWithText(TextField, '添加标签');
      await tester.scrollUntilVisible(field, 100, scrollable: detailScroll());
      await tester.enterText(field, '灵感');
      await tester.pumpAndSettle();
      const key = ValueKey('capture-tag-suggestion-灵感收集');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(tester.widget<CaptureTagChip>(find.byKey(key)).active, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(key), findsNothing);
      expect(tester.widget<TextField>(field).controller!.text, '灵感');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(api.assignedTags, ['灵感']);
      await tester.enterText(field, '灵感');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(api.assignedTags, ['灵感', '灵感记录']);
    },
  );

  testWidgets(
    'suggests unused workspace tags and adds the selected suggestion',
    (tester) async {
      final api = FakeApi()
        ..created = true
        ..hasTag = true
        ..availableTags.addAll(['灵感', '灵感记录', '项目']);
      await mount(tester, api);
      await tester.tap(find.text('hello').first);
      await tester.pumpAndSettle();
      final field = find.widgetWithText(TextField, '添加标签');
      await tester.scrollUntilVisible(field, 100, scrollable: detailScroll());
      await tester.enterText(field, '#灵');
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('capture-tag-suggestion-灵感')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('capture-tag-suggestion-项目')),
        findsNothing,
      );
      final suggestion = find.byKey(
        const ValueKey('capture-tag-suggestion-灵感记录'),
      );
      await tester.scrollUntilVisible(
        suggestion,
        100,
        scrollable: detailScroll(),
      );
      await tester.tap(suggestion);
      await tester.pumpAndSettle();
      expect(api.assignedTags, ['灵感记录']);
      expect(find.widgetWithText(CaptureTagChip, '灵感记录'), findsOneWidget);
    },
  );

  testWidgets('refreshes a link when no snapshot exists', (tester) async {
    final api = FakeApi()
      ..created = true
      ..captureKind = 'link'
      ..source = 'https://example.com/article';
    await mount(tester, api);
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    final trigger = find.text('重新抓取');
    await tester.scrollUntilVisible(trigger, 100, scrollable: detailScroll());
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(api.mutations, ['/api/v1/captures/$_captureId/refresh-snapshot']);
  });

  testWidgets('starts AI understanding from a card without enrichment', (
    tester,
  ) async {
    final api = FakeApi()..created = true;
    await mount(tester, api);
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    final trigger = find.text('生成摘要');
    await tester.scrollUntilVisible(trigger, 100, scrollable: detailScroll());
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(api.mutations, ['/api/v1/captures/$_captureId/re-enrich']);
    expect(find.text('AI 摘要：处理中'), findsOneWidget);
  });
  testWidgets('failed entry edit keeps the user text available for retry', (
    tester,
  ) async {
    final api = FakeApi()
      ..created = true
      ..hasEntry = true
      ..failPatch = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -1000));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑追记'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '新的追记',
    );
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('保存')),
    );
    await tester.pumpAndSettle();
    expect(find.text('新的追记'), findsOneWidget);
    expect(find.textContaining('保存失败'), findsOneWidget);
  });
  testWidgets(
    'switching card protects unsaved entry from wrong-card submission',
    (tester) async {
      final api = FakeApi()
        ..created = true
        ..twoCaptures = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CapturesScreen(
              api: api,
              onOpenDocument: (_) {},
              onOpenAgent: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('hello').first);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -1000));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '添加追记'), '未保存追记');
      final otherCard = find.text('另一张');
      await tester.ensureVisible(otherCard);
      await tester.pumpAndSettle();
      await tester.tap(otherCard);
      await tester.pumpAndSettle();
      expect(find.text('收集内容尚未保存'), findsOneWidget);
      await tester.tap(find.text('继续编辑'));
      await tester.pumpAndSettle();
      expect(find.text('未保存追记'), findsOneWidget);
    },
  );
  testWidgets('entry sends on Enter and keeps input on Shift Enter', (
    tester,
  ) async {
    final api = FakeApi()..created = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('hello').first);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -1000));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '添加追记'), '追记');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(api.mutations, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(api.mutations, ['/api/v1/captures/$_captureId/entries']);
  });

  testWidgets('multi-select reveals floating batch bar and opens Agent', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1024, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = FakeApi()
      ..created = true
      ..twoCaptures = true;
    List<String>? openedAgentIds;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            onOpenDocument: (_) {},
            onOpenAgent: (ids) => openedAgentIds = ids,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('hello').first));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('capture-card-select-$_captureId')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('capture-batch-bar')), findsOneWidget);
    expect(find.text('已选 1 张'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('capture-card-select-other')));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 张'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('capture-batch-bar')),
        matching: find.text('用 Agent 整理'),
      ),
    );
    await tester.pumpAndSettle();
    expect(openedAgentIds, [_captureId, 'other']);
    expect(find.byKey(const ValueKey('capture-batch-bar')), findsNothing);
  });

  testWidgets(
    'detail fixed bottom bar opens Agent and renders link/quote cards',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = FakeApi()
        ..created = true
        ..captureKind = 'link'
        ..source = 'https://docs.example.com/guide';
      List<String>? agentCaptureIds;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CapturesScreen(
              api: api,
              onOpenDocument: (_) {},
              onOpenAgent: (ids) => agentCaptureIds = ids,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('docs.example.com'), findsOneWidget);
      await tester.tap(find.text('hello').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('用 Agent 整理'));
      await tester.pumpAndSettle();
      expect(agentCaptureIds, [_captureId]);
    },
  );

  testWidgets('sidebar adopts WorkspaceSidebarFrame and honors hideSidebar', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = FakeApi()..created = true;
    Widget buildScreen({required bool hidden}) => MaterialApp(
      home: Scaffold(
        body: CapturesScreen(
          api: api,
          hideSidebar: hidden,
          sidebarHeader: const Text('测试导航'),
          onOpenDocument: (_) {},
          onOpenAgent: (_) {},
        ),
      ),
    );
    await tester.pumpWidget(buildScreen(hidden: false));
    await tester.pumpAndSettle();
    expect(find.byType(WorkspaceSidebarFrame), findsOneWidget);
    expect(find.text('卡片的 #标签 会显示在这里'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('capture-filter-view-all')),
      findsOneWidget,
    );

    await tester.pumpWidget(buildScreen(hidden: true));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('capture-filter-view-all')), findsNothing);

    await tester.pumpWidget(buildScreen(hidden: false));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('capture-filter-view-all')),
      findsOneWidget,
    );
  });

  testWidgets(
    'Soft composer has one focus outline and shares its radius with cards',
    (tester) async {
      final api = FakeApi()..created = true;
      await mount(tester, api);

      final composer = find.byType(CaptureQuickBar);
      final surface = find
          .descendant(of: composer, matching: find.byType(DaAnimatedSurface))
          .first;
      BoxDecoration decoration() =>
          tester.widget<DaAnimatedSurface>(surface).decoration!;
      expect(decoration(), DaTokens.light.composerDecoration(focused: false));
      final before = tester.getSize(surface);
      await tester.tap(
        find
            .descendant(of: composer, matching: find.byType(EditableText))
            .first,
      );
      await tester.pumpAndSettle();
      expect(decoration(), DaTokens.light.composerDecoration(focused: true));
      expect(tester.getSize(surface), before);
      final cardPanel = tester.widget<DaGlassPanel>(
        find
            .descendant(
              of: find.byType(CaptureCardTile),
              matching: find.byType(DaGlassPanel),
            )
            .first,
      );
      expect(cardPanel.radius, DaTokens.light.radiusPanel);
      expect(cardPanel.material, DaGlassMaterial.glass);
    },
  );

  testWidgets(
    'keeps capture cover images cached with gapless playback across detail open, layout toggle, and clears on account switch',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGM4ISL5HwAEkgH18UHs7wAAAABJRU5ErkJggg==',
      );
      final api = FakeApi()
        ..created = true
        ..twoCaptures = true
        ..captureKind = 'link'
        ..source = 'https://example.com/article'
        ..snapshotOverride = {
          'status': 'ready',
          'origin': 'server',
          'title': '封面文章',
          'description': '含封面链接',
          'siteName': 'example.com',
          'coverAssetId': 'cover-asset-1',
          'coverWidth': 1200,
          'coverHeight': 630,
          'hasReadableContent': true,
        };
      final assets = FakeAssets(api)..imageBytes = png;
      Object scope = 'user-a';

      Widget buildApp() => MaterialApp(
        home: Scaffold(
          body: CapturesScreen(
            api: api,
            assetService: assets,
            authenticatedScope: () => scope,
            onOpenDocument: (_) {},
            onOpenAgent: (_) {},
          ),
        ),
      );

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(assets.reads, ['cover-asset-1']);
      final coverFinder = find.descendant(
        of: find.byType(CaptureCardTile),
        matching: find.byType(Image),
      );
      expect(coverFinder, findsAtLeastNWidgets(1));
      for (final image in tester.widgetList<Image>(coverFinder)) {
        expect(image.gaplessPlayback, isTrue);
      }

      // Open desktop split detail pane, switch layout, and close detail pane:
      // cover images must remain rendered without re-fetching.
      await tester.tap(find.byType(CaptureCardTile).first);
      await tester.pump();
      expect(coverFinder, findsAtLeastNWidgets(1));
      await tester.pumpAndSettle();
      expect(assets.reads, ['cover-asset-1']);

      await tester.tap(find.text('时间流'));
      await tester.pump();
      // Synchronous byte cache hit renders the Image immediately on the first frame.
      expect(coverFinder, findsAtLeastNWidgets(1));
      await tester.pumpAndSettle();
      expect(assets.reads, ['cover-asset-1']);

      await tester.tap(find.text('瀑布流'));
      await tester.pump();
      expect(coverFinder, findsAtLeastNWidgets(1));
      await tester.pumpAndSettle();
      expect(assets.reads, ['cover-asset-1']);

      // Same-account filter refresh must keep current cards visible instead of wiping to skeletons.
      final pendingFiltered = Completer<Object?>();
      api.listResponse = (query) {
        if (query['kind'] == 'link') return pendingFiltered.future;
        return {
          'items': [api.card],
          'nextCursor': null,
        };
      };
      await tester.tap(find.byKey(const ValueKey('capture-kind-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('链接').last);
      await tester.pump();
      expect(coverFinder, findsAtLeastNWidgets(1));
      pendingFiltered.complete({
        'items': [api.card],
        'nextCursor': null,
      });
      await tester.pumpAndSettle();
      api.listResponse = null;

      // Account scope switch must purge cached image reads and re-fetch under the new scope.
      scope = 'user-b';
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      expect(assets.reads, ['cover-asset-1', 'cover-asset-1']);
    },
  );

  testWidgets(
    'cover asset read failure is not permanently cached and AVIF bytes fall back to native decoder',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      PlatformImageDecoder.clearCache();
      addTearDown(PlatformImageDecoder.clearCache);

      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGM4ISL5HwAEkgH18UHs7wAAAABJRU5ErkJggg==',
      );
      final fakeAvif = Uint8List.fromList([
        0,
        0,
        0,
        24,
        102,
        116,
        121,
        112,
        97,
        118,
        105,
        102,
      ]);
      var decodeCalls = 0;
      const decodeChannel = MethodChannel('dontsapp/image_decode');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(decodeChannel, (call) async {
            if (call.method == 'decodeToPng') {
              decodeCalls++;
              return png;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(decodeChannel, null),
      );

      final api = FakeApi()
        ..created = true
        ..twoCaptures = true
        ..captureKind = 'link'
        ..source = 'https://example.com/avif'
        ..snapshotOverride = {
          'status': 'ready',
          'origin': 'server',
          'title': 'AVIF 封面文章',
          'description': '外链封面',
          'siteName': 'example.com',
          'coverAssetId': 'cover-avif-1',
          'coverWidth': 1200,
          'coverHeight': 630,
        };
      var attempt = 0;
      final assets = FakeAssets(
        api,
        onRead: (_) async {
          attempt++;
          if (attempt == 1) throw Exception('transient failure');
          return fakeAvif;
        },
      );

      await mount(tester, api, assets: assets);
      await tester.pumpAndSettle();
      // First load failed; must not poison assetReads.
      expect(assets.reads, ['cover-avif-1']);

      // Toggling layout forces thumbnail rebuild and retries the asset read.
      await tester.tap(find.text('时间流'));
      await tester.pumpAndSettle();
      expect(assets.reads, ['cover-avif-1', 'cover-avif-1']);
      expect(decodeCalls, 1);

      final coverImage = tester.widget<Image>(
        find
            .descendant(
              of: find.byType(CaptureCardTile),
              matching: find.byType(Image),
            )
            .first,
      );
      final provider = coverImage.image;
      final memory = provider is ResizeImage
          ? provider.imageProvider as MemoryImage
          : provider as MemoryImage;
      expect(memory.bytes, equals(png));
    },
  );

  testWidgets(
    'CaptureDetailMetadataCard protects empty AI enrichment and distinguishes tags_only from ready',
    (tester) async {
      Widget buildMetadata(Map<String, dynamic> enrichment) => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CaptureDetailMetadataCard(
              card: {
                'id': _captureId,
                'kind': 'link',
                'sourceUrl': 'https://example.com/a',
                'enrichment': enrichment,
              },
              trashed: false,
              busy: false,
              linkReader: false,
              snapshot: null,
              snapshotCover: null,
              imageTitle: 'a',
              enrichment: enrichment,
              loadAsset: (_) async => Uint8List(0),
              onRetryAsset: (_) {},
              onRefreshSnapshot: () {},
              onReEnrich: () {},
            ),
          ),
        ),
      );

      await tester.pumpWidget(
        buildMetadata({
          'status': 'ready',
          'summary': '  ',
          'imageCaption': null,
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('暂无 AI 摘要'), findsOneWidget);
      expect(find.textContaining('已就绪'), findsNothing);
      expect(find.textContaining('已生成'), findsNothing);

      await tester.pumpWidget(
        buildMetadata({'status': 'skipped', 'errorCode': 'tags_only'}),
      );
      await tester.pumpAndSettle();
      expect(find.text('AI 摘要：仅提取标签，暂无摘要'), findsOneWidget);

      await tester.pumpWidget(
        buildMetadata({
          'status': 'ready',
          'basis': 'page_text',
          'summary': '正文提取摘要',
          'imageCaption': '  ',
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('AI 摘要 · 依据网页正文'), findsOneWidget);
      expect(find.text('正文提取摘要'), findsOneWidget);
    },
  );
}

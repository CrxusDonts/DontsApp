import 'dart:io';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:dontsapp_client/app/donts_app.dart';
import 'package:dontsapp_client/app/responsive_layout.dart';
import 'package:dontsapp_client/app/workspace_shell.dart';
import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/data/account_preferences.dart';
import 'package:dontsapp_client/data/document_draft_store.dart';
import 'package:dontsapp_client/features/documents/documents_screen.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_article.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_entry_list.dart';
import 'package:dontsapp_client/features/subscriptions/subscriptions_screen.dart';
import 'package:dontsapp_client/platform/editor_view.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../support/device_clock.dart';
import '../support/subscriptions_fixture.dart';

const _article = ValueKey('subscription-article-pane');
const _entryList = ValueKey('subscription-entry-list');

Widget _harness(
  SubscriptionsFixture fixture,
  GlobalKey<SubscriptionsScreenState> key, {
  bool isMobile = true,
  Brightness brightness = Brightness.light,
  List<DisplayFeature> displayFeatures = const [],
  TextScaler textScaler = TextScaler.noScaling,
  ValueChanged<String>? onCapture,
}) => WorkspaceDeviceScope(
  isMobile: isMobile,
  child: MaterialApp(
    theme: workspaceTheme(brightness),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(displayFeatures: displayFeatures, textScaler: textScaler),
      child: child!,
    ),
    home: Scaffold(
      body: SubscriptionsScreen(
        key: key,
        api: fixture.client,
        preferences: AccountPreferences(fixture.client),
        onOpenCapture: (id, {required trashed}) => onCapture?.call(id),
      ),
    ),
  ),
);

Finder _row(String id) => find.byKey(ValueKey(id));

void main() {
  mockDeviceClock();
  setUp(() => DaMotion.disableContinuousAnimations = true);
  tearDown(() => DaMotion.disableContinuousAnimations = false);

  testWidgets(
    'Mac traversal reaches list controls, entries and reader in order',
    (tester) async {
      tester.view.physicalSize = const Size(1390, 880);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = SubscriptionsFixture(articles: 3);
      final key = GlobalKey<SubscriptionsScreenState>();
      await tester.pumpWidget(_harness(fixture, key, isMobile: false));
      await tester.pumpAndSettle();

      final order = <String>[];
      for (var index = 0; index < 26; index++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final node = FocusManager.instance.primaryFocus!;
        final target = find.byElementPredicate(
          (element) => element == node.context,
        );
        bool within(Finder widget) =>
            find.ancestor(of: target, matching: widget).evaluate().isNotEmpty;
        if (within(find.byKey(const ValueKey('subscription-search')))) {
          order.add('search');
        }
        if (within(_row('entry-0'))) order.add('first');
        if (within(_row('entry-2'))) order.add('last');
        expect(node.debugLabel, isNot('订阅阅读器'));
        if (node.debugLabel == '订阅正文') {
          order.add('reader');
          break;
        }
      }
      expect(order, ['search', 'first', 'last', 'reader']);
      expect(fixture.rows.first['read'], false);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.pumpAndSettle();
      expect(fixture.rows.first['starred'], true);
    },
  );

  testWidgets(
    'inline desktop preview does not mark read, and can focus the reader',
    (tester) async {
      tester.view.physicalSize = const Size(1390, 880);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = SubscriptionsFixture();
      final key = GlobalKey<SubscriptionsScreenState>();
      await tester.pumpWidget(_harness(fixture, key, isMobile: false));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(_article),
          matching: find.text(firstArticleTitle),
        ),
        findsOneWidget,
      );
      expect(fixture.rows.first['read'], false);
      expect(find.byType(Image), findsNothing);

      await tester.tap(_row('entry-0'));
      await tester.pumpAndSettle();
      expect(fixture.rows.first['read'], true);
      expect(_row('entry-0'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.pumpAndSettle();
      expect(fixture.rows.first['starred'], true);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      expect(find.byKey(_entryList), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(_entryList), findsOneWidget);
      await tester.tap(find.byTooltip('文章菜单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('标为未读'));
      await tester.pumpAndSettle();
      expect(fixture.rows.first['read'], false);
      expect(
        fixture.requests.where((item) => item.method == 'PATCH'),
        hasLength(3),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('desktop keeps the newly selected row across an unread page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1390, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = SubscriptionsFixture(articles: 9, pageSize: 3);
    final key = GlobalKey<SubscriptionsScreenState>();
    await tester.pumpWidget(_harness(fixture, key, isMobile: false));
    await tester.pumpAndSettle();

    await tester.tap(_row('entry-0'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 46));
    await tester.pumpAndSettle();
    // The list refilled through entry-4 during sync, while the reader was still
    // on its first page.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.pumpAndSettle();
    expect(fixture.rows[3]['read'], true);
    expect(fixture.rows[4]['read'], false);
    expect(fixture.rows[5]['read'], false);
    final selected = find
        .descendant(of: _row('entry-3'), matching: find.byType(Semantics))
        .first;
    expect(tester.widget<Semantics>(selected).properties.selected, true);
    expect(
      fixture.requests.where(
        (request) => request.queryParameters['cursor'] == 'entry-2',
      ),
      isNotEmpty,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'mobile returns to the existing scroll anchor and keeps read until leaving',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = SubscriptionsFixture();
      final key = GlobalKey<SubscriptionsScreenState>();
      await tester.pumpWidget(_harness(fixture, key));
      await tester.pumpAndSettle();
      expect(find.byType(WorkspaceMobileTopBar), findsOneWidget);
      await tester.drag(find.byKey(_entryList), const Offset(0, -630));
      await tester.pumpAndSettle();
      final entry = _row('entry-10');
      final previous = tester.getTopLeft(_row('entry-9')).dy;
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(fixture.rows[10]['read'], true);
      expect(find.byType(WorkspaceMobileTopBar), findsNothing);
      expect(find.byKey(_article), findsOneWidget);
      expect(key.currentState!.handleBack(), true);
      await tester.pumpAndSettle();
      expect(find.byKey(_article), findsNothing);
      expect(entry, findsNothing);
      expect(tester.getTopLeft(_row('entry-9')).dy, closeTo(previous, 1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'detail survives fold and color scheme switch without another read write',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = SubscriptionsFixture();
      final key = GlobalKey<SubscriptionsScreenState>();
      await tester.pumpWidget(_harness(fixture, key));
      await tester.pumpAndSettle();
      await tester.tap(_row('entry-0'));
      await tester.pumpAndSettle();
      final scroll = find.descendant(
        of: find.byKey(_article),
        matching: find.byType(CustomScrollView),
      );
      await tester.drag(scroll, const Offset(0, -410));
      await tester.pumpAndSettle();
      final before = tester
          .state<ScrollableState>(
            find
                .descendant(of: scroll, matching: find.byType(Scrollable))
                .first,
          )
          .position
          .pixels;
      tester.view.physicalSize = const Size(840, 630);
      await tester.pumpWidget(
        _harness(
          fixture,
          key,
          brightness: Brightness.dark,
          displayFeatures: const [
            DisplayFeature(
              bounds: Rect.fromLTWH(403, 0, 22, 630),
              type: DisplayFeatureType.hinge,
              state: DisplayFeatureState.unknown,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      final after = tester
          .state<ScrollableState>(
            find
                .descendant(of: scroll, matching: find.byType(Scrollable))
                .first,
          )
          .position
          .pixels;
      expect(after, closeTo(before, 1));
      expect(tester.getTopLeft(find.byKey(_article)).dx, greaterThan(425));
      expect(
        fixture.requests.where((item) => item.method == 'PATCH'),
        hasLength(1),
      );
      final menu = find.byTooltip('文章菜单');
      final toggle = find.byKey(const ValueKey('subscription-read-toggle'));
      expect(
        tester.getCenter(menu).dy,
        closeTo(tester.getCenter(toggle).dy, 1),
      );
      expect(tester.getSize(menu).height, greaterThanOrEqualTo(44));
      expect(find.byTooltip('上一篇 (K)'), findsNothing);
      expect(
        tester
            .widget<SubscriptionArticle>(find.byType(SubscriptionArticle))
            .inlineLink,
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'extract failure retains summary and unclear save response opens one card',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = SubscriptionsFixture()
        ..summaryOnly = true
        ..failExtract = true
        ..loseSaveResponse = true;
      final key = GlobalKey<SubscriptionsScreenState>();
      final opened = <String>[];
      await tester.pumpWidget(_harness(fixture, key, onCapture: opened.add));
      await tester.pumpAndSettle();
      await tester.tap(_row('entry-0'));
      await tester.pumpAndSettle();
      expect(find.text('来源摘要'), findsOneWidget);
      await tester.tap(find.text('提取正文'));
      await tester.pumpAndSettle();
      expect(find.text('来源摘要'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('subscription-save')));
      await tester.pumpAndSettle();
      final confirm = find.descendant(
        of: find.byType(ShadDialog),
        matching: find.text('存入收集箱'),
      );
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(find.text('已存入'), findsOneWidget);
      expect(find.text('已存入摘录'), findsOneWidget);
      expect(opened, isEmpty);
      await tester.tap(find.byKey(const ValueKey('subscription-save')));
      await tester.pumpAndSettle();
      expect(opened, ['capture-1']);
      expect(
        fixture.requests.where((item) => item.uri.path.endsWith('/save')),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'workspace mobile entry preserves the ordered top navigation and hardware back',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = SubscriptionsFixture();
      final session = fixture.session;
      await tester.runAsync(session.restore);
      await tester.pumpWidget(DontsApp(session: session, isMobile: true));
      await tester.pumpAndSettle();
      final tab = find.byKey(const ValueKey('mobile-top-nav-subscriptions'));
      final docs = find.byKey(const ValueKey('mobile-top-nav-documents'));
      expect(
        tester.getTopLeft(tab).dx,
        greaterThan(tester.getTopLeft(docs).dx),
      );
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(find.byType(SubscriptionEntryList), findsOneWidget);
      expect(
        fixture.requests
            .where((item) => item.uri.path == subscriptionsPath)
            .single
            .headers['Authorization'],
        'Bearer fixture-token',
      );
      await tester.tap(_row('entry-0'));
      await tester.pumpAndSettle();
      expect(tab, findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tab, findsOneWidget);
      expect(find.byKey(_article), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );

  testWidgets(
    'discovery previews existing feeds and management creates a group',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = SubscriptionsFixture(articles: 3);
      final key = GlobalKey<SubscriptionsScreenState>();
      await tester.pumpWidget(_harness(fixture, key));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('添加订阅'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('subscription-discover-url')),
        'https://source.example',
      );
      await tester.tap(
        find.byKey(const ValueKey('subscription-discover-confirm')),
      );
      await tester.pumpAndSettle();
      expect(find.text('确认订阅'), findsOneWidget);
      expect(find.text('已订阅'), findsOneWidget);
      expect(find.text('最近更新'), findsOneWidget);
      await tester.tap(find.text('打开来源'));
      await tester.pumpAndSettle();
      expect(
        fixture.requests.where(
          (item) => item.uri.path == '$subscriptionsPath/sources',
        ),
        isEmpty,
      );

      await tester.tap(find.byTooltip('订阅列表菜单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('管理订阅'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('新建分组'));
      await tester.pumpAndSettle();
      expect(find.text('管理订阅'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('subscription-group-name')),
        '工程',
      );
      await tester.tap(find.text('保存分组'));
      await tester.pumpAndSettle();
      expect(fixture.groups.single['name'], '工程');
      expect(find.text('工程'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('batch confirmation is a server snapshot and can be undone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = SubscriptionsFixture(articles: 3);
    final key = GlobalKey<SubscriptionsScreenState>();
    await tester.pumpWidget(_harness(fixture, key));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('订阅列表菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部标为已读'));
    await tester.pumpAndSettle();
    expect(find.textContaining('当前的 3 篇'), findsOneWidget);

    fixture.rows.insert(0, {
      ...fixture.rows.first,
      'id': 'entry-arrived',
      'title': '确认后新到的文章',
      'publishedAt': DateTime.now().toUtc().toIso8601String(),
    });
    await tester.tap(find.text('标为已读'));
    await tester.pumpAndSettle();
    expect(find.text('确认后新到的文章'), findsOneWidget);
    expect(fixture.rows.skip(1).every((row) => row['read'] == true), true);
    expect(fixture.rows.first['read'], false);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(fixture.rows.every((row) => row['read'] == false), true);
    expect(_row('entry-0'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('background new articles wait for the user to merge the list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = SubscriptionsFixture(articles: 5);
    final key = GlobalKey<SubscriptionsScreenState>();
    await tester.pumpWidget(_harness(fixture, key));
    await tester.pumpAndSettle();
    fixture.rows.insert(0, {
      ...fixture.rows.first,
      'id': 'entry-new',
      'title': '后台新文章',
      'publishedAt': DateTime.now().toUtc().toIso8601String(),
      'discoveredAt': DateTime.now().toUtc().toIso8601String(),
    });
    await tester.pump(const Duration(seconds: 46));
    await tester.pumpAndSettle();
    expect(find.text('后台新文章'), findsNothing);
    await tester.tap(find.text('有 1 篇新文章'));
    await tester.pumpAndSettle();
    expect(find.text('后台新文章'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('long reading metadata wraps at 320 dp with 200% text scaling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = SubscriptionsFixture(articles: 2);
    final key = GlobalKey<SubscriptionsScreenState>();
    fixture.rows[0].addAll({
      'author': '作者姓名作者姓名作者姓名作者姓名作者姓名作者姓名',
      'sourceTitle': '来自非常长名称的订阅来源示例',
      'publishedAt': null,
      'discoveredAt': '2024-01-06T16:00:00Z',
    });
    await tester.pumpWidget(
      _harness(fixture, key, textScaler: TextScaler.linear(2)),
    );
    await tester.pumpAndSettle();
    expect(find.text('订阅'), findsNothing);
    expect(
      find.byKey(const ValueKey('mobile-top-nav-subscriptions')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.tap(_row('entry-0'));
    await tester.pumpAndSettle();
    final meta = find.textContaining('作者姓名作者姓名');
    expect(meta, findsOneWidget);
    expect(tester.getSize(meta).height, greaterThan(55));
    expect(find.textContaining('2024-01'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'the workspace subscription entry respects the document draft guard',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temporary = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('rss-route-draft-'),
      ))!;
      EditorView.testPlatformViewBuilder = (_, _, _) => const SizedBox.shrink();
      addTearDown(() => EditorView.testPlatformViewBuilder = null);
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        paths,
        (_) async => temporary.path,
      );
      addTearDown(() async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          paths,
          null,
        );
        await temporary.delete(recursive: true);
      });

      final fixture = SubscriptionsFixture(articles: 1);
      final session = fixture.session;
      await tester.runAsync(session.restore);
      await tester.pumpWidget(DontsApp(session: session, isMobile: false));
      await tester.pumpAndSettle();
      GoRouter.of(tester.element(find.byType(DocumentsScreen)))
          .go('/documents?id=doc-draft');
      await tester.pump();
      await tester.runAsync(() async {
        for (
          var attempts = 0;
          attempts < 8 && find.byType(EditorView).evaluate().isEmpty;
          attempts++
        ) {
          await tester.pump(const Duration(milliseconds: 20));
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
      await tester.pumpAndSettle();
      final editor = tester.widget<EditorView>(find.byType(EditorView));
      const title = '切换前仍需保留的标题';
      await tester.runAsync(() async {
        editor.onTitleChanged?.call(title);
        final drafts = LocalDocumentDraftStore(
          supportDirectory: () async => temporary,
        );
        DocumentDraft? verified;
        for (var attempts = 0; attempts < 10 && verified == null; attempts++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          verified = await drafts.read((
            origin: 'https://fixture.invalid',
            accountId: 'fixture-owner',
            documentId: 'doc-draft',
          ));
        }
        expect(verified?.title, title);
      });

      await tester.tap(find.byKey(const ValueKey('nav-subscriptions')));
      await tester.pumpAndSettle();
      expect(find.text('文档尚未保存'), findsOneWidget);
      await tester.tap(find.text('返回编辑'));
      await tester.pumpAndSettle();
      expect(find.byType(EditorView), findsOneWidget);
      expect(
        fixture.requests.where((item) => item.uri.path == subscriptionsPath),
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );

  testWidgets('reader actions keep a full touch row on small screens', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final (width, scale) in [(320.0, 1.0), (350.0, 1.2), (390.0, 2.0)]) {
      tester.view.physicalSize = Size(width, 740);
      final fixture = SubscriptionsFixture();
      final key = GlobalKey<SubscriptionsScreenState>();
      await tester.pumpWidget(
        _harness(fixture, key, textScaler: TextScaler.linear(scale)),
      );
      await tester.pumpAndSettle();
      await tester.tap(_row('entry-0'));
      await tester.pumpAndSettle();
      final menu = find.byTooltip('文章菜单');
      final center = tester.getCenter(menu).dy;
      expect(tester.getSize(menu).height, greaterThanOrEqualTo(44));
      for (final name in ['read-toggle', 'star', 'save']) {
        final control = find.byKey(ValueKey('subscription-$name'));
        expect(tester.getCenter(control).dy, closeTo(center, 1));
        expect(tester.getSize(control).shortestSide, greaterThanOrEqualTo(44));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}

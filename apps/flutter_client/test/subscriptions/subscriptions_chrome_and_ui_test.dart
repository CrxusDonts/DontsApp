import 'package:dontsapp_client/app/donts_app.dart';
import 'package:dontsapp_client/app/responsive_layout.dart';
import 'package:dontsapp_client/app/workspace_shell.dart';
import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/data/account_preferences.dart';
import 'package:dontsapp_client/features/settings/shortcuts_settings.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_article.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_article_blocks.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_models.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_sources.dart';
import 'package:dontsapp_client/features/subscriptions/subscriptions_screen.dart';
import 'package:dontsapp_client/platform/window_chrome.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multi_split_view/multi_split_view.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../support/device_clock.dart';
import '../support/subscriptions_fixture.dart';

void main() {
  mockDeviceClock();
  setUp(() => DaMotion.disableContinuousAnimations = true);
  tearDown(() => DaMotion.disableContinuousAnimations = false);

  testWidgets('退出桌面设置后仍在原订阅文章，Esc 优先交给组合输入和弹窗', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1240, 820);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final fixture = SubscriptionsFixture(articles: 4);
    final session = fixture.session;
    addTearDown(session.dispose);
    await tester.runAsync(session.restore);
    await tester.pumpWidget(DontsApp(session: session, isMobile: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('订阅'));
    await tester.pumpAndSettle();
    final reader = find.byType(SubscriptionsScreen);
    final state = tester.state(reader);
    final title = find.text('工程手记第 3 篇文章');
    await tester.tap(title.first);
    await tester.pumpAndSettle();
    expect(title, findsNWidgets(2));

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    final filter = find.byKey(const ValueKey('settings-filter-input'));
    await tester.tap(filter);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '快捷',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<DaSearchField>(filter).controller.text, '快捷');
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(filter, '快捷');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.byTooltip('返回工作区'), findsOneWidget);

    await tester.tap(find.text('搜索或执行命令'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回工作区'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.state(reader), same(state));
    expect(title, findsNWidgets(2));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'macOS window chrome aligns sidebar and panes, clears traffic lights in collapsed/narrow/focus modes, and provides WindowDragArea',
    (tester) async {
      final chrome = WindowChromeController(isMacOS: true);
      addTearDown(chrome.dispose);
      final fixture = SubscriptionsFixture();

      Widget buildShell({required double width, required bool collapsed}) {
        final narrow = width < 1060;
        return WorkspaceDeviceScope(
          isMobile: false,
          child: MaterialApp(
            theme: workspaceTheme(Brightness.light),
            home: Scaffold(
              body: WorkspaceSidebarFrame(
                chromeController: chrome,
                hidden: collapsed || narrow,
                onExpandSidebar: narrow ? null : () {},
                sidebar: const SizedBox.expand(),
                content: SubscriptionsScreen(
                  api: fixture.client,
                  preferences: AccountPreferences(fixture.client),
                  chromeController: chrome,
                  onOpenCapture: (_, {required trashed}) {},
                ),
              ),
            ),
          ),
        );
      }

      // 1. Wide windowed macOS with sidebar expanded: sidebar & list & article align at 36px.
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(buildShell(width: 1280, collapsed: false));
      await tester.pumpAndSettle();

      final sidebarTop = tester
          .getTopLeft(find.byKey(const ValueKey('workspace-sidebar-panel')))
          .dy;
      final listTop = tester
          .getTopLeft(find.byKey(const ValueKey('subscription-list-pane')))
          .dy;
      final articleTop = tester
          .getTopLeft(find.byKey(const ValueKey('subscription-article-pane')))
          .dy;
      expect(sidebarTop, kMacTrafficLightTopClearance);
      expect(listTop, sidebarTop);
      expect(articleTop, sidebarTop);
      expect(find.byType(WindowDragArea), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(SubscriptionsScreen),
          matching: find.byType(MultiSplitView),
        ),
        findsOneWidget,
      );

      // 2. Collapsed sidebar: list and article clear expand control (>= 46px).
      await tester.pumpWidget(buildShell(width: 1280, collapsed: true));
      await tester.pumpAndSettle();
      expect(
        tester
            .getTopLeft(find.byKey(const ValueKey('subscription-list-pane')))
            .dy,
        greaterThanOrEqualTo(kMacTitlebarHeight),
      );

      // 3. Narrow desktop (800px, no sidebar): clears macOS traffic lights (>= 36px).
      tester.view.physicalSize = const Size(800, 760);
      await tester.pumpWidget(buildShell(width: 800, collapsed: false));
      await tester.pumpAndSettle();
      expect(
        tester
            .getTopLeft(find.byKey(const ValueKey('subscription-list-pane')))
            .dy,
        greaterThanOrEqualTo(kMacTrafficLightTopClearance),
      );

      // 4. Focus mode: toolbar clears MacTrafficLightSpacer (>= 76px).
      tester.view.physicalSize = const Size(1280, 860);
      await tester.pumpWidget(buildShell(width: 1280, collapsed: false));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('entry-0')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      expect(find.byType(MacTrafficLightSpacer), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('subscription-star'))).dx,
        greaterThanOrEqualTo(kMacTrafficLightInset),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'mobile top bar stays at identical coordinates when switching to /subscriptions',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = SubscriptionsFixture(articles: 2);
      final session = fixture.session;
      await tester.runAsync(session.restore);
      await tester.pumpWidget(DontsApp(session: session, isMobile: true));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('mobile-top-nav-captures')));
      await tester.pumpAndSettle();
      final capturesTopLeft = tester.getTopLeft(
        find.byType(WorkspaceMobileTopBar),
      );

      await tester.tap(
        find.byKey(const ValueKey('mobile-top-nav-subscriptions')),
      );
      await tester.pumpAndSettle();
      final subsTopLeft = tester.getTopLeft(find.byType(WorkspaceMobileTopBar));

      expect(subsTopLeft.dx, closeTo(capturesTopLeft.dx, 0.1));
      expect(subsTopLeft.dy, closeTo(capturesTopLeft.dy, 0.1));
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );

  testWidgets('desktop wheel scroll triggers loadMore pagination', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = SubscriptionsFixture(articles: 25, pageSize: 10);
    await tester.pumpWidget(
      WorkspaceDeviceScope(
        isMobile: false,
        child: MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: Scaffold(
            body: SubscriptionsScreen(
              api: fixture.client,
              preferences: AccountPreferences(fixture.client),
              onOpenCapture: (_, {required trashed}) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('entry-12')), findsNothing);

    final listCenter = tester.getCenter(
      find.byKey(const ValueKey('subscription-entry-list')),
    );
    for (var i = 0; i < 6; i++) {
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: listCenter,
          scrollDelta: const Offset(0, 420),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(
      fixture.requests.where(
        (req) =>
            req.uri.path == '$subscriptionsPath/entries' &&
            req.queryParameters['cursor'] != null,
      ),
      isNotEmpty,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'article markdown renders alt image pills, highlighted code copy toast, tables, blockquotes, and serif headings',
    (tester) async {
      final copied = <String>[];
      const clipboard = SystemChannels.platform;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        clipboard,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          clipboard,
          null,
        ),
      );

      final entry = SubscriptionEntry.fromJson(
        SubscriptionsFixture(articles: 1).rows.single,
      );
      final detail = SubscriptionDetail(
        entry: entry,
        version: 'v1',
        kind: SubscriptionContentKind.body,
        markdown: '''
# 一级标题

## 二级标题

> 这是一段暖色引用内容。

![架构图](https://example.com/arch.png)

![](https://example.com/empty.png)

```dart
void main() {
  print('hello');
}
```

| 列A | 列B |
| --- | --- |
| 单元格1 | 单元格2 |
''',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: Builder(
            builder: (context) => ensureDaShadTheme(
              context,
              child: Scaffold(
                body: SubscriptionArticle(
                  detail: detail,
                  extracted: false,
                  extracting: false,
                  serif: true,
                  wide: false,
                  availableWidth: 680,
                  inlineLink: false,
                  onToggleContent: () {},
                  onOpenLink: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('[图片：架构图]'), findsOneWidget);
      expect(find.text('[图片]'), findsOneWidget);
      expect(find.byType(SubscriptionCodeBlock), findsOneWidget);
      expect(find.byType(SubscriptionMarkdownTable), findsOneWidget);
      expect(find.text('单元格1'), findsOneWidget);
      expect(find.textContaining('暖色引用内容'), findsOneWidget);

      final h1 = tester.widget<Text>(find.text('一级标题'));
      final h1Style = _resolveTextStyle(h1);
      expect(h1Style?.fontSize, 24);
      expect(h1Style?.fontFamily, DaTokens.defaultFontSerif);

      await tester.tap(find.text('复制'));
      await tester.pumpAndSettle();
      expect(copied.single, contains("print('hello');"));
      expect(find.text('已复制代码'), findsOneWidget);
    },
  );

  testWidgets(
    'hides unread 0 label, animates sidebar group disclosure, and exposes shortcuts, command palette, and foldable + action',
    (tester) async {
      // 1. ShortcutsSettings includes 订阅 group.
      await tester.pumpWidget(
        MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: const Scaffold(
            body: SingleChildScrollView(child: ShortcutsSettings()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('订阅'), findsOneWidget);
      expect(find.text('阅读下一篇文章'), findsOneWidget);

      // 2. Unread 0 hidden & sidebar disclosure toggles cleanly.
      final fixture = SubscriptionsFixture(articles: 1);
      fixture.rows.first['read'] = true;
      fixture.groups.add({'id': 'group-1', 'name': '技术博客'});
      fixture.groupId = 'group-1';

      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        WorkspaceDeviceScope(
          isMobile: false,
          child: MaterialApp(
            theme: workspaceTheme(Brightness.light),
            home: Scaffold(
              body: Column(
                children: [
                  SubscriptionSources(
                    overview: SubscriptionOverview(
                      groups: const [SubscriptionGroup('group-1', '技术博客')],
                      sources: [
                        SubscriptionSource.fromJson({
                          ...fixture.source,
                          'lastError': '连接超时',
                        }),
                      ],
                    ),
                    selected: allSubscriptionSources,
                    onSelect: (_) {},
                  ),
                  Expanded(
                    child: SubscriptionsScreen(
                      api: fixture.client,
                      preferences: AccountPreferences(fixture.client),
                      onOpenCapture: (_, {required trashed}) {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('未读 0'), findsNothing);
      expect(find.text('未读'), findsOneWidget);
      expect(find.byIcon(LucideIcons.circleAlert), findsWidgets);

      expect(find.text('工程手记'), findsOneWidget);
      await tester.tap(find.byTooltip('收起技术博客'));
      await tester.pumpAndSettle();
      expect(find.text('工程手记'), findsNothing);

      // 3. DontsApp palette & foldable rail '+' on /subscriptions.
      final session = fixture.session;
      await tester.runAsync(session.restore);
      tester.view.physicalSize = const Size(900, 700);
      await tester.pumpWidget(DontsApp(session: session, isMobile: true));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('foldable-rail-subscriptions')),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('添加订阅'), findsWidgets);
      await tester.tap(
        find.byKey(const ValueKey('foldable-rail-primary-action')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('subscription-discover-url')),
        findsOneWidget,
      );
      Navigator.of(
        tester.element(find.byKey(const ValueKey('subscription-discover-url'))),
      ).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('foldable-rail-search')));
      await tester.pumpAndSettle();
      expect(find.text('订阅'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );

  testWidgets(
    'add subscription uses native ShadInput without notched border and clamps long URL entries to 2 lines',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const longUrlTitle =
          'https://news.example.com/articles/2026/12/14/very-long-url-slug?utm_source=feed&utm_medium=rss&utm_campaign=digest_number_one';
      final fixture = SubscriptionsFixture(articles: 1)
        ..rows[0]['title'] = longUrlTitle
        ..rows[0]['url'] = longUrlTitle;
      final preferences = AccountPreferences(fixture.client);
      addTearDown(preferences.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: SubscriptionsScreen(
            api: fixture.client,
            preferences: preferences,
            onOpenCapture: (_, {required trashed}) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final urlTitleText = tester.widget<Text>(find.text(longUrlTitle));
      expect(urlTitleText.maxLines, 2);
      expect(urlTitleText.overflow, TextOverflow.ellipsis);

      await tester.tap(find.byTooltip('添加订阅'));
      await tester.pumpAndSettle();
      final urlField = find.byKey(const ValueKey('subscription-discover-url'));
      expect(urlField, findsOneWidget);
      expect(tester.widget(urlField), isA<ShadInput>());
      expect(find.text('网站或订阅地址'), findsOneWidget);
      expect(
        find.descendant(of: urlField, matching: find.byType(InputDecorator)),
        findsNothing,
      );
    },
  );
}

TextStyle? _resolveTextStyle(Text widget) {
  if (widget.style != null) return widget.style;
  TextStyle? visit(InlineSpan? span) {
    if (span is! TextSpan) return null;
    if (span.style != null) return span.style;
    for (final child in span.children ?? const <InlineSpan>[]) {
      final found = visit(child);
      if (found != null) return found;
    }
    return null;
  }

  return visit(widget.textSpan);
}

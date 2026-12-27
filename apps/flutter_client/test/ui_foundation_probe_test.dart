// Shares Flutter Material types with MaterialApp.router in app shell.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

class _OpenCommandPaletteIntent extends Intent {
  const _OpenCommandPaletteIntent();
}

void main() {
  tearDown(() {
    DaMotion.disableContinuousAnimations = false;
  });

  group('Phase 0 Probe: ShadApp.custom + MaterialApp.router coexistence', () {
    testWidgets(
      'coexists in light/dark themes with IME TextField, ShadInput, and Shortcuts',
      (tester) async {
        var shortcutTriggered = 0;
        final textController = TextEditingController();
        final shadInputController = TextEditingController();
        final router = GoRouter(
          initialLocation: '/',
          routes: <RouteBase>[
            GoRoute(
              path: '/',
              builder: (context, state) {
                final da = context.da;
                final shad = ShadTheme.of(context);
                return Shortcuts(
                  shortcuts: const <ShortcutActivator, Intent>{
                    SingleActivator(LogicalKeyboardKey.keyK, meta: true):
                        _OpenCommandPaletteIntent(),
                  },
                  child: Actions(
                    actions: <Type, Action<Intent>>{
                      _OpenCommandPaletteIntent:
                          CallbackAction<_OpenCommandPaletteIntent>(
                            onInvoke: (_) {
                              shortcutTriggered += 1;
                              return null;
                            },
                          ),
                    },
                    child: Focus(
                      autofocus: true,
                      child: Scaffold(
                        backgroundColor: da.paper,
                        body: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'Theme Probe',
                                key: const Key('probe_title'),
                                style: shad.textTheme.h3,
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                key: const Key('ime_text_field'),
                                controller: textController,
                              ),
                              const SizedBox(height: 8),
                              ShadInput(
                                key: const Key('shad_input'),
                                controller: shadInputController,
                                placeholder: const Text('搜索知识库'),
                              ),
                              const SizedBox(height: 8),
                              ShadButton(
                                key: const Key('shad_btn'),
                                onPressed: () {
                                  ShadSonner.of(
                                    context,
                                  ).show(const ShadToast(title: Text('已保存草稿')));
                                },
                                child: const Text('保存'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        );
        addTearDown(router.dispose);
        addTearDown(textController.dispose);
        addTearDown(shadInputController.dispose);

        await tester.pumpWidget(
          buildWorkspaceShadApp(
            themeMode: ThemeMode.light,
            appBuilder: (context) => MaterialApp.router(
              theme: workspaceTheme(Brightness.light),
              darkTheme: workspaceTheme(Brightness.dark),
              themeMode: ThemeMode.light,
              routerConfig: router,
              builder: (context, child) => ShadAppBuilder(child: child),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ctx = tester.element(find.byKey(const Key('probe_title')));
        final da = ctx.da;
        final shad = ShadTheme.of(ctx);
        final mat = Theme.of(ctx);
        expect(da.canvas, const Color(0xFFFAFAFA));
        expect(da.paper, const Color(0xFFFFFFFF));
        expect(da.primary, const Color(0xFF121212));
        expect(da.amber, const Color(0xFF155FC4));
        expect(da.accent, const Color(0xFF116FF8));
        expect(da.glow, const Color(0xFF0967E8));
        expect(da.onGlow, const Color(0xFFFFFFFF));
        expect(shad.colorScheme.background, da.canvas);
        expect(shad.colorScheme.primary, da.action);
        expect(shad.primaryButtonTheme.backgroundColor, da.glow);
        expect(shad.primaryButtonTheme.foregroundColor, da.onGlow);
        expect(mat.splashFactory, NoSplash.splashFactory);

        // Verify global shortcut triggers cleanly.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        expect(shortcutTriggered, 1);

        // Verify IME composing state in Material TextField.
        await tester.tap(find.byKey(const Key('ime_text_field')));
        await tester.pump();
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '温润zhishi',
            selection: TextSelection.collapsed(offset: 8),
            composing: TextRange(start: 2, end: 8),
          ),
        );
        await tester.pump();
        expect(
          textController.value.composing,
          const TextRange(start: 2, end: 8),
        );
        expect(textController.text, '温润zhishi');

        // Commit IME composition.
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '温润知识库',
            selection: TextSelection.collapsed(offset: 5),
            composing: TextRange.empty,
          ),
        );
        await tester.pump();
        expect(textController.value.composing, TextRange.empty);
        expect(textController.text, '温润知识库');

        // Verify ShadInput accepts Chinese text.
        await tester.enterText(find.byKey(const Key('shad_input')), '赤陶墨');
        await tester.pump();
        expect(shadInputController.text, '赤陶墨');

        // Verify ShadSonner toast renders cleanly inside MaterialApp.router.
        await tester.tap(find.byKey(const Key('shad_btn')));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('已保存草稿'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      },
    );

    testWidgets('applies dark Soft tokens across ShadTheme and Theme', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/',
        routes: <RouteBase>[
          GoRoute(
            path: '/',
            builder: (context, state) => const Scaffold(
              body: Text('Dark Probe', key: Key('dark_probe_title')),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        buildWorkspaceShadApp(
          themeMode: ThemeMode.dark,
          appBuilder: (context) => MaterialApp.router(
            theme: workspaceTheme(Brightness.light),
            darkTheme: workspaceTheme(Brightness.dark),
            themeMode: ThemeMode.dark,
            routerConfig: router,
            builder: (context, child) => ShadAppBuilder(child: child),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ctx = tester.element(find.byKey(const Key('dark_probe_title')));
      expect(ctx.da.canvas, const Color(0xFF0C0C0C));
      expect(ctx.da.paper, const Color(0xFF131313));
      expect(ctx.da.primary, const Color(0xFFEDEDED));
      expect(ctx.da.amber, const Color(0xFF80B4FF));
      expect(ctx.da.accent, const Color(0xFF2F80FF));
      expect(ctx.da.glow, const Color(0xFF0967E8));
      expect(ctx.da.onGlow, const Color(0xFFFFFFFF));
      expect(ShadTheme.of(ctx).brightness, Brightness.dark);
      expect(ShadTheme.of(ctx).colorScheme.background, const Color(0xFF0C0C0C));
      expect(ShadTheme.of(ctx).colorScheme.primary, ctx.da.action);
      expect(
        ShadTheme.of(ctx).primaryButtonTheme.backgroundColor,
        const Color(0xFF0967E8),
      );
      expect(
        ShadTheme.of(ctx).primaryButtonTheme.foregroundColor,
        const Color(0xFFFFFFFF),
      );
    });
  });

  group('Phase 0 Probe: gpt_markdown streaming, SelectionArea & codeBuilder', () {
    testWidgets(
      'streams Chinese text, custom dark-header code block, GFM table, LaTeX, and nested lists inside SelectionArea',
      (tester) async {
        const fullSample = '''
# 温润纸感与知识整理

这是一段包含中文与行内公式 \$E = mc^2\$ 以及行内代码 `DaTokens.light` 的正文说明。

```dart
Future<void> syncDraft(String id) async {
  print('同步草稿: \$id');
}
```

| 模块 | 状态 | 说明 |
| --- | --- | --- |
| 知识库 | 已完成 | 支持正文与目录 |
| 收集箱 | 进行中 | 支持快速分拣 |

\$\$
\\sum_{i=1}^{n} x_i = S_n
\$\$

- 一级列表项：先持久化本地草稿
  - 二级嵌套项：确认后再清理对应草稿
    1. 三级编号项：保留未来版本草稿
''';

        final chunks = <String>[
          fullSample.substring(0, 48),
          fullSample.substring(0, 95), // inside unclosed dart code fence
          fullSample.substring(0, 175), // after code fence closed
          fullSample.substring(0, 260), // mid table & math
          fullSample,
        ];

        final closedFlags = <bool>[];
        String? copiedCode;
        SelectedContent? selectedContent;
        final textNotifier = ValueNotifier<String>(chunks.first);
        final streamingNotifier = ValueNotifier<bool>(true);
        addTearDown(textNotifier.dispose);
        addTearDown(streamingNotifier.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: workspaceTheme(Brightness.light),
            home: Scaffold(
              body: SizedBox(
                width: 720,
                height: 900,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: SelectionArea(
                    onSelectionChanged: (content) {
                      selectedContent = content;
                    },
                    child: ValueListenableBuilder<String>(
                      valueListenable: textNotifier,
                      builder: (context, markdown, _) {
                        return ValueListenableBuilder<bool>(
                          valueListenable: streamingNotifier,
                          builder: (context, streaming, _) {
                            final da = context.da;
                            return GptMarkdown(
                              markdown,
                              isStreaming: streaming,
                              useDollarSignsForLatex: true,
                              style: da.uiTextStyle(fontSize: 15, height: 1.75),
                              codeBuilder: (context, name, code, closed) {
                                closedFlags.add(closed);
                                return Container(
                                  key: const Key('custom_code_block'),
                                  margin: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: da.codeBg,
                                    borderRadius: da.borderRadiusPanel,
                                    border: Border.all(color: da.codeHead),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: <Widget>[
                                      Container(
                                        key: const Key('custom_code_header'),
                                        color: da.codeHead,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 6,
                                        ),
                                        child: Row(
                                          children: <Widget>[
                                            Text(
                                              name.isEmpty ? 'text' : name,
                                              style: da.monoTextStyle(
                                                fontSize: 11.5,
                                                color: da.codeMuted,
                                              ),
                                            ),
                                            const Spacer(),
                                            GestureDetector(
                                              key: const Key('code_copy_btn'),
                                              onTap: () => copiedCode = code,
                                              child: Text(
                                                '复制',
                                                style: da.uiTextStyle(
                                                  fontSize: 11.5,
                                                  color: da.codeMuted,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Text(
                                          code,
                                          style: da.monoTextStyle(
                                            fontSize: 12.5,
                                            height: 1.55,
                                            color: da.codeFg,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Stream chunks progressively.
        for (var i = 1; i < chunks.length; i++) {
          textNotifier.value = chunks[i];
          await tester.pump(const Duration(milliseconds: 50));
        }
        streamingNotifier.value = false;
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        // Verify custom dark-header code block rendered and handled unclosed -> closed.
        expect(find.byKey(const Key('custom_code_block')), findsOneWidget);
        expect(find.byKey(const Key('custom_code_header')), findsOneWidget);
        expect(find.text('dart'), findsOneWidget);
        expect(closedFlags, contains(false));
        expect(closedFlags.last, isTrue);

        // Verify copy action on custom code header works.
        await tester.tap(find.byKey(const Key('code_copy_btn')));
        await tester.pump();
        expect(copiedCode, contains('syncDraft'));

        // Verify GFM table and nested list items rendered cleanly.
        expect(find.textContaining('知识库'), findsWidgets);
        expect(find.textContaining('收集箱'), findsWidgets);
        expect(find.textContaining('一级列表项'), findsWidgets);
        expect(find.textContaining('二级嵌套项'), findsWidgets);
        expect(find.textContaining('三级编号项'), findsWidgets);

        // Verify SelectionArea can select content across blocks via mouse drag.
        final headingRect = tester.getRect(find.textContaining('温润纸感与知识整理'));
        final listRect = tester.getRect(find.textContaining('一级列表项'));
        final gesture = await tester.startGesture(
          Offset(headingRect.left + 4, headingRect.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await gesture.moveTo(Offset(listRect.right - 4, listRect.center.dy));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        expect(selectedContent, isNotNull);
        expect(selectedContent!.plainText, contains('温润纸感'));
        expect(selectedContent!.plainText, contains('syncDraft'));
        expect(selectedContent!.plainText, contains('知识库'));
      },
    );
  });

  group('DaTokens, DaMotion & lib/ui/core widgets', () {
    test('Soft theme keeps reading surfaces opaque and actions legible in both modes', () {
      expect(DaTokens.light.canvas, const Color(0xFFFAFAFA));
      expect(DaTokens.dark.canvas, const Color(0xFF0C0C0C));
      expect(DaTokens.light.surface, const Color(0xFFFFFFFF));
      expect(DaTokens.dark.surface, const Color(0xFF181818));
      expect(DaTokens.light.accent, const Color(0xFF116FF8));
      expect(DaTokens.dark.accent, const Color(0xFF2F80FF));
      for (final tokens in [DaTokens.light, DaTokens.dark]) {
        final fields = workspaceTheme(tokens.brightness).inputDecorationTheme;
        expect(fields.errorStyle?.color, tokens.danger);
        expect(fields.errorBorder?.borderSide.color, tokens.danger);
        expect(fields.focusedErrorBorder?.borderSide.color, tokens.danger);
        expect(tokens.sidebar, tokens.surface);
        expect(tokens.panel, tokens.surface);
        expect(tokens.paper, tokens.readingSurface);
        expect(tokens.readingSurface.a, 1);
        expect(tokens.primary, tokens.ink);
        expect(tokens.warning, isNot(tokens.accent));
        expect(tokens.radiusTrack, 4);
        expect(tokens.radiusRibbon, 8);
        expect(tokens.radiusControl, 10);
        expect(tokens.radiusTile, 12);
        expect(tokens.radiusPanel, 16);
        expect(tokens.radiusHeroPanel, 20);
        expect(tokens.radiusFull, 9999);
        expect(tokens.shadowGlass, isNotEmpty);
        expect(tokens.shadowSegment, isNotEmpty);
        expect(tokens.shadowOverlay, isNotEmpty);
        for (final (fg, bg) in [
          (tokens.ink, tokens.canvas),
          (tokens.ink2, tokens.surface),
          (tokens.ink3, tokens.surface),
          (tokens.onAction, tokens.action),
          (tokens.onAction, tokens.actionHover),
          (tokens.onDanger, tokens.dangerSolid),
          (tokens.accentFg, tokens.accentSoft),
          (tokens.warning, tokens.warningTint),
          (tokens.danger, tokens.dangerTint),
          (tokens.danger, tokens.surface),
          (tokens.success, tokens.successTint),
        ]) {
          final values = [fg.computeLuminance(), bg.computeLuminance()]..sort();
          expect(
            (values.last + .05) / (values.first + .05),
            greaterThanOrEqualTo(4.5),
            reason: '$fg on $bg',
          );
        }
      }

      final mid = DaTokens.light.lerp(DaTokens.dark, 0.5);
      expect(
        mid.canvas,
        Color.lerp(DaTokens.light.canvas, DaTokens.dark.canvas, 0.5),
      );
      expect(
        mid.accent,
        Color.lerp(DaTokens.light.accent, DaTokens.dark.accent, 0.5),
      );
      expect(
        mid.glow,
        Color.lerp(DaTokens.light.glow, DaTokens.dark.glow, 0.5),
      );
      expect(mid.copyWith(radiusHeroPanel: 30).radiusHeroPanel, 30);
    });

    testWidgets(
      'DaMotion, DaStatusPill, DaSkeleton, SettingsGroup, DaKbd, and DaEmptyState respect reduced motion and settle cleanly',
      (tester) async {
        DaMotion.disableContinuousAnimations = true;
        var rowTapped = false;

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              theme: workspaceTheme(Brightness.light),
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Builder(
                    builder: (context) {
                      expect(DaMotion.isReduced(context), isTrue);
                      expect(DaMotion.fadeFastOf(context), Duration.zero);
                      expect(DaMotion.fadeOverlayOf(context), Duration.zero);
                      expect(DaMotion.shouldAnimateAmbient(context), isFalse);
                      expect(DaMotion.popoverEffectsOf(context), isEmpty);

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          SettingsGroup(
                            title: '通用设置',
                            footer: '仅应用于当前设备',
                            children: <Widget>[
                              SettingsRow(
                                title: '快捷键',
                                description: '全局唤起命令面板',
                                trailing: const DaKbd.combo(<String>['⌘', 'K']),
                                onTap: () => rowTapped = true,
                              ),
                              const SettingsRow(
                                title: '运行状态',
                                trailing: DaStatusPill(
                                  label: '运行中',
                                  tone: DaStatusTone.success,
                                  breathing: true,
                                ),
                                expandedChild: Text('展开详情表单'),
                              ),
                            ],
                          ),
                          const DaSkeleton(
                            enabled: true,
                            child: SizedBox(
                              height: 36,
                              child: Text('加载中的文档标题'),
                            ),
                          ),
                          const DaEmptyState(
                            icon: LucideIcons.fileText,
                            title: '暂无文档',
                            description: '点击右上角按钮开始写作',
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );

        // Must settle without timing out because ambient animations are disabled.
        await tester.pumpAndSettle();

        expect(find.text('通用设置'), findsOneWidget);
        expect(find.text('仅应用于当前设备'), findsOneWidget);
        expect(find.text('⌘'), findsOneWidget);
        expect(find.text('K'), findsOneWidget);
        expect(find.text('运行中'), findsOneWidget);
        expect(find.text('展开详情表单'), findsOneWidget);
        expect(find.text('暂无文档'), findsOneWidget);

        await tester.tap(find.text('快捷键'));
        await tester.pump();
        expect(rowTapped, isTrue);
      },
    );

    testWidgets(
      'DaBreathingDot toggles breathing true -> false -> true with ambient animations enabled without ticker errors',
      (tester) async {
        DaMotion.disableContinuousAnimations = false;
        final breathing = ValueNotifier<bool>(true);
        addTearDown(breathing.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: workspaceTheme(Brightness.light),
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: breathing,
                builder: (context, isBreathing, _) {
                  return DaStatusPill(
                    label: isBreathing ? '运行中' : '已完成',
                    tone: DaStatusTone.success,
                    showDot: true,
                    breathing: isBreathing,
                  );
                },
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('运行中'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Stop breathing -> must settle with zero running tickers.
        breathing.value = false;
        await tester.pumpAndSettle();
        expect(find.text('已完成'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Restart breathing -> must NOT throw multiple-tickers assertion.
        breathing.value = true;
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('运行中'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Stop breathing again and verify clean settle + disposal.
        breathing.value = false;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}

import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dontsapp_client/app/login_screen.dart';
import 'package:dontsapp_client/app/responsive_layout.dart';
import 'package:dontsapp_client/app/workspace_navigation.dart';
import 'package:dontsapp_client/app/workspace_shell.dart';
import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/data/session.dart';
import 'package:dontsapp_client/features/agent/rich_blocks/agent_rich_code_block.dart';
import 'package:dontsapp_client/features/captures/capture_detail_pane.dart';
import 'package:dontsapp_client/features/captures/capture_repository.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

class _MemorySessionStore implements SessionStore {
  String? _token;

  @override
  Future<void> delete(String origin) async => _token = null;

  @override
  Future<String?> read(String origin) async => _token;

  @override
  Future<void> write(String origin, String token) async => _token = token;
}

Widget _testApp(Widget home) => buildWorkspaceShadApp(
  themeMode: ThemeMode.light,
  appBuilder: (_) =>
      MaterialApp(theme: workspaceTheme(Brightness.light), home: home),
);

void main() {
  test('DaTokens.dark distinguishes subtle from surface', () {
    expect(DaTokens.dark.subtle, isNot(equals(DaTokens.dark.surface)));
  });

  test('workspaceShadTheme outline hoverBackgroundColor is opaque', () {
    for (final brightness in Brightness.values) {
      final theme = workspaceShadTheme(brightness);
      final hover = theme.outlineButtonTheme.hoverBackgroundColor;
      expect(hover, isNotNull);
      expect(hover!.a, closeTo(1.0, 1e-6), reason: '$brightness');
    }
  });

  testWidgets('LoginScreen shows inline validation error on empty submit', (
    tester,
  ) async {
    final session = SessionController(
      origin: Uri.parse('https://test.invalid'),
      store: _MemorySessionStore(),
      dio: Dio(),
    )..restoring = false;
    addTearDown(session.dispose);

    await tester.pumpWidget(_testApp(LoginScreen(session: session)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('登录'));
    await tester.pump();

    expect(find.text('请输入邮箱和密码'), findsOneWidget);
  });

  testWidgets(
    'WorkspaceNavItem selected state pairs the selected tint with its contrasting foreground',
    (tester) async {
      await tester.pumpWidget(
        _testApp(
          Scaffold(
            body: SizedBox(
              width: 240,
              child: WorkspaceNavItem(
                label: '知识库',
                icon: LucideIcons.bookOpen,
                selected: true,
                onTap: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pillFinder = find.byWidgetPredicate((widget) {
        if (widget is! DaAnimatedSurface) return false;
        final decoration = widget.decoration;
        return decoration is BoxDecoration &&
            decoration.color == DaTokens.light.accentSoft &&
            decoration.border == null;
      });
      expect(pillFinder, findsOneWidget);

      final label = tester.widget<Text>(find.text('知识库'));
      expect(label.style?.color, DaTokens.light.accentFg);
    },
  );

  testWidgets(
    'CaptureDetailPane applies GptMarkdownTheme and localizes backend status',
    (tester) async {
      final titleController = TextEditingController(text: '示例文章');
      final tagController = TextEditingController();
      final entryController = TextEditingController();
      final titleFocus = FocusNode();
      final tagFocus = FocusNode();
      addTearDown(() {
        titleController.dispose();
        tagController.dispose();
        entryController.dispose();
        titleFocus.dispose();
        tagFocus.dispose();
      });

      await tester.pumpWidget(
        _testApp(
          Scaffold(
            body: SizedBox(
              width: 800,
              height: 700,
              child: CaptureDetailPane(
                card: <String, dynamic>{
                  'id': 'cap-1',
                  'captureType': 'link',
                  'displayTitle': '示例文章',
                  'sourceUrl': 'https://example.com/post',
                  'body': '摘录正文',
                  'tags': const <String>[],
                  'entries': const <Map<String, dynamic>>[],
                  'assets': const <Map<String, dynamic>>[],
                  'snapshot': const <String, dynamic>{
                    'status': 'ready',
                    'hasReadableContent': true,
                    'readableMarkdown': '# 标题\n\n正文段落',
                  },
                  'enrichment': const <String, dynamic>{'status': 'pending'},
                },
                busy: false,
                entrySaving: false,
                linkReader: true,
                activeImageId: null,
                titleController: titleController,
                titleFocus: titleFocus,
                titleDirty: false,
                titleProblem: null,
                titleConflict: false,
                titleSaved: false,
                titleSaving: false,
                tagController: tagController,
                tagFocus: tagFocus,
                tagSuggestions: const <CaptureTagSummary>[],
                entryController: entryController,
                loadAsset: (_) async => Uint8List(0),
                onRetryAsset: (_) {},
                onSelectImage: (_) {},
                onToggleLinkReader: (_) {},
                onTitleChanged: () {},
                onCommitTitle: () {},
                onCancelTitleEdit: () {},
                onSaveTitle: () {},
                onReadLatestTitle: () {},
                onOpenLink: (_) {},
                onOpenAgent: () {},
                onPromote: () {},
                onCardAction: (_) {},
                onRefreshSnapshot: () {},
                onReEnrich: () {},
                onAddTag: (_) {},
                onRemoveTag: (_) {},
                onAddEntry: () {},
                onEditEntry: (_) {},
                onDeleteEntry: (_) {},
                onCopyCodeBlock: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(GptMarkdownTheme), findsOneWidget);
      expect(find.byType(GptMarkdown), findsWidgets);
      expect(find.text('网页快照：已就绪'), findsOneWidget);
      expect(find.text('AI 摘要：处理中'), findsOneWidget);
    },
  );

  test('workspaceShadTheme and workspaceTheme enforce Soft primary CTA and white-on-danger contrast', () {
    for (final brightness in Brightness.values) {
      final da = DaTokens.forBrightness(brightness);
      final shad = workspaceShadTheme(brightness);
      final mat = workspaceTheme(brightness);

      expect(shad.primaryButtonTheme.backgroundColor, da.glow);
      expect(shad.primaryButtonTheme.foregroundColor, da.onAction);
      expect(shad.colorScheme.primary, da.action);
      expect(shad.colorScheme.primaryForeground, da.onAction);
      expect(shad.checkboxTheme.color, da.action);
      expect(shad.checkboxTheme.uncheckedColor, da.surface);
      expect(shad.colorScheme.destructive, da.dangerSolid);
      expect(shad.colorScheme.destructiveForeground, const Color(0xFFFFFFFF));
      expect(shad.textTheme.h1Large.fontFamily, DaTokens.defaultFontUi);

      expect(mat.colorScheme.error, da.dangerSolid);
      expect(mat.colorScheme.onError, const Color(0xFFFFFFFF));
      expect(
        mat.filledButtonTheme.style?.backgroundColor?.resolve(const {}),
        da.glow,
      );
      expect(
        mat.filledButtonTheme.style?.foregroundColor?.resolve(const {}),
        da.onAction,
      );
    }
  });

  testWidgets(
    'Soft primitives render a canvas, WebView-safe reading surfaces without BackdropFilter, figures, list rows, and floating mobile bar',
    (tester) async {
      var trailingTapped = false;
      await tester.pumpWidget(
        _testApp(
          DaAtmosphereScaffold(
            variant: DaAtmosphereVariant.scenic,
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const DaFigure(
                    size: DaFigureSize.hero,
                    value: '14',
                    unit: '天',
                  ),
                  const SizedBox(height: 12),
                  const DaGlassPanel.reading(
                    key: ValueKey('reading-panel'),
                    child: Text('静谧实感阅读面'),
                  ),
                  const SizedBox(height: 12),
                  const DaStatTile(
                    label: '活跃天数',
                    value: '25',
                    unit: '天',
                    note: '近 30 天',
                  ),
                  const SizedBox(height: 12),
                  const DaSingleRowPanel(
                    icon: LucideIcons.sparkles,
                    title: 'Agent 整理助手',
                    subtitle: '3 条新收集可自动归类',
                  ),
                  const SizedBox(height: 12),
                  DaListPanel(
                    title: '最近文档',
                    children: <Widget>[
                      DaListRow(
                        icon: LucideIcons.fileText,
                        title: 'Native 设计语言',
                        subtitle: '编辑中 · 刚刚',
                        trailingText: '1,840 字',
                        isCurrent: true,
                        showChevron: true,
                        onTap: () {},
                      ),
                      const DaListRow(
                        icon: LucideIcons.fileText,
                        title: '离线草稿契约',
                        trailingText: '昨天',
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const DaStamps(
                    items: <DaStampItem>[
                      DaStampItem(label: '本周字数', value: '6,420'),
                      DaStampItem(label: '活跃文档', value: '8 篇'),
                      DaStampItem(label: '待整理', value: '3 条'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  WorkspaceMobileBottomNav(
                    currentPath: '/captures',
                    captureCount: 3,
                    onSelect: (_) {},
                    onSearch: () {},
                    trailingAction: WorkspaceMobileTrailingAction(
                      key: const ValueKey('custom-glow-circle'),
                      icon: LucideIcons.plus,
                      tooltip: '随手记',
                      glow: true,
                      onPressed: () => trailingTapped = true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Reading panel NEVER places BackdropFilter over WebView hosts.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('reading-panel')),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
      expect(find.byType(DaAtmosphereBackdrop), findsOneWidget);
      expect(find.text('最近文档'), findsOneWidget);
      expect(find.text('6,420'), findsOneWidget);

      final customGlow = find.byKey(const ValueKey('custom-glow-circle'));
      await tester.ensureVisible(customGlow);
      await tester.pumpAndSettle();
      await tester.tap(customGlow);
      await tester.pump();
      expect(trailingTapped, isTrue);

      // High contrast must also keep overlays free of blur.
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(highContrast: true),
          child: _testApp(
            const Scaffold(
              body: DaGlassPanel(
                key: ValueKey('hc-glass-panel'),
                child: Text('高对比实色回退'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('hc-glass-panel')),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
    },
  );

  test(
    'workspaceTheme and workspaceShadTheme unify all Soft overlay surfaces',
    () {
      for (final brightness in Brightness.values) {
        final da = DaTokens.forBrightness(brightness);
        final mat = workspaceTheme(brightness);
        final shad = workspaceShadTheme(brightness);

        // Select & Option themes
        expect(shad.selectTheme.decoration?.color, da.glassSolid);
        expect(
          shad.selectTheme.decoration?.border?.radius,
          da.borderRadiusControl,
        );
        expect(shad.optionTheme.radius, da.borderRadiusRibbon);
        expect(shad.optionTheme.hoveredBackgroundColor, da.well);
        expect(shad.optionTheme.selectedIconColor, da.amber);

        // Keep the off track visible on a neutral settings row.
        expect(shad.switchTheme.uncheckedTrackColor, da.control);
        expect(mat.switchTheme.trackColor?.resolve({}), da.control);
        expect(shad.switchTheme.checkedTrackColor, da.action);
        expect(
          mat.switchTheme.trackColor?.resolve({WidgetState.selected}),
          da.action,
        );

        // Opaque popovers and menus remain distinct from dark reading panes.
        expect(da.glassChrome.a, 1);
        expect(shad.colorScheme.popover, da.glassChrome);
        expect(
          mat.menuButtonTheme.style?.visualDensity,
          VisualDensity.standard,
        );
        expect(shad.popoverTheme.decoration?.color, da.glassChrome);
        expect(
          shad.popoverTheme.decoration?.border?.radius,
          da.borderRadiusPanel,
        );
        expect(shad.contextMenuTheme.selectedBackgroundColor, da.well);
        expect(shad.contextMenuTheme.decoration?.color, da.glassChrome);
        expect(mat.popupMenuTheme.color, da.glassChrome);
        final popupShape = mat.popupMenuTheme.shape as RoundedRectangleBorder;
        expect(popupShape.borderRadius, da.borderRadiusTile);
        final menuBg = mat.menuTheme.style?.backgroundColor?.resolve(
          const <WidgetState>{},
        );
        expect(menuBg, da.glassChrome);

        // Tooltips (Material + Shad both capsule)
        final tooltipDec = mat.tooltipTheme.decoration as BoxDecoration;
        expect(tooltipDec.color, da.floatBg);
        expect(tooltipDec.borderRadius, da.borderRadiusRibbon);
        expect(shad.tooltipTheme.decoration?.color, da.floatBg);
        expect(
          shad.tooltipTheme.decoration?.border?.radius,
          da.borderRadiusRibbon,
        );

        // Toasts & SnackBar (floating capsule)
        expect(mat.snackBarTheme.behavior, SnackBarBehavior.floating);
        expect(mat.snackBarTheme.backgroundColor, da.readingSurfaceSolid);
        final snackShape = mat.snackBarTheme.shape as RoundedRectangleBorder;
        expect(snackShape.borderRadius, da.borderRadiusTile);
        expect(shad.primaryToastTheme.radius, da.borderRadiusTile);
        expect(shad.destructiveToastTheme.radius, da.borderRadiusTile);

        // Dialogs, BottomSheets, Date/Time Pickers (28px readingSurfaceSolid)
        expect(mat.dialogTheme.backgroundColor, da.readingSurfaceSolid);
        expect(mat.dialogTheme.barrierColor, da.scrim);
        expect(shad.primaryDialogTheme.removeBorderRadiusWhenTiny, isFalse);
        expect(shad.alertDialogTheme.removeBorderRadiusWhenTiny, isFalse);
        expect(
          mat.bottomSheetTheme.modalBackgroundColor,
          da.readingSurfaceSolid,
        );
        expect(mat.bottomSheetTheme.modalBarrierColor, da.scrim);
        expect(mat.bottomSheetTheme.dragHandleColor, da.ink3);
        expect(mat.bottomSheetTheme.dragHandleSize, const Size(36, 5));
        expect(mat.datePickerTheme.backgroundColor, da.readingSurfaceSolid);
        expect(
          mat.datePickerTheme.dayBackgroundColor?.resolve(const <WidgetState>{
            WidgetState.selected,
          }),
          da.glow,
        );
        expect(
          mat.datePickerTheme.dayForegroundColor?.resolve(const <WidgetState>{
            WidgetState.selected,
          }),
          da.onGlow,
        );
        expect(mat.timePickerTheme.backgroundColor, da.readingSurfaceSolid);
        expect(mat.timePickerTheme.dialHandColor, da.glow);
      }
    },
  );

  testWidgets('touch sizes cover the whole menu row, trigger and icon action', (
    tester,
  ) async {
    String? selected;
    await tester.pumpWidget(
      WorkspaceDeviceScope(
        isMobile: true,
        child: _testApp(
          Scaffold(
            body: Column(
              children: [
                DaIconButton(
                  icon: LucideIcons.plus,
                  tooltip: '添加',
                  onPressed: () {},
                ),
                DaSelect<String>(
                  value: 'inbox',
                  options: const [
                    DaSelectOption(value: 'profile', label: '个人资料'),
                    DaSelectOption(value: 'inbox', label: '收集箱'),
                    DaSelectOption(value: 'reading', label: '订阅'),
                    DaSelectOption(value: 'service', label: '模型服务'),
                    DaSelectOption(value: 'data', label: '数据管理'),
                    DaSelectOption(value: 'auth', label: '连接与授权'),
                    DaSelectOption(value: 'sessions', label: '设备与会话'),
                    DaSelectOption(value: 'trash', label: '回收站'),
                  ],
                  onChanged: (next) => selected = next,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final trigger = find.byType(DaSelect<String>);
    expect(tester.getSize(find.byType(DaIconButton)), const Size.square(44));
    expect(tester.getSize(trigger).height, greaterThanOrEqualTo(44));
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    for (final label in ['个人资料', '回收站']) {
      final option = find.widgetWithText(ShadOption<String>, label);
      expect(option.hitTestable(at: const Alignment(0, -0.8)), findsOneWidget);
      expect(option.hitTestable(at: const Alignment(0, 0.8)), findsOneWidget);
    }
    final row = find.widgetWithText(ShadOption<String>, '订阅');
    expect(tester.getSize(row).height, greaterThanOrEqualTo(44));
    await tester.tapAt(tester.getTopLeft(row) + const Offset(10, 4));
    await tester.pumpAndSettle();
    expect(selected, 'reading');
  });

  testWidgets(
    'DaSelect, showDaToast, and showDaBottomSheet work cleanly end-to-end',
    (tester) async {
      String? selected = 'a';
      var actionFired = false;

      await tester.pumpWidget(
        buildWorkspaceShadApp(
          themeMode: ThemeMode.light,
          appBuilder: (_) => MaterialApp(
            theme: workspaceTheme(Brightness.light),
            builder: (context, child) => ShadAppBuilder(child: child),
            home: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      SizedBox(
                        width: 240,
                        child: DaSelect<String>(
                          key: const ValueKey('test-da-select'),
                          label: '协议',
                          value: selected,
                          options: const <DaSelectOption<String>>[
                            DaSelectOption<String>(
                              value: 'a',
                              label: 'OpenAI Responses',
                            ),
                            DaSelectOption<String>(
                              value: 'b',
                              label: 'Google Gemini',
                            ),
                          ],
                          onChanged: (next) => setState(() => selected = next),
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () => showDaToast(
                          context,
                          '已更新配置',
                          tone: DaStatusTone.success,
                          actionLabel: '撤销',
                          onAction: () => actionFired = true,
                        ),
                        child: const Text('触发提示'),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () => showDaBottomSheet<void>(
                          context: context,
                          builder: (_) => const Padding(
                            padding: EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                DaSheetGrabber(),
                                Text('Native 底部抽屉'),
                              ],
                            ),
                          ),
                        ),
                        child: const Text('打开抽屉'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // DaSelect opens and updates value without BackdropFilter.
      await tester.tap(find.byKey(const ValueKey('test-da-select')));
      await tester.pumpAndSettle();
      expect(find.text('Google Gemini'), findsOneWidget);
      await tester.tap(find.text('Google Gemini').last);
      await tester.pumpAndSettle();
      expect(selected, 'b');

      // showDaToast renders inside ShadToaster with primary action.
      await tester.tap(find.text('触发提示'));
      await tester.pumpAndSettle();
      expect(find.text('已更新配置'), findsOneWidget);
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(actionFired, isTrue);

      // showDaBottomSheet renders grabber + content.
      await tester.tap(find.text('打开抽屉'));
      await tester.pumpAndSettle();
      expect(find.byType(DaSheetGrabber), findsOneWidget);
      expect(find.text('Native 底部抽屉'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AgentRichCodeBlock and daGptMarkdownTheme adapt surface and syntax colors between Light and Dark',
    (tester) async {
      for (final brightness in Brightness.values) {
        final da = DaTokens.forBrightness(brightness);
        final mdTheme = daGptMarkdownTheme(da);
        expect(mdTheme.inlineCode.backgroundColor, da.well);
        expect(mdTheme.inlineCode.color, da.accentFg);
        expect(mdTheme.styleSheet.codeBlock?.backgroundColor, da.codeBg);
        expect(mdTheme.styleSheet.codeBlock?.textColor, da.codeFg);
        expect(mdTheme.styleSheet.codeBlock?.borderColor, da.hairline);

        final syntaxTheme = nativeCodeSyntaxTheme(da);
        expect(syntaxTheme.dark, brightness == Brightness.dark);
        expect(syntaxTheme.root.color, da.codeFg.toARGB32());
        expect(syntaxTheme.root.background, da.codeBg.toARGB32());

        final mode = brightness == Brightness.dark
            ? ThemeMode.dark
            : ThemeMode.light;
        await tester.pumpWidget(
          buildWorkspaceShadApp(
            themeMode: mode,
            appBuilder: (_) => MaterialApp(
              theme: workspaceTheme(brightness),
              home: const Scaffold(
                body: Padding(
                  padding: EdgeInsets.all(16),
                  child: AgentRichCodeBlock(
                    language: 'typescript',
                    code: 'const count = 42;\nconst label = "Native";',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final codeSurfaceFinder = find.byWidgetPredicate((widget) {
          if (widget is! Container) return false;
          final decoration = widget.decoration;
          return decoration is BoxDecoration &&
              decoration.color == da.codeBg &&
              decoration.borderRadius == da.borderRadiusTile;
        });
        expect(
          codeSurfaceFinder,
          findsOneWidget,
          reason: '$brightness surface',
        );

        final codeHeaderFinder = find.byWidgetPredicate((widget) {
          if (widget is! Container) return false;
          final decoration = widget.decoration;
          return decoration is BoxDecoration && decoration.color == da.codeHead;
        });
        expect(codeHeaderFinder, findsOneWidget, reason: '$brightness header');

        final richText = tester.widget<SelectableText>(
          find.byType(SelectableText),
        );
        final rootSpan = richText.textSpan;
        expect(rootSpan, isNotNull, reason: '$brightness highlighted span');
        final childColors = rootSpan!.children
            ?.whereType<TextSpan>()
            .map((span) => span.style?.color)
            .whereType<Color>()
            .toSet();
        expect(childColors, contains(da.codeKeyword), reason: '$brightness kw');
        expect(childColors, contains(da.codeString), reason: '$brightness str');
        expect(childColors, contains(da.codeNumber), reason: '$brightness num');
      }
    },
  );
}

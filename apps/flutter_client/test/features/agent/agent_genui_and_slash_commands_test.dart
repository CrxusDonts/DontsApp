import 'dart:ui' show PointerDeviceKind;

// Shares Flutter Material primitives with workspace test harnesses.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OffsetLayer, RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/features/agent/agent_answer_actions.dart';
import 'package:dontsapp_client/features/agent/agent_answer_copy.dart';
import 'package:dontsapp_client/features/agent/agent_composer_submission.dart';
import 'package:dontsapp_client/features/agent/agent_composer_toolbar.dart';
import 'package:dontsapp_client/features/agent/agent_controller.dart';
import 'package:dontsapp_client/features/agent/agent_conversation_draft.dart';
import 'package:dontsapp_client/features/agent/agent_input_uploads.dart';
import 'package:dontsapp_client/features/agent/agent_slash_commands.dart';
import 'package:dontsapp_client/features/agent/agent_thread_entries.dart';
import 'package:dontsapp_client/features/agent/agent_ui_kit.dart';
import 'package:dontsapp_client/features/agent/rich_blocks/rich_blocks.dart';
import 'package:dontsapp_client/platform/html_runtime_preview.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

import '../../support/agent_interactive_fixture.dart';

/// Sample the painted popup, including the Material ink behind the row.
Future<void> _checkVisualizeHover(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  final rows = find.byType(PopupMenuItem<String>);
  final timeline = tester.getRect(
    find.widgetWithText(PopupMenuItem<String>, '时间线'),
  );
  final metrics = tester.getRect(
    find.widgetWithText(PopupMenuItem<String>, '指标卡'),
  );
  final bounds = timeline.expandToInclude(metrics);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.ancestor(of: rows.first, matching: find.byType(RepaintBoundary)).last,
  );

  const inset = Offset(5, 0);
  for (final (point, row, idle) in [
    (tester.getCenter(find.text('时间线')), timeline, metrics),
    (timeline.centerRight - inset, timeline, metrics),
    (metrics.centerRight - inset, metrics, timeline),
  ]) {
    await mouse.moveTo(point);
    await tester.pumpAndSettle();
    final pixels = await tester.runAsync(() async {
      final image = await (boundary.debugLayer! as OffsetLayer).toImage(
        bounds.shift(-boundary.localToGlobal(Offset.zero)),
      );
      try {
        return await image.toByteData();
      } finally {
        image.dispose();
      }
    });
    int pixel(Offset position) {
      final offset = position - bounds.topLeft;
      return pixels!.getUint32(
        (offset.dy.floor() * bounds.width.ceil() + offset.dx.floor()) * 4,
      );
    }

    final background = pixel(idle.centerLeft + inset);
    final highlight = pixel(row.centerLeft + inset);
    expect(highlight, isNot(background));
    expect(pixel(row.centerRight - inset), highlight, reason: '悬停底色应铺满整行');
    expect(
      pixel(row.topLeft + const Offset(1, 1)),
      background,
      reason: '圆角外不应叠加矩形悬停底色',
    );
  }
}

Widget _wrapWithTheme(
  Widget child, {
  Brightness brightness = Brightness.light,
}) {
  final mode = brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light;
  return buildWorkspaceShadApp(
    themeMode: mode,
    appBuilder: (_) => MaterialApp(
      theme: workspaceTheme(brightness),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  group('buildThemedWidgetHtml', () {
    test('wraps HTML fragments with light & dark semantic --da-* CSS vars', () {
      final lightVars = daWidgetCssVars(DaTokens.light);
      final lightHtml = buildThemedWidgetHtml(
        '<div id="demo">Hello</div><script>console.log(1)</script>',
        isDark: false,
        cssVars: lightVars,
      );

      expect(lightHtml, startsWith('<!doctype html>'));
      expect(lightHtml, contains('<html data-theme="light">'));
      expect(lightHtml, contains('<style data-dontsapp-theme>'));
      expect(lightHtml, contains('color-scheme: light;'));
      expect(lightHtml, contains('background: transparent;'));
      expect(lightHtml, contains('<div id="demo">Hello</div>'));
      for (final token in const <String>[
        '--da-bg',
        '--da-surface',
        '--da-border',
        '--da-fg',
        '--da-muted',
        '--da-accent',
        '--da-accent-fg',
        '--da-success',
        '--da-warning',
        '--da-danger',
        '--da-font-sans',
        '--da-font-mono',
      ]) {
        expect(lightHtml, contains('$token: ${lightVars[token]};'));
      }

      final darkVars = daWidgetCssVars(DaTokens.dark);
      final darkHtml = buildThemedWidgetHtml(
        '<p>Dark widget</p>',
        isDark: true,
        cssVars: darkVars,
      );
      expect(darkHtml, contains('<html data-theme="dark">'));
      expect(darkHtml, contains('color-scheme: dark;'));
      expect(darkHtml, contains('--da-fg: ${darkVars['--da-fg']};'));
      expect(darkVars['--da-bg'], isNot(lightVars['--da-bg']));
    });

    test('preserves full HTML documents and injects theme style into <head>', () {
      const fullDoc =
          '<!DOCTYPE html><html lang="zh-CN"><head><title>Sim</title></head>'
          '<body><canvas id="c"></canvas></body></html>';
      final result = buildThemedWidgetHtml(
        fullDoc,
        isDark: true,
        cssVars: daWidgetCssVars(DaTokens.dark),
      );

      expect(result, contains('<!DOCTYPE html>'));
      expect(result, contains('<html lang="zh-CN" data-theme="dark">'));
      expect(result, contains('<title>Sim</title>'));
      expect(result, contains('<style data-dontsapp-theme>'));
      expect(result, contains('<canvas id="c"></canvas>'));
      // Must not double-wrap in a second <body>.
      expect(RegExp(r'<body\b').allMatches(result), hasLength(1));

      // Preserves existing data-theme attribute without duplication.
      const withTheme =
          '<!doctype html><html data-theme="custom"><head></head><body>ok</body></html>';
      final preserved = buildThemedWidgetHtml(
        withTheme,
        isDark: false,
        cssVars: daWidgetCssVars(DaTokens.light),
      );
      expect(RegExp(r'data-theme=').allMatches(preserved), hasLength(2));
    });
  });

  group('AgentInlineWidgetBlock', () {
    testWidgets('交互内容在生成完成后才进入隔离预览，源码保持原样', (tester) async {
      const html = '<input type="range" style="color:var(--da-fg)">';
      const data = '拖动滑块。\n\n```dontsapp-widget\n$html\n```';
      for (final streaming in [true, false]) {
        await tester.pumpWidget(
          _wrapWithTheme(
            AgentMarkdownView(data: data, isStreaming: streaming),
            brightness: Brightness.dark,
          ),
        );
        await tester.pump();
        if (streaming) {
          expect(find.byType(HtmlRuntimePreview), findsNothing);
          expect(find.text('正在生成自定义演示…'), findsOneWidget);
        }
      }
      final preview = tester.widget<HtmlRuntimePreview>(
        find.byType(HtmlRuntimePreview),
      );
      expect(preview.externalResources, isFalse);
      expect(preview.html, contains('data-theme="dark"'));
      expect(preview.html, contains(html));
      await tester.tap(find.text('源码'));
      await tester.pump();
      expect(find.textContaining(html), findsOneWidget);
    });

    testWidgets('旧标记和普通 HTML 都保持为代码', (tester) async {
      const data = '''
```dontskb-widget
<button>Example</button>
```

```html
<input type="range">
```
''';
      await tester.pumpWidget(
        _wrapWithTheme(const AgentMarkdownView(data: data)),
      );
      await tester.pump();
      expect(find.textContaining('Example'), findsOneWidget);
      expect(find.byType(HtmlRuntimePreview), findsNothing);
    });

    testWidgets(
      'streaming state shows placeholder without mounting HtmlRuntimePreview and toggles source cleanly',
      (tester) async {
        DaMotion.disableContinuousAnimations = true;
        addTearDown(() => DaMotion.disableContinuousAnimations = false);

        String? copiedText;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map)['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        const source =
            '<input type="range" min="0" max="100" value="42"><div>演示</div>';

        await tester.pumpWidget(
          _wrapWithTheme(
            const AgentRichCodeBlock(
              language: 'dontsapp-widget',
              code: source,
              closed: false,
              streaming: true,
            ),
          ),
        );
        await tester.pump();

        expect(find.text('自定义演示'), findsOneWidget);
        expect(find.text('正在生成自定义演示…'), findsOneWidget);
        expect(find.byType(HtmlRuntimePreview), findsNothing);
        expect(find.text('全屏'), findsNothing);

        // Toggle to source view during streaming.
        await tester.tap(find.text('源码'));
        await tester.pump();
        expect(find.textContaining('type="range"'), findsOneWidget);
        expect(find.text('预览'), findsOneWidget);

        // Copy raw source from its own view.
        await tester.tap(find.text('复制'));
        await tester.pump();
        expect(copiedText, source);
        expect(find.text('已复制'), findsOneWidget);

        await tester.tap(find.text('预览'));
        await tester.pump();
        expect(find.text('正在生成自定义演示…'), findsOneWidget);
        expect(find.text('已复制'), findsNothing);

        // Flush copied reset timer cleanly.
        await tester.pump(const Duration(seconds: 3));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'completed state mounts HtmlRuntimePreview with autoHeight and responsive maxHeight and exposes fullscreen button',
      (tester) async {
        DaMotion.disableContinuousAnimations = true;
        addTearDown(() => DaMotion.disableContinuousAnimations = false);

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 800);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          _wrapWithTheme(
            const AgentInlineWidgetBlock(
              code: '<button>Run</button>',
              isStreaming: false,
            ),
            brightness: Brightness.dark,
          ),
        );
        await tester.pump();

        final previewFinder = find.byType(HtmlRuntimePreview);
        expect(previewFinder, findsOneWidget);
        final preview = tester.widget<HtmlRuntimePreview>(previewFinder);
        expect(preview.externalResources, isFalse);
        expect(preview.autoHeight, isTrue);
        expect(preview.height, 320);
        expect(preview.minHeight, 140);
        expect(preview.maxHeight, 760);
        expect(preview.html, contains('data-theme="dark"'));
        expect(preview.html, contains('<button>Run</button>'));
        expect(find.text('全屏'), findsOneWidget);

        // Mobile viewport (< 640px) tightens responsive ceiling to 450px.
        tester.view.physicalSize = const Size(390, 844);
        await tester.pump();
        final mobilePreview = tester.widget<HtmlRuntimePreview>(previewFinder);
        expect(mobilePreview.maxHeight, 450);

        // Switching to source unmounts WebView and displays raw HTML.
        await tester.tap(find.text('源码'));
        await tester.pump();
        expect(find.byType(HtmlRuntimePreview), findsNothing);
        expect(find.text('<button>Run</button>'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('HtmlRuntimePreview autoHeight', () {
    testWidgets(
      'passes autoHeight param, updates and clamps measured height, ignores jitter, and resets on HTML change',
      (tester) async {
        DaMotion.disableContinuousAnimations = true;
        addTearDown(() => DaMotion.disableContinuousAnimations = false);

        final createdParams = <Map<dynamic, dynamic>>[];
        final createdIds = <int>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
          call,
        ) async {
          if (call.method == 'create') {
            final args = call.arguments as Map;
            expect(args['viewType'], 'dontsapp/html-preview');
            final id = args['id'] as int;
            final params = const StandardMessageCodec().decodeMessage(
              ByteData.sublistView(args['params'] as Uint8List),
            ) as Map;
            createdIds.add(id);
            createdParams.add(params);
          }
          return null;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(
            SystemChannels.platform_views,
            null,
          ),
        );

        Future<void> emitChannelEvent(
          String method,
          Map<String, Object?> args,
        ) async {
          await messenger.handlePlatformMessage(
            'dontsapp/html-preview-events',
            const StandardMethodCodec().encodeMethodCall(
              MethodCall(method, args),
            ),
            (_) {},
          );
        }

        double currentPreviewHeight() {
          final box = tester.widget<SizedBox>(
            find
                .descendant(
                  of: find.byType(HtmlRuntimePreview),
                  matching: find.byType(SizedBox),
                )
                .first,
          );
          return box.height!;
        }

        await tester.pumpWidget(
          _wrapWithTheme(
            const HtmlRuntimePreview(
              html: '<p>Widget 1</p>',
              autoHeight: true,
              height: 320,
              minHeight: 140,
              maxHeight: 450,
            ),
          ),
        );
        await tester.pump();

        expect(createdParams, hasLength(1));
        expect(createdParams.single['autoHeight'], isTrue);
        expect(currentPreviewHeight(), 320);

        final firstId = createdIds.single;
        await emitChannelEvent('status', {
          'viewId': firstId,
          'status': 'ready',
          'externalOriginCount': 0,
        });
        await emitChannelEvent('height', {'viewId': firstId, 'height': 260});
        await tester.pump();
        expect(currentPreviewHeight(), 260);

        // Tiny <= 2px jitter is ignored.
        await emitChannelEvent('height', {'viewId': firstId, 'height': 262});
        await tester.pump();
        expect(currentPreviewHeight(), 260);

        // Values below minHeight clamp to minHeight.
        await emitChannelEvent('height', {'viewId': firstId, 'height': 80});
        await tester.pump();
        expect(currentPreviewHeight(), 140);

        // Values above maxHeight clamp to maxHeight.
        await emitChannelEvent('height', {'viewId': firstId, 'height': 980});
        await tester.pump();
        expect(currentPreviewHeight(), 450);

        // Changing HTML resets measured height back to initial height.
        await tester.pumpWidget(
          _wrapWithTheme(
            const HtmlRuntimePreview(
              html: '<p>Widget 2</p>',
              autoHeight: true,
              height: 320,
              minHeight: 140,
              maxHeight: 450,
            ),
          ),
        );
        await tester.pump();
        expect(createdIds, hasLength(2));
        expect(currentPreviewHeight(), 320);

        // Stale height event from the previous viewId is ignored.
        await emitChannelEvent('height', {'viewId': firstId, 'height': 400});
        await tester.pump();
        expect(currentPreviewHeight(), 320);

        // Default autoHeight=false does not pass autoHeight and ignores height events.
        await tester.pumpWidget(
          _wrapWithTheme(
            const HtmlRuntimePreview(html: '<p>Fixed</p>', height: 300),
          ),
        );
        await tester.pump();
        expect(createdParams.last.containsKey('autoHeight'), isFalse);
        await emitChannelEvent('height', {
          'viewId': createdIds.last,
          'height': 500,
        });
        await tester.pump();
        expect(currentPreviewHeight(), 300);

        // Flush any remaining loading timeout timer cleanly.
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Visual slash commands & /compact parity', () {
    test(
      '/compact stays completely unchanged and isolated from visual parser',
      () {
        final compact = parseAgentSlashCommand('/compact 保留重点');
        expect(compact, isNotNull);
        expect(compact!.kind, 'compact');
        expect(compact.instruction, '保留重点');
        expect(parseAgentVisualSlashCommand('/compact 保留重点'), isNull);
        expect(parseAgentVisualSlashCommand('/compact'), isNull);
      },
    );

    test('parses all 8 visual commands in Chinese, English, and aliases', () {
      const cases =
          <(String id, String zh, String en, String alias, String blockTag)>[
            ('visual', '/图解', '/visual', '/画图', '可视化'),
            ('mindmap', '/脑图', '/mindmap', '/思维导图', 'dontsapp-mindmap'),
            ('chart', '/图表', '/chart', '/数据图', 'dontsapp-chart'),
            ('metrics', '/指标', '/metrics', '/kpi', 'dontsapp-metrics'),
            ('timeline', '/时间线', '/timeline', '/roadmap', 'dontsapp-timeline'),
            ('tabs', '/对比', '/tabs', '/compare', 'dontsapp-tabs'),
            ('mermaid', '/流程图', '/mermaid', '/架构图', 'mermaid'),
            ('widget', '/交互', '/widget', '/html', '交互演示'),
          ];

      for (final (id, zh, en, alias, blockTag) in cases) {
        final zhWithArg = parseAgentVisualSlashCommand('$zh 分布式缓存架构');
        expect(zhWithArg, isNotNull, reason: zh);
        expect(zhWithArg!.command.id, id);
        expect(zhWithArg.argument, '分布式缓存架构');
        expect(zhWithArg.expandedPrompt, contains('分布式缓存架构'));
        expect(zhWithArg.expandedPrompt, contains(blockTag));

        final enWithArg = parseAgentVisualSlashCommand(
          '${en.toUpperCase()}  分布式缓存架构 ',
        );
        expect(enWithArg, isNotNull, reason: en);
        expect(enWithArg!.command.id, id);
        expect(enWithArg.expandedPrompt, zhWithArg.expandedPrompt);

        final aliasEmpty = parseAgentVisualSlashCommand('  $alias  ');
        expect(aliasEmpty, isNotNull, reason: alias);
        expect(aliasEmpty!.command.id, id);
        expect(aliasEmpty.argument, isEmpty);
        expect(aliasEmpty.expandedPrompt, contains('上一轮回答'));
        expect(aliasEmpty.expandedPrompt, contains(blockTag));
      }

      // Non-commands and skill names with hyphens must NOT falsely match.
      expect(parseAgentVisualSlashCommand('/mindmap-skill 主题'), isNull);
      expect(parseAgentVisualSlashCommand('请帮我用 /脑图 整理'), isNull);
      expect(parseAgentVisualSlashCommand('普通提问'), isNull);
      expect(parseAgentVisualSlashCommand('/unknown 123'), isNull);
    });

    test('matchAgentSlashCommands searches title, English token, aliases, and description', () {
      expect(matchAgentSlashCommands('脑图').first.id, 'mindmap');
      expect(matchAgentSlashCommands('naotu').first.id, 'mindmap');
      expect(matchAgentSlashCommands('kpi').first.id, 'metrics');
      expect(matchAgentSlashCommands('roadmap').first.id, 'timeline');
      expect(matchAgentSlashCommands('滑块').first.id, 'widget');
      expect(matchAgentSlashCommands('柱状').first.id, 'chart');
      expect(matchAgentSlashCommands('时序图').first.id, 'mermaid');
      expect(matchAgentSlashCommands('多标签页').first.id, 'tabs');
      expect(matchAgentSlashCommands('画图').first.id, 'visual');
    });

    testWidgets(
      'composer command bar shows quiet banner for visual slash commands',
      (tester) async {
        await tester.pumpWidget(
          _wrapWithTheme(
            const AgentComposerCompactCommandBar(
              text: '/脑图 ',
              canCompact: true,
              compacting: false,
              compactDisabledReason: null,
            ),
          ),
        );
        expect(
          find.byKey(const ValueKey('agent-visual-command-bar')),
          findsOneWidget,
        );
        expect(find.text('思维导图模式 · 输入主题或直接发送整理上一轮回答'), findsOneWidget);

        await tester.pumpWidget(
          _wrapWithTheme(
            const AgentComposerCompactCommandBar(
              text: '/mindmap 知识图谱设计',
              canCompact: true,
              compacting: false,
              compactDisabledReason: null,
            ),
          ),
        );
        expect(find.text('思维导图模式 · Enter 发送生成'), findsOneWidget);
      },
    );
  });

  group('Completed answer 转为图解 micro-action', () {
    testWidgets(
      'renders 转为图解 menu beside copy on desktop and sends selected preset prompt',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 800);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final api = ApiClient(origin: Uri.parse('http://localhost'));
        final controller = AgentController(api);
        final draft = AgentConversationDraft(accountScoped: false, owner: null);
        final uploads = AgentInputUploads(
          upload: ({
            required filename,
            required mimeType,
            required bytes,
            required operationId,
          }) async => <String, dynamic>{},
        );
        final submission = AgentComposerSubmission(
          controller: controller,
          draft: draft,
          uploads: uploads,
          onNotice: (_) {},
          onReadyForInput: () {},
        );
        final actions = AgentAnswerActions(api, submission);
        addTearDown(() {
          actions.dispose();
          submission.dispose();
          uploads.dispose();
          draft.dispose();
          controller.dispose();
        });

        String? sentPrompt;
        final task = <String, dynamic>{
          'id': 'task-viz-1',
          'status': 'completed',
          'answer': interactiveAnswerFixture(),
        };

        await tester.pumpWidget(
          _wrapWithTheme(
            Builder(
              builder: (context) =>
                  actions.build(
                    context,
                    task,
                    messageMenu: buildAgentThreadMessageMenu(
                      context,
                      anchor: (
                        kind: 'task_answer',
                        id: 'task-viz-1',
                        goalRevision: 1,
                      ),
                      onFork: (_) {},
                      forkEnabled: true,
                    ),
                    onQuickSend: (prompt, {materials}) => sentPrompt = prompt,
                  ) ??
                  const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final actionBar = find.byKey(
          const ValueKey('agent-answer-actions-task-viz-1'),
        );
        expect(actionBar, findsOneWidget);
        expect(
          find.ancestor(of: actionBar, matching: find.byType(AgentSoftPanel)),
          findsNothing,
        );
        expect(
          find.descendant(of: actionBar, matching: find.byType(AgentSoftPanel)),
          findsNothing,
        );

        final copyButton = find.byType(AgentCopyButton);
        final saveButton = find.byKey(
          const ValueKey('agent-answer-save-task-viz-1'),
        );
        final vizButton = find.byKey(
          const ValueKey('agent-answer-visualize-task-viz-1'),
        );
        final moreButton = find.byTooltip('消息操作');

        expect(copyButton, findsOneWidget);
        expect(saveButton, findsOneWidget);
        expect(vizButton, findsOneWidget);
        expect(moreButton, findsOneWidget);
        expect(find.text('保存到'), findsOneWidget);
        expect(find.text('转为图解'), findsOneWidget);

        expect(
          tester.getTopLeft(copyButton).dx,
          lessThan(tester.getTopLeft(saveButton).dx),
        );
        expect(
          tester.getTopLeft(saveButton).dx,
          lessThan(tester.getTopLeft(vizButton).dx),
        );
        expect(
          tester.getTopLeft(vizButton).dx,
          lessThan(tester.getTopLeft(moreButton).dx),
        );

        expect(tester.getSize(copyButton).height, 28.0);
        expect(tester.getSize(saveButton).height, 28.0);
        expect(tester.getSize(vizButton).height, 28.0);
        expect(tester.getSize(moreButton).height, 28.0);

        await tester.tap(vizButton);
        await tester.pumpAndSettle();

        for (final label in const <String>[
          '思维导图',
          '时间线',
          '指标卡',
          '流程图',
          '交互演示',
        ]) {
          expect(find.text(label), findsOneWidget);
        }

        await _checkVisualizeHover(tester);
        await tester.tap(find.text('交互演示'));
        await tester.pumpAndSettle();
        expect(sentPrompt, isNotNull);
        expect(sentPrompt, contains('切换条件、比较结果和原因'));
        expect(sentPrompt, contains(interactiveProseFixture));
        expect(sentPrompt, isNot(contains('dontsapp-interactive')));
        expect(sentPrompt, isNot(contains('上一轮回答')));
      },
    );
  });
}

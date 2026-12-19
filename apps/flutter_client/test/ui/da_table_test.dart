import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/agent/agent_markdown_view.dart';
import 'package:dontsapp_client/features/agent/agent_workspace_table.dart';
import 'package:dontsapp_client/features/agent/rich_blocks/rich_block_models.dart';
import 'package:dontsapp_client/features/agent/rich_blocks/rich_chart_views.dart';
import 'package:dontsapp_client/features/captures/capture_detail_content.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_article_blocks.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// Shares Flutter Material primitives with app shell.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

Widget _wrapTestApp({required double width, required Widget child}) {
  return MaterialApp(
    theme: workspaceTheme(Brightness.light),
    home: Builder(
      builder: (context) => ensureDaShadTheme(
        context,
        child: Scaffold(
          body: Center(
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'AgentMarkdownView compact two-column table fills card width proportionally without horizontal scroll',
    (tester) async {
      const markdown = '''
| 扩展能力 | 作用 |
| --- | --- |
| Custom Tools | 自己注册新的工具 |
| Extensions | 扩展 Agent 行为、监听事件、注册工具 |
| MCP | 接入外部 MCP Server 提供的工具 |
| Code Mode | 通过脚本组合多个工具调用 |
| Tool Search | 按需发现和加载工具 |
| Skills | 为 Agent 提供特定任务知识与操作指导 |
''';

      await tester.pumpWidget(
        _wrapTestApp(
          width: 760,
          child: const SingleChildScrollView(
            child: AgentMarkdownView(data: markdown),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('6 行 × 2 列'), findsOneWidget);

      final tableBox = tester.renderObject<RenderTable>(find.byType(Table));
      // Rounded 0.5px border reduces interior width by 1px (760 - 1 = 759).
      expect(tableBox.size.width, greaterThanOrEqualTo(755));
      expect(tableBox.size.width, lessThanOrEqualTo(760));

      final scrollable = tester.widget<SingleChildScrollView>(
        find.descendant(
          of: find.byType(DaScrollableTable),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      expect(scrollable.scrollDirection, Axis.horizontal);

      final horizontalScrollables = tester.stateList<ScrollableState>(
        find.descendant(
          of: find.byType(DaScrollableTable),
          matching: find.byType(Scrollable),
        ),
      );
      expect(horizontalScrollables, hasLength(1));
      expect(horizontalScrollables.single.position.maxScrollExtent, equals(0));

      final col1Rect = tester.getRect(find.text('Custom Tools'));
      final col2Rect = tester.getRect(find.text('扩展 Agent 行为、监听事件、注册工具'));
      final tableRect = tester.getRect(find.byType(Table));
      final col2LeftBoundary = col2Rect.left;
      final col1Width = col2LeftBoundary - tableRect.left;
      final col2Width = tableRect.right - col2LeftBoundary;
      expect(col2Width, greaterThan(col1Width));
      expect(col1Rect.right, lessThan(col2Rect.left));
    },
  );

  testWidgets(
    'AgentMarkdownView medium multi-column table wraps cleanly to container width without horizontal overflow',
    (tester) async {
      const markdown = '''
| 模块 | 职责 | 说明与运行约束 |
| --- | --- | --- |
| 渲染管线 | 布局与绘制 | 在较长的中文说明语句下保持短列不折行，长文本列在容器宽度内自然换行且不产生额外横向滚动条。 |
| 状态同步 | 事件流管理 | 增量事件通过不可变游标追踪，并在页面切换时确保游标释放干净，避免跨页残留或闪烁。 |
''';

      await tester.pumpWidget(
        _wrapTestApp(
          width: 760,
          child: const SingleChildScrollView(
            child: AgentMarkdownView(data: markdown),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final tableBox = tester.renderObject<RenderTable>(find.byType(Table));
      expect(tableBox.size.width, greaterThanOrEqualTo(755));
      expect(tableBox.size.width, lessThanOrEqualTo(760));

      final horizontalScrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(DaScrollableTable),
          matching: find.byType(Scrollable),
        ),
      );
      expect(horizontalScrollable.position.maxScrollExtent, equals(0));
    },
  );

  testWidgets(
    'AgentMarkdownView wide six-column table enables horizontal scrolling on narrow mobile viewport',
    (tester) async {
      const markdown = '''
| 字段标识 | 模块归属 | 默认策略 | 超时阈值 | 重试上限 | 状态说明 |
| --- | --- | --- | --- | --- | --- |
| agent_run | 核心执行引擎 | 严格顺序调度 | 30000ms | 3 | 启用中并持续监控 |
| media_sync | 附件传输服务 | 分片断点续传 | 60000ms | 5 | 支持本地签名校验 |
''';

      await tester.pumpWidget(
        _wrapTestApp(
          width: 350,
          child: const SingleChildScrollView(
            child: AgentMarkdownView(data: markdown),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final tableBox = tester.renderObject<RenderTable>(find.byType(Table));
      expect(tableBox.size.width, greaterThan(350));

      final horizontalScrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(DaScrollableTable),
          matching: find.byType(Scrollable),
        ),
      );
      expect(horizontalScrollable.position.maxScrollExtent, greaterThan(0));
    },
  );

  testWidgets(
    'SubscriptionMarkdownTable stretches compact table to fill 680px container width',
    (tester) async {
      final rows = <CustomTableRow>[
        CustomTableRow(
          isHeader: true,
          fields: [
            CustomTableField(data: '指标', alignment: TextAlign.left),
            CustomTableField(data: '数值', alignment: TextAlign.right),
          ],
        ),
        CustomTableRow(
          isHeader: false,
          fields: [
            CustomTableField(data: '首字节延迟', alignment: TextAlign.left),
            CustomTableField(data: '42ms', alignment: TextAlign.right),
          ],
        ),
      ];

      await tester.pumpWidget(
        _wrapTestApp(
          width: 680,
          child: Builder(
            builder: (context) => SingleChildScrollView(
              child: SubscriptionMarkdownTable(
                rows: rows,
                textStyle: context.da.uiTextStyle(
                  fontSize: 16,
                  color: context.da.ink,
                ),
                config: const GptMarkdownConfig(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final tableBox = tester.renderObject<RenderTable>(find.byType(Table));
      expect(tableBox.size.width, greaterThanOrEqualTo(675));
      expect(tableBox.size.width, lessThanOrEqualTo(680));
    },
  );

  testWidgets(
    'CaptureDetailMarkdownReader renders Markdown tables using DaScrollableTable filling width',
    (tester) async {
      const markdown = '''
| 能力 | 状态 |
| --- | --- |
| 离线缓存 | 已启用 |
| 增量同步 | 已启用 |
''';

      await tester.pumpWidget(
        _wrapTestApp(
          width: 680,
          child: SingleChildScrollView(
            child: CaptureDetailMarkdownReader(
              markdown: markdown,
              onOpenLink: (_) {},
              onCopyCodeBlock: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(DaScrollableTable), findsOneWidget);
      final tableBox = tester.renderObject<RenderTable>(find.byType(Table));
      // Container has 18px padding on both sides + 1px border => 643px interior.
      expect(tableBox.size.width, greaterThanOrEqualTo(638));
      expect(tableBox.size.width, lessThanOrEqualTo(645));
    },
  );

  testWidgets(
    'AgentWorkspaceTable stretches two-column CSV to fill 640px and allows scrolling for eight-column CSV',
    (tester) async {
      await tester.pumpWidget(
        _wrapTestApp(
          width: 640,
          child: const SizedBox(
            height: 280,
            child: AgentWorkspaceTable(
              source: 'name,status\napi,ok\nworker,ok',
              tsv: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final horizontalTableScrollFinder = find.descendant(
        of: find.descendant(
          of: find.byType(AgentWorkspaceTable),
          matching: find.byWidgetPredicate(
            (w) =>
                w is SingleChildScrollView &&
                w.scrollDirection == Axis.horizontal,
          ),
        ),
        matching: find.byType(Scrollable),
      );
      final compactScroll = tester.state<ScrollableState>(
        horizontalTableScrollFinder.first,
      );
      expect(compactScroll.position.maxScrollExtent, equals(0));
      final compactBox = tester.renderObject<RenderBox>(
        find.descendant(
          of: find.byType(AgentWorkspaceTable),
          matching: find.byWidgetPredicate(
            (w) => w is SizedBox && w.width != null && w.width! > 600,
          ),
        ),
      );
      expect(compactBox.size.width, closeTo(639, 2));

      await tester.pumpWidget(
        _wrapTestApp(
          width: 640,
          child: const SizedBox(
            height: 280,
            child: AgentWorkspaceTable(
              source: 'c1,c2,c3,c4,c5,c6,c7,c8\n1,2,3,4,5,6,7,8',
              tsv: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final wideScroll = tester.state<ScrollableState>(
        horizontalTableScrollFinder.first,
      );
      expect(wideScroll.position.maxScrollExtent, greaterThan(0));
    },
  );

  testWidgets(
    'RichChartDataTable stretches two-column data table to fill 640px width',
    (tester) async {
      const data = RichChartData(
        type: RichChartType.bar,
        unit: 'ms',
        data: <RichChartDatum>[
          RichChartDatum(label: '阶段一', value: 120),
          RichChartDatum(label: '阶段二', value: 85),
        ],
      );

      await tester.pumpWidget(
        _wrapTestApp(
          width: 640,
          child: SingleChildScrollView(
            child: RichChartDataTable(
              data: data,
              formatValue: (v) => v.toStringAsFixed(0),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final dataTableSize = tester.getSize(find.byType(DataTable));
      expect(dataTableSize.width, greaterThanOrEqualTo(638));
      expect(dataTableSize.width, lessThanOrEqualTo(640));
    },
  );

  test('daMarkdownTableToMarkdown serializes alignments and escapes cells', () {
    final rows = <CustomTableRow>[
      CustomTableRow(
        isHeader: true,
        fields: [
          CustomTableField(data: 'Name | Alias', alignment: TextAlign.left),
          CustomTableField(data: 'Center', alignment: TextAlign.center),
          CustomTableField(data: 'Count', alignment: TextAlign.right),
        ],
      ),
      CustomTableRow(
        isHeader: false,
        fields: [
          CustomTableField(data: 'line1\nline2', alignment: TextAlign.left),
          CustomTableField(data: 'ok', alignment: TextAlign.center),
        ],
      ),
    ];

    expect(
      daMarkdownTableToMarkdown(rows),
      '| Name \\| Alias | Center | Count |\n'
      '| --- | :---: | ---: |\n'
      '| line1 line2 | ok |  |',
    );
    expect(daMarkdownTableToMarkdown(const []), '');
  });

  testWidgets(
    'DaMarkdownTable supports optional header toolbar and custom copy callback',
    (tester) async {
      String? copied;
      final rows = <CustomTableRow>[
        CustomTableRow(
          isHeader: true,
          fields: [
            CustomTableField(data: '字段', alignment: TextAlign.left),
            CustomTableField(data: '值', alignment: TextAlign.right),
          ],
        ),
        CustomTableRow(
          isHeader: false,
          fields: [
            CustomTableField(data: '延迟', alignment: TextAlign.left),
            CustomTableField(data: '18ms', alignment: TextAlign.right),
          ],
        ),
      ];

      await tester.pumpWidget(
        _wrapTestApp(
          width: 600,
          child: Builder(
            builder: (context) => DaMarkdownTable(
              rows: rows,
              textStyle: context.da.uiTextStyle(
                fontSize: 14,
                color: context.da.ink,
              ),
              config: const GptMarkdownConfig(),
              showHeader: true,
              copyButtonKey: const ValueKey('test-table-copy'),
              onCopyMarkdown: (md) async => copied = md,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('表格'), findsOneWidget);
      expect(find.text('1 行 × 2 列'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('test-table-copy')));
      await tester.pump();
      expect(copied, contains('| 字段 | 值 |'));
      expect(copied, contains('| 延迟 | 18ms |'));
    },
  );
}

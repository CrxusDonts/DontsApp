import 'package:dio/dio.dart';
import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/features/agent/agent_conversation_list.dart';
import 'package:dontsapp_client/features/agent/agent_execution_step.dart';
import 'package:dontsapp_client/features/agent/agent_execution_terminal.dart';
import 'package:dontsapp_client/features/agent/agent_proposal_inline_diff.dart';
import 'package:dontsapp_client/features/agent/agent_soft_theme.dart';
import 'package:dontsapp_client/features/agent/agent_task_answer_footer.dart';
import 'package:dontsapp_client/features/agent/agent_task_execution.dart';
import 'package:dontsapp_client/features/agent/agent_trace_builder.dart';
import 'package:dontsapp_client/features/agent/agent_trace_waterfall.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show LucideIcons;

const step = <String, dynamic>{
  'id': 'step',
  'kind': 'tool',
  'taskId': 'task',
  'revision': 1,
  'name': 'search',
  'status': 'completed',
  'preview': '方案',
  'outputPreview': '找到两份资料',
  'durationMillis': 420,
};

class _Api extends ApiClient {
  _Api() : super(origin: Uri.parse('http://localhost'));

  @override
  Future<Object?> get(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    if (path.endsWith('/execution-items')) {
      return {
        'items': [step],
      };
    }
    return {'item': step, 'input': '资料检索', 'output': '搜索结果'};
  }
}

Widget _wrap(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: workspaceTheme(brightness),
      home: AgentSoftTheme(
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

void main() {
  setUp(() => DaMotion.disableContinuousAnimations = true);
  tearDown(() => DaMotion.disableContinuousAnimations = false);

  for (final height in [200.0, 540.0]) {
    testWidgets('history placeholders align below controls at $height points', (
      tester,
    ) async {
      final search = TextEditingController();
      addTearDown(search.dispose);
      for (final loading in [true, false]) {
        await tester.pumpWidget(
          _wrap(
            SizedBox(
              width: 288,
              height: height,
              child: AgentConversationList(
                conversations: const [],
                selectedId: null,
                searchController: search,
                expandedGroups: const {},
                collapsedSearchGroups: const {},
                onCreateConversation: () {},
                onSelectConversation: (_) {},
                onLocateAttention: (_, _) {},
                onSearchChanged: (_) {},
                onToggleGroup: (_) {},
                loading: loading,
                touchMode: false,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        final status = find.byKey(
          ValueKey(loading ? 'agent-history-skeleton' : 'agent-history-empty'),
        );
        expect(status, findsOneWidget);
        final top = tester.getTopLeft(status).dy;
        final bottom = tester.getBottomLeft(find.text('新对话').first).dy;
        expect(top - bottom, inInclusiveRange(0, 65));
        expect(tester.takeException(), isNull);
      }
    });
  }

  test(
    'inline diff preserves both versions, combined glyphs and separate edits',
    () {
      for (final (before, after) in [
        ('先👩‍💻核对，再改成一段', '先👨‍💻核对，再改成两段'),
        ('一项', ''),
        ('', '一项'),
        ('abc', 'abc'),
        ('今天', '明天'),
        ('甲' * 600, '乙' * 600),
      ]) {
        final runs = agentDiffText(before, after);
        String drop(AgentTextEdit edit) =>
            runs.where((run) => run.edit != edit).map((run) => run.text).join();
        expect(drop(AgentTextEdit.insert), before);
        expect(drop(AgentTextEdit.remove), after);
        if (before.startsWith('先')) {
          expect(
            runs
                .where((r) => r.edit == AgentTextEdit.remove)
                .map((r) => r.text),
            ['👩‍💻', '一'],
          );
        }
      }
    },
  );

  test('replacement spans keep signed numbers and keycaps intact', () {
    for (final (from, to) in [
      ('−13', '−16'),
      ('-13.5', '-16.5'),
      ('1️⃣', '2️⃣'),
    ]) {
      expect(agentDiffText('记录数值 $from', '记录数值 $to'), [
        (edit: AgentTextEdit.equal, text: '记录数值 '),
        (edit: AgentTextEdit.remove, text: from),
        (edit: AgentTextEdit.insert, text: to),
      ]);
    }
  });

  testWidgets('inline replacements keep whole numbers distinct when copied', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const AgentProposalInlineDiff(
          label: '修改',
          before: '超时 3 秒，上限 13.5 秒',
          after: '超时 6 秒，上限 16.5 秒',
        ),
      ),
    );
    final text = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(
      text.textSpan!.toPlainText(includeSemanticsLabels: false),
      '超时 3 → 6 秒，上限 13.5 → 16.5 秒',
    );
  });

  testWidgets('a missing required delivery never shows a success check', (
    tester,
  ) async {
    final api = _Api();
    Future<void> show(String status, {bool required = true}) async {
      await tester.pumpWidget(
        _wrap(
          AgentTaskExecution(
            task: {
              'id': 'task',
              'status': 'completed',
              'deliveries': [
                {
                  'kind': 'answer',
                  'label': '回答问题',
                  'status': status,
                  'required': required,
                },
              ],
            },
            api: api,
            historyVersion: 0,
            onOpenFile: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show('incomplete');
    expect(find.text('回答问题 · 未完成'), findsOneWidget);
    expect(find.byIcon(LucideIcons.triangleAlert), findsOneWidget);
    expect(find.byIcon(LucideIcons.circleCheck), findsNothing);
    await show('incomplete', required: false);
    expect(find.byIcon(LucideIcons.circleCheck), findsOneWidget);
    await show('delivered');
    expect(find.byIcon(LucideIcons.circleCheck), findsOneWidget);
  });

  testWidgets(
    'a delegation summary shows the assignment without the model instructions',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          AgentExecutionStep(
            api: _Api(),
            item: {
              ...step,
              'name': 'delegate_tasks',
              'preview': '核对文章中的引用',
              'outputPreview': '请根据子任务结果生成最终回复',
            },
            taskId: 'task',
            historyVersion: 0,
            onOpenFile: (_) {},
          ),
        ),
      );
      expect(find.text('核对文章中的引用'), findsOneWidget);
      expect(find.textContaining('根据子任务结果'), findsNothing);
    },
  );

  testWidgets(
    'a finished trace folds after a pause unless a step was inspected',
    (tester) async {
      final api = _Api();
      Future<void> show(String status) async {
        await tester.pumpWidget(
          _wrap(
            AgentTaskExecution(
              task: {
                'id': 'task',
                'status': status,
                'liveExecutionItems': [step],
              },
              api: api,
              historyVersion: 0,
              onOpenFile: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      final row = find.byKey(const ValueKey('agent-tool-trigger-step'));
      await show('running');
      expect(find.text('找到两份资料'), findsOneWidget);
      await show('completed');
      expect(row, findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      await show('running');
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('搜索结果'), findsOneWidget);
      await show('completed');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(row, findsOneWidget);
      expect(find.text('搜索结果'), findsOneWidget);
    },
  );

  testWidgets(
    'source filters preserve first-citation indexes and original material identity',
    (tester) async {
      const doc = {
        'material': {
          'id': 'doc',
          'documentId': 'd',
          'title': '工作笔记',
          'revision': 4,
        },
      };
      const site = {
        'material': {
          'id': 'site',
          'title': '设计资料',
          'externalSource': {'domain': 'example.test'},
        },
      };
      Map<String, dynamic>? selected;
      await tester.pumpWidget(
        _wrap(
          AgentTaskAnswerFooter(
            usedSources: const [doc, site],
            answerText:
                '[资料](dontsapp-material:site) [笔记](dontsapp-material:doc)',
            onShowMaterial: (source) => selected = source,
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('agent-sources-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('agent-source-filter-文档')));
      await tester.pumpAndSettle();
      expect(find.text('设计资料'), findsNothing);
      expect(find.text('2'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('agent-source-row-2')));
      expect(selected, same(doc));
      await tester.tap(find.byKey(const ValueKey('agent-source-filter-全部')));
      await tester.pumpAndSettle();
      expect(find.text('设计资料'), findsOneWidget);
    },
  );

  testWidgets(
    'terminal folds long output, copies all received lines and resets confirmation',
    (tester) async {
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      const output = '1\n2\n3\n4\n5\n6';
      await tester.pumpWidget(
        _wrap(
          const AgentExecutionTerminal(
            command: 'list',
            directory: 'work',
            stdout: output,
            stderr: 'error',
            exitCode: 1,
            truncated: true,
          ),
        ),
      );
      expect(find.text('3\n4\n5\n6'), findsOneWidget);
      expect(find.text('服务端已截断记录'), findsOneWidget);
      await tester.tap(find.byTooltip('复制终端记录'));
      await tester.pumpAndSettle();
      expect(copied, 'list\n$output\nerror');
      expect(find.byTooltip('已复制终端记录'), findsOneWidget);
      await tester.tap(find.text('展开前 2 行'));
      await tester.pumpAndSettle();
      expect(find.text(output), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byTooltip('复制终端记录'), findsOneWidget);
    },
  );

  test(
    'trace separates missing measurements from live, tiny and zero spans',
    () {
      final result = buildAgentTraceSpans(
        task: const {'id': 't', 'status': 'completed'},
        executionItems: const [
          {'id': 'absent', 'status': 'completed'},
          {'id': 'short', 'status': 'completed', 'durationMillis': 6},
          {'id': 'zero', 'status': 'completed', 'durationMillis': 0},
        ],
      );
      final spans = {for (final s in result.spans.single.children) s.id: s};
      expect(spans['item:absent']!.isRunning, isFalse);
      expect(spans['item:absent']!.durationSeconds, isNull);
      expect(spans['item:short']!.durationSeconds, .006);
      expect(spans['item:zero']!.durationSeconds, 0);
      expect(result.spans.single.durationSeconds, .006);
      expect(result.hasRunning, isFalse);
    },
  );

  testWidgets(
    'dark narrow trace keeps labels and timings in separate columns',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final result = buildAgentTraceSpans(
        task: const {
          'id': 'task',
          'status': 'completed',
          'goal': '一个较长的任务名称',
          'activeMillis': 500,
          'executionUsage': {'inputTokens': 100, 'outputTokensUsed': 10},
        },
        executionItems: const [step],
      );
      await tester.pumpWidget(
        _wrap(AgentTraceWaterfall(result: result), brightness: Brightness.dark),
      );
      await tester.pumpAndSettle();
      expect(find.text('110 tokens'), findsOneWidget);
      expect(find.text('0.4s'), findsOneWidget);
      expect(find.text('耗时'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

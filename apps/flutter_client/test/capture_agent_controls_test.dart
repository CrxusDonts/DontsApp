import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/app/document_search_preview.dart';
import 'package:dontsapp_client/features/agent/agent_answer_action_menus.dart';
import 'package:dontsapp_client/features/agent/agent_answer_copy.dart';
import 'package:dontsapp_client/features/agent/agent_composer_action.dart';
import 'package:dontsapp_client/features/agent/agent_soft_theme.dart';
import 'package:dontsapp_client/features/agent/agent_protocol.dart';
import 'package:dontsapp_client/features/captures/capture_detail_content.dart';
import 'package:dontsapp_client/features/captures/capture_detail_metadata.dart';
import 'package:dontsapp_client/features/captures/capture_markdown.dart';
import 'package:dontsapp_client/features/captures/capture_models.dart';
import 'package:dontsapp_client/features/captures/capture_quick_bar.dart';
import 'package:dontsapp_client/features/captures/capture_widgets.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
import 'package:file_selector/file_selector.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

Widget _wrap(Widget child) => buildWorkspaceShadApp(
  themeMode: ThemeMode.light,
  appBuilder: (_) => MaterialApp(
    theme: workspaceTheme(Brightness.light),
    builder: (_, inner) => ShadAppBuilder(child: inner),
    home: Scaffold(body: child),
  ),
);

void main() {
  setUp(() => DaMotion.disableContinuousAnimations = true);
  tearDown(() => DaMotion.disableContinuousAnimations = false);
  test('first turn uses the selected history title until named', () {
    final rows = [
      {'id': 'other', 'title': '其他会话'},
      {'id': 'a', 'title': '纸笔对比'},
    ];
    for (final title in [null, '', '新对话', '新会话']) {
      expect(
        agentConversationTitle({'id': 'a', 'title': title}, history: rows),
        '纸笔对比',
      );
    }
    expect(
      agentConversationTitle({'id': 'a', 'title': '手动标题'}, history: rows),
      '手动标题',
    );
    expect(agentConversationTitle({'id': 'b'}, history: rows), '新对话');
  });
  testWidgets('composer, copy and save expose named accessible buttons', (
    tester,
  ) async {
    for (final state in ['发送', '排队发送', '停止']) {
      await tester.pumpWidget(
        _wrap(
          Row(
            children: [
              AgentSoftIconButton(
                tooltip: '添加上下文',
                icon: Icons.add,
                onPressed: () {},
              ),
              AgentComposerAction(
                value: TextEditingValue(text: state == '停止' ? '' : '材料'),
                hasSendableContentWithoutText: false,
                canSend: true,
                sendLabel: state == '停止' ? '发送' : state,
                onSend: () {},
                activeRunningTask: state != '发送',
                onStopRunningTask: () {},
                stopLabel: '停止',
                busy: false,
                preparingSend: false,
                compacting: false,
              ),
              const AgentCopyButton(label: '回答', text: '演示'),
              AnswerSaveMenu(
                taskId: 'task',
                savedCapture: false,
                savingCapture: false,
                createdPage: false,
                busy: false,
                canOpenPage: false,
                canInsert: false,
                canReplace: false,
                onSaveCapture: () {},
                onCreateOrOpenPage: null,
                onInsert: null,
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['添加上下文', state, '复制回答', '保存到']) {
        final finder = find.bySemanticsLabel(label);
        expect(finder, findsOneWidget, reason: label);
        expect(
          tester.getSemantics(finder),
          isSemantics(
            label: label,
            isButton: true,
            hasTapAction: true,
            isEnabled: true,
          ),
        );
      }
    }
  });
  testWidgets(
    'structured note retains table, source, and copyable multiline code',
    (tester) async {
      const code =
          'stationery = ["纸", "笔"]\nfor item in stationery:\n    print(item)';
      const raw =
          '纸笔对比\n\n| 材料 | 优点 | 场景 |\n| --- | --- | --- |\n| 纸 | 轻 | 随记 |\n| 笔 | 快 | 绘图 |\n\n```python\n$code\n```\n\n**结论**';
      const card = {'kind': 'note', 'displayTitle': '纸笔对比', 'rawText': raw};
      expect(capturePreviewText(card), startsWith('| 材料'));
      expect(capturePreviewText({...card, 'title': '纸笔对比'}), raw);
      expect(captureHasMarkdownBlocks('甲 | 乙\n单独的 * 号'), isFalse);
      String? copied;
      await tester.pumpWidget(
        _wrap(
          SingleChildScrollView(
            child: CaptureNoteReader(
              card: card,
              onOpenLink: (_) {},
              onCopyCodeBlock: (value) => copied = value,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Table), findsWidgets);
      expect(find.byType(DaCodeBlock), findsOneWidget);
      await tester.ensureVisible(find.text('复制'));
      await tester.tap(find.text('复制'));
      await tester.pump();
      expect(copied?.trim(), code);
      await tester.ensureVisible(find.text('原文'));
      await tester.tap(find.text('原文'));
      await tester.pumpAndSettle();
      expect(find.text(raw), findsOneWidget);
    },
  );
  testWidgets('save follows actual text and files', (tester) async {
    final text = TextEditingController(), tag = TextEditingController();
    final focus = FocusNode();
    addTearDown(text.dispose);
    addTearDown(tag.dispose);
    addTearDown(focus.dispose);
    Widget bar(List<CaptureDraftFile> files) => _wrap(
      CaptureQuickBar(
        textController: text,
        tagController: tag,
        focusNode: focus,
        files: files,
        tags: const [],
        availableTags: const [],
        saving: false,
        reading: false,
        dragging: false,
        dropEnabled: false,
        error: null,
        confirmationMessage: null,
        onDragChanged: (_) {},
        onDropDone: (_) {},
        onPaste: () {},
        onSubmit: () {},
        onPickFiles: () {},
        onRemoveFile: (_) {},
        onAddTag: () {},
        onPickTag: (_) {},
        onRemoveTag: (_) {},
        onExpandFullForm: () {},
      ),
    );
    bool enabled() =>
        tester
            .widgetList<CaptureActionButton>(find.byType(CaptureActionButton))
            .singleWhere((w) => w.label == '保存')
            .onPressed !=
        null;
    await tester.pumpWidget(bar([]));
    expect(enabled(), isFalse);
    for (final value in ['  ', '新的摘录', '']) {
      text.text = value;
      await tester.pump();
      expect(enabled(), value.trim().isNotEmpty);
    }
    await tester.pumpWidget(bar([CaptureDraftFile(XFile('note.txt'))]));
    expect(enabled(), isTrue);
  });
  testWidgets('summary actions reflect server state', (tester) async {
    for (final state in {
      null: '生成摘要',
      'pending': '生成中',
      'failed': '重试生成',
      'ready': '重新生成摘要',
    }.entries) {
      final enrichment = state.key == null
          ? null
          : {'status': state.key, 'summary': '已有内容'};
      await tester.pumpWidget(
        _wrap(
          CaptureDetailMetadataCard(
            card: {'enrichment': enrichment},
            trashed: false,
            busy: false,
            linkReader: false,
            snapshot: null,
            snapshotCover: null,
            imageTitle: '',
            enrichment: enrichment,
            loadAsset: (_) => throw UnimplementedError(),
            onRetryAsset: (_) {},
            onRefreshSnapshot: () {},
            onReEnrich: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(state.value), findsOneWidget);
    }
  });
  testWidgets('local calendar dates and highlighted capture context', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        SearchSummary(
          icon: Icons.search,
          location: '收集卡片',
          title: '纸笔对比',
          updatedAt: DateTime(2025, 12, 31),
          summary: '摘要 · …Stationery',
          query: 'stationery',
        ),
      ),
    );
    expect(find.text('更新于 2025年12月31日'), findsOneWidget);
    final rich = tester.widget<Text>(find.text('摘要 · …Stationery'));
    expect(
      (rich.textSpan! as TextSpan).children!.any(
        (span) => span.style?.backgroundColor != null,
      ),
      isTrue,
    );
  });
}

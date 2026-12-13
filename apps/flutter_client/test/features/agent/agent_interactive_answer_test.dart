import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/agent/agent_interactive_card.dart';
import 'package:dontsapp_client/features/agent/agent_interactive_model.dart';
import 'package:dontsapp_client/features/agent/agent_markdown_view.dart';
import 'package:dontsapp_client/platform/html_runtime_preview.dart';

import '../../support/agent_interactive_fixture.dart';

Widget _harness(
  String data, {
  Brightness brightness = Brightness.light,
  ValueChanged<String>? onFollow,
  bool streaming = false,
}) => buildWorkspaceShadApp(
  themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
  appBuilder: (_) => MaterialApp(
    theme: workspaceTheme(brightness),
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: NotificationListener<AgentInteractiveFollowUp>(
          onNotification: (notification) {
            onFollow?.call(notification.text);
            return true;
          },
          child: AgentMarkdownView(
            data: data,
            interactiveAnswer: true,
            isStreaming: streaming,
          ),
        ),
      ),
    ),
  ),
);

void main() {
  test('renders the same two built-in examples validated by Java', () {
    final examples = jsonDecode(
      File('../../contracts/agent/interactive-answers.json').readAsStringSync(),
    ) as List;
    final answers = examples.map((example) {
      final data =
          '结论。\n\n```dontsapp-interactive\n${jsonEncode(example)}\n```';
      return splitAgentInteractiveAnswer(data).model!;
    }).toList();
    expect(answers.first.steps.length, 4);
    expect(answers.last.maximum, 576);
  });

  test('private answer payload parsing honors existing code fences', () {
    final data = interactiveAnswerFixture();
    final parsed = splitAgentInteractiveAnswer(data);
    expect(parsed.markdown, interactiveProseFixture);
    expect(parsed.model!.options.last.label, '服务重启');

    final quoted = '````markdown\n$data\n````';
    expect(splitAgentInteractiveAnswer(quoted).markdown, quoted);
    expect(splitAgentInteractiveAnswer(quoted).model, isNull);
    expect(splitAgentInteractiveAnswer(data, streaming: true).model, isNull);
    final middle = splitAgentInteractiveAnswer('$data\n后续正文');
    expect(middle.model, isNull);
    expect(middle.markdown, endsWith('后续正文'));
    final extra = data.replaceFirst(
      'dontsapp-interactive',
      'dontsapp-interactive invalid',
    );
    expect(splitAgentInteractiveAnswer(extra).model, isNull);
    expect(
      splitAgentInteractiveAnswer(extra).markdown,
      interactiveProseFixture,
    );
    final truncated = data.substring(0, data.length - 3);
    expect(
      splitAgentInteractiveAnswer(truncated).markdown,
      interactiveProseFixture,
    );
    expect(splitAgentInteractiveAnswer(truncated).model, isNull);

    final invalid =
        '$interactiveProseFixture\n```dontsapp-interactive\n{"invalid":true}\n```';
    expect(
      splitAgentInteractiveAnswer(invalid).markdown,
      interactiveProseFixture,
    );
    expect(splitAgentInteractiveAnswer(invalid).model, isNull);
  });

  test(
    'semantic validation rejects extras, controls and unchanged outcomes',
    () {
      final extra = interactiveFlowFixture()..['unexpected'] = true;
      expect(AgentInteractiveModel.parse(jsonEncode(extra)), isNull);
      final newline = interactiveFlowFixture()..['title'] = '甲\n乙';
      expect(AgentInteractiveModel.parse(jsonEncode(newline)), isNull);
      final repeated = interactiveFlowFixture()..['steps'] = ['甲', '甲'];
      expect(AgentInteractiveModel.parse(jsonEncode(repeated)), isNull);

      final unchanged = interactiveFlowFixture();
      final options = unchanged['options'] as List<Map<String, dynamic>>;
      options.last['paths'] = options.first['paths'];
      expect(AgentInteractiveModel.parse(jsonEncode(unchanged)), isNull);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      'flow selection is local and survives full screen in $brightness',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final prompts = <String>[];
        await tester.pumpWidget(
          _harness(
            interactiveAnswerFixture(),
            brightness: brightness,
            onFollow: prompts.add,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('两种方式都继续核对出处'), findsOneWidget);
        expect(find.byType(HtmlRuntimePreview), findsNothing);
        await tester.tap(find.text('服务重启'));
        await tester.pumpAndSettle();
        expect(find.text('重新提取'), findsOneWidget);
        expect(find.text('只存进程内存需要重做'), findsOneWidget);
        expect(prompts, isEmpty);

        await tester.tap(find.byTooltip('展开交互演示'));
        await tester.pumpAndSettle();
        expect(find.text('只存进程内存需要重做'), findsOneWidget);
        await tester.tap(find.text('浏览器断线'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('关闭交互演示'));
        await tester.pumpAndSettle();
        expect(find.text('两种方式都继续核对出处'), findsOneWidget);
        final followUp = find.text('按这个情况追问');
        await tester.ensureVisible(followUp);
        await tester.tap(followUp);
        await tester.pumpAndSettle();
        expect(prompts.single, contains('浏览器断线'));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('streaming or truncated payload leaves only answer prose', (
    tester,
  ) async {
    final answer = interactiveAnswerFixture();
    for (final (data, streaming) in [
      (answer, true),
      (answer.substring(0, answer.length - 3), false),
    ]) {
      await tester.pumpWidget(_harness(data, streaming: streaming));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.textContaining(interactiveProseFixture), findsOneWidget);
      expect(find.byType(AgentInteractiveCard), findsNothing);
      expect(find.textContaining('dontsapp-interactive'), findsNothing);
      expect(find.textContaining('"version"'), findsNothing);
    }
  });

  testWidgets('comparison bars share the maximum across options', (
    tester,
  ) async {
    final payload = jsonEncode({
      'version': 1,
      'title': '比较请求数',
      'prompt': '同一批订阅',
      'unit': '次',
      'options': [
        for (final (hours, value) in [(1, 40), (2, 20)])
          {
            'label': '$hours 小时',
            'summary': '发起 $value 次请求',
            'reason': '次数随间隔变化。',
            'bars': [
              {'label': '来源 A', 'value': value},
            ],
          },
      ],
    });
    await tester.pumpWidget(_harness('```dontsapp-interactive\n$payload\n```'));
    await tester.pumpAndSettle();
    final bar = find.descendant(
      of: find.byType(AgentInteractiveCard),
      matching: find.byType(FractionallySizedBox),
    );
    expect(tester.widget<FractionallySizedBox>(bar).widthFactor, 1);
    await tester.tap(find.text('2 小时'));
    await tester.pumpAndSettle();
    expect(tester.widget<FractionallySizedBox>(bar).widthFactor, 0.5);
    expect(find.text('20 次'), findsOneWidget);
  });
}

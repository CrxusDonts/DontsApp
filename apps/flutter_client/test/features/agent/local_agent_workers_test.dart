// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/agent/agent_goal_operation.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_controller.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_process.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_screen.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_storage.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

import '../../support/local_agent_fixture.dart';

LocalPayload _child(
  int index, {
  String status = 'running',
  String? task,
  bool reporting = false,
}) => {
  'taskId': ?task,
  'reporting': reporting,
  'childId': 'worker-$index',
  'title': '核对资料 $index',
  'ordinal': index,
  'status': status,
};

Future<LocalAgentController> _open(
  WidgetTester tester,
  LocalAgentFixture helper,
) async {
  tester.view.physicalSize = const Size(1120, 850);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final vm = helper.start(
    LocalAgentStorage(
      'https://test.invalid',
      'workers',
      outbox: LocalAgentMemoryOutbox(),
    ),
  );
  addTearDown(vm.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: workspaceTheme(Brightness.light),
      home: LocalAgentScreen(controller: vm, onCloud: () {}),
    ),
  );
  await tester.pumpAndSettle();
  return vm;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    DaMotion.disableContinuousAnimations = true;
  });
  tearDown(() => DaMotion.disableContinuousAnimations = false);

  testWidgets('父任务先回答，追加和单停沿用原任务，后台汇报不插入下一轮，断线重连不重复', (tester) async {
    final helper = LocalAgentFixture();
    final vm = await _open(tester, helper);
    await vm.configure(LocalProvider.openai, 'demo', 'test-secret');
    vm.current.draft = '请并行查两份资料';
    await vm.send();
    final id = vm.current.id;
    final first = helper.sends.single['operationId'];
    final workers = [_child(1), _child(2)];
    helper.event('child', {'child': workers.first});
    helper.event('delta', {'text': '两项都在查。'});
    helper.event('done', {'status': 'completed', 'children': workers});
    await tester.pumpAndSettle();
    expect(vm.current.running, isFalse);
    expect(vm.running, isTrue);
    expect(find.text('后台运行中'), findsNWidgets(2));
    final steer = find.byKey(const ValueKey('agent-delegated-steer-worker-2'));
    await tester.tap(steer);
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('agent-child-instruction'));
    await tester.enterText(input, '请附上来源');
    await tester.pump();
    await tester.tap(find.text('发送指令'));
    await tester.pumpAndSettle();
    final operation = helper.instructions.single['operationId'];
    expect(operation, matches(r'^[a-f0-9-]{36}$'));
    expect(helper.instructions.single, {
      'conversationId': id,
      'taskId': 'task-1',
      'childId': 'worker-2',
      'operationId': operation,
      'content': '请附上来源',
    });
    final late = vm.childInstruction(vm.current.children['worker-2']!);
    vm.current.draft = '补充一个问题';
    await vm.send();
    helper.event('delta', {'text': '新的'});
    await tester.pump();
    await tester.tap(find.byTooltip('停止子任务 1'));
    await tester.pump();
    expect(helper.stoppedChildren.single, {
      'conversationId': id,
      'taskId': 'task-1',
      'childId': 'worker-1',
    });
    final source = {
      'conversationId': id,
      'taskId': 'task-1',
      'operationId': first,
    };
    void update(LocalPayload child) =>
        helper.pipe.emit({...source, 'event': 'child', 'child': child});
    update(_child(1, status: 'cancelled'));
    update(_child(2, task: 'task-1', status: 'succeeded', reporting: true));
    update(_child(2));
    const report = {
      'operationId': 'worker-report',
      'role': 'assistant',
      'status': 'completed',
      'text': '已完成第二份资料的核对。',
    };
    void notify() =>
        helper.pipe.emit({...source, ...report, 'event': 'report'});
    notify();
    notify();
    await tester.pump();
    expect(vm.current.running, isTrue);
    expect(vm.current.children.values.single.reporting, isTrue);
    expect(vm.current.messages.last.text, '新的');
    expect(await late('late', '再补充'), AgentGoalOutcome.rejected);
    expect(helper.instructions, hasLength(1));
    helper.event('delta', {'text': '回答'});
    helper.event('done', {'status': 'completed'});
    await tester.pumpAndSettle();
    final expected = ['请并行查两份资料', '两项都在查。', '补充一个问题', '新的回答', report['text']];
    expect(vm.current.messages.map((m) => m.text), expected);
    expect(vm.current.messages.last.report, isTrue);
    expect(vm.running, isTrue);
    expect(find.text('汇报中'), findsOneWidget);
    expect(steer, findsNothing);
    expect(find.byTooltip('停止子任务 2'), findsNothing);
    await vm.delete(id);
    expect(vm.error?.code, 'busy');
    expect(helper.conversations.containsKey(id), isTrue);
    update(_child(2, task: 'task-1', status: 'succeeded'));
    await tester.pumpAndSettle();
    expect(vm.running, isFalse);
    expect(vm.current.children, isEmpty);

    vm.current.draft = '未发送的草稿';
    (helper.conversations[id]!['messages'] as List).add(report);
    helper.pipe.finish();
    await tester.pumpAndSettle();
    await vm.connect();
    notify();
    await tester.pumpAndSettle();
    expect(vm.current.id, id);
    expect(vm.current.draft, '未发送的草稿');
    expect(vm.current.messages.map((m) => m.text), expected);
    expect(await vm.executionHistory(), hasLength(2));
    expect(helper.sends, hasLength(2));
  });

  testWidgets('重启时逐组校验原模型和原项目，所有凭据通过后才启动后台任务', (tester) async {
    final helper = LocalAgentFixture();
    const path = '/tmp/初始项目';
    const id = 'saved';
    helper.conversations[id] = {
      'id': id,
      'title': '核对资料',
      'updatedAt': 1700000000000,
      'workspace': path,
      'workspaceIdentity': helper.workspaceIdentity,
      'status': 'idle',
      'resumable': true,
      'provider': 'openai',
      'model': 'demo',
      'messages': [
        {'role': 'user', 'text': '核对资料', 'operationId': 'turn-1'},
        {
          'role': 'assistant',
          'status': 'completed',
          'text': '正在核对。',
          'operationId': 'turn-1',
        },
      ],
      'children': [
        _child(1, task: 'first'),
        _child(2, task: 'second'),
        _child(3, task: 'first', status: 'succeeded', reporting: true),
      ],
    };
    helper.onResume = () => helper.resumes.length == 1
        ? {'resumable': true, 'provider': 'gemini', 'model': 'other'}
        : {
            'taskIds': ['first', 'second'],
          };
    final vm = await _open(tester, helper);
    await vm.configure(LocalProvider.gemini, 'other', 'another-key');
    await vm.select(id);
    await tester.pumpAndSettle();
    expect(find.textContaining('恢复任务需要原模型'), findsOneWidget);
    expect(vm.running, isFalse);
    expect(helper.resumes, isEmpty);
    helper.workspaceIdentity = 'wrong-folder';
    await vm.configure(LocalProvider.openai, 'demo', 'test-secret');
    await tester.pumpAndSettle();
    expect(find.text('重新授权'), findsWidgets);
    expect(vm.current.workspaceIssue?.code, 'workspace_mismatch');
    expect(helper.resumes, isEmpty);
    await vm.chooseWorkspace(pick: () async => '/tmp/other');
    expect(vm.error?.code, 'workspace_mismatch');
    expect(helper.resumes, isEmpty);
    helper.workspaceIdentity = 'directory-1';
    await vm.chooseWorkspace(pick: () async => path);
    await tester.pumpAndSettle();
    expect(helper.resumes.single, {
      'conversationId': id,
      'provider': 'openai',
      'model': 'demo',
      'apiKey': 'test-secret',
      'workspace': path,
      'workspaceIdentity': 'directory-1',
    });
    expect(vm.running, isFalse);
    expect(vm.current.resumeTarget?.model, 'other');
    await vm.resume();
    expect(helper.resumes, hasLength(1));
    expect(find.text('等待恢复'), findsNWidgets(3));
    expect(find.text('后台运行中'), findsNothing);
    expect(
      await vm.childInstruction(vm.current.children['worker-2']!)('id', '补充'),
      AgentGoalOutcome.rejected,
    );
    expect(helper.instructions, isEmpty);
    await vm.configure(LocalProvider.gemini, 'other', '');
    await vm.select(id);
    await tester.pumpAndSettle();
    expect(vm.current.resumeTarget, isNull);
    expect(helper.resumes, hasLength(2));
    expect(helper.resumes.last['apiKey'], 'another-key');
    expect(helper.resumes.last['provider'], 'gemini');
    expect(vm.running, isTrue);
    expect(find.text('后台运行中'), findsNWidgets(2));
    expect(find.text('汇报中'), findsOneWidget);
    expect(find.byTooltip('停止子任务 3'), findsNothing);
    await vm.stopChild(vm.current.children['worker-1']!);
    expect(helper.stoppedChildren.single['taskId'], 'first');
    expect(helper.sends, isEmpty);
  });

  testWidgets('恢复主回合时保留独立审批，重放后台汇报也不改写流式回答', (tester) async {
    final helper = LocalAgentFixture()..execute = true;
    const id = 'saved-main';
    const event = {
      'conversationId': id,
      'taskId': 'resumed',
      'operationId': 'active-turn',
    };
    const report = {
      'role': 'assistant',
      'operationId': 'worker-report',
      'text': '引用已核实。',
      'status': 'completed',
    };
    const approval = {
      'tool': 'execute',
      'approvalId': 'new-approval',
      'commandMode': 'shell',
      'preview': 'printf ok',
    };
    helper.conversations[id] = {
      'id': id,
      'title': '核对项目',
      'updatedAt': 1700000000000,
      'workspace': '/tmp/workspace',
      'workspaceIdentity': helper.workspaceIdentity,
      'status': 'running',
      'taskId': 'resumed',
      'resumable': true,
      'commandMode': 'shell',
      'provider': 'openai',
      'model': 'demo',
      'messages': [
        {'role': 'user', 'text': '请执行检查', 'operationId': 'active-turn'},
        {
          'role': 'assistant',
          'text': '检查',
          'operationId': 'active-turn',
          'status': 'running',
        },
        report,
      ],
      'children': [
        {
          ..._child(1, task: 'resumed'),
          'steps': [
            {'tool': 'list_files', 'status': 'running'},
          ],
        },
      ],
    };
    helper.onResume = () {
      // The approval and a replayed notification can precede the resume reply.
      helper.pipe.emit({...event, 'event': 'approval', ...approval});
      helper.pipe.emit({...event, 'event': 'report', ...report});
      return {
        'taskIds': ['resumed'],
      };
    };
    final vm = await _open(tester, helper);
    await vm.configure(LocalProvider.openai, 'demo', 'test-secret');
    await vm.select(id);
    await tester.pumpAndSettle();
    expect(helper.resumes, hasLength(1));
    expect(helper.decisions, isEmpty);
    expect(helper.sends, isEmpty);
    expect(find.text('查看目录 · 执行中'), findsOneWidget);
    expect(find.text('允许一次'), findsOneWidget);
    expect(vm.current.messages.map((m) => m.text), ['请执行检查', '检查']);
    await tester.tap(find.text('允许一次'));
    await tester.pump();
    expect(helper.decisions.single, {
      'conversationId': id,
      'approvalId': 'new-approval',
      'approved': true,
    });
    helper.pipe.emit({...event, 'event': 'delta', 'text': '成功'});
    helper.pipe.emit({
      ...event,
      'event': 'done',
      'status': 'completed',
      'children': [_child(1, status: 'succeeded')],
    });
    await tester.pumpAndSettle();
    expect(vm.current.messages.map((m) => m.text), ['请执行检查', '检查成功', '引用已核实。']);
    expect(vm.current.approval, isNull);
    expect(vm.running, isFalse);
    expect(helper.decisions, hasLength(1));
    expect(helper.sends, isEmpty);
  });
}

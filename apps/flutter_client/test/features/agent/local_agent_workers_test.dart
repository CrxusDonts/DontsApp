// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  String task = 'task-1',
  bool reporting = false,
  String? operation,
}) => {
  'taskId': task,
  'operationId': ?operation,
  'reporting': reporting,
  'childId': 'worker-$index',
  'title': '核对资料 $index',
  'ordinal': index,
  'steps': <LocalPayload>[],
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

Future<void> _configureMcp(LocalAgentController vm) async {
  vm.updateMcp(
    await vm.mcpSettings.saveMcp(
      expectedRevision: null,
      endpoint: 'https://docs.example.com/mcp',
      readTools: ['read_doc'],
      authenticated: true,
      token: 'mcp-test-token',
    ),
  );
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
    expect(
      find.byKey(const ValueKey('local-stop-batch-task-1')),
      findsOneWidget,
    );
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
    await tester.pump();
    expect(vm.current.running, isTrue);
    expect(vm.current.children.values.single.reporting, isTrue);
    expect(vm.current.messages.last.text, '新的');
    expect(await late('late', '再补充'), AgentGoalOutcome.rejected);
    expect(helper.instructions, hasLength(1));
    helper.event('delta', {'text': '回答'});
    helper.event('done', {'status': 'completed'});
    await tester.pumpAndSettle();
    expect(vm.current.running, isFalse);
    vm.current.draft = '未发送的草稿';
    expect(find.text('汇报中'), findsOneWidget);
    expect(steer, findsNothing);
    expect(find.byTooltip('停止子任务 2'), findsNothing);
    await vm.newConversation();
    vm.current.draft = '另一个会话的草稿';
    final wake = {...source, 'operationId': 'wake-1'};
    void notify() => helper.pipe.emit({...wake, 'event': 'wake'});
    notify();
    // The journal admits the wake before releasing the previous child.
    update(_child(2, task: 'task-1', status: 'succeeded'));
    helper.pipe.emit({...wake, 'event': 'delta', 'text': '正在核对'});
    notify();
    await tester.pumpAndSettle();
    expect(vm.current.draft, '另一个会话的草稿');
    expect(vm.current.messages, isEmpty);
    await vm.select(id);
    await tester.pumpAndSettle();
    expect(vm.current.children, isEmpty);
    expect(vm.current.messages.last.text, '正在核对');
    expect(vm.current.draft, '未发送的草稿');
    expect(vm.current.waking, isTrue);
    final stop = find.byKey(const ValueKey('agent-composer-stop'));
    expect(tester.widget<IconButton>(stop).onPressed, isNotNull);
    expect(vm.running, isTrue);
    await vm.delete(id);
    expect(vm.error?.code, 'busy');
    expect(helper.conversations.containsKey(id), isTrue);
    final report = {
      ...wake,
      ...localTurnDetails,
      'role': 'assistant',
      'waking': true,
      'status': 'completed',
      'text': '已完成第二份资料的核对。',
      'steps': [
        {'tool': 'read_file', 'path': 'notes.md', 'status': 'completed'},
      ],
      'effects': [],
    };
    helper.pipe.emit({...report, 'event': 'done'});
    notify();
    await tester.pumpAndSettle();
    expect(vm.running, isFalse);
    expect(vm.current.children, isEmpty);
    final expected = ['请并行查两份资料', '两项都在查。', '补充一个问题', '新的回答', report['text']];
    expect(vm.current.messages.map((m) => m.text), expected);
    expect(vm.current.latest!.reads.keys.single.path, 'notes.md');
    (helper.conversations[id]!['messages'] as List).add(report);
    helper.pipe.finish();
    await tester.pumpAndSettle();
    await vm.connect();
    notify();
    await tester.pumpAndSettle();
    expect(vm.current.id, id);
    expect(vm.current.draft, '未发送的草稿');
    expect(vm.current.messages.map((m) => m.text), expected);
    expect((await vm.executionHistory()).turns, hasLength(3));
    expect(helper.sends, hasLength(2));
  });

  testWidgets('唤醒和用户发送竞争时保留待发，旧停止操作不能取消新的主回合', (tester) async {
    final helper = LocalAgentFixture();
    final vm = await _open(tester, helper);
    await vm.configure(LocalProvider.openai, 'demo', 'test-secret');
    vm.current.draft = '核对文件';
    await vm.send();
    final original = vm.current.operationId;
    helper.event('delta', {'text': '正在查文件。'});
    helper.event('done', {
      'status': 'completed',
      'children': [_child(1)],
    });
    await tester.pumpAndSettle();
    final wake = {
      'conversationId': vm.current.id,
      'taskId': 'task-1',
      'operationId': 'wake-2',
    };
    helper.wakeBeforeAcceptance = wake;
    vm.current.draft = '我的新问题';
    await vm.send();
    helper.pipe.emit({...wake, 'event': 'delta', 'text': '正在整理结果'});
    await tester.pumpAndSettle();
    expect(vm.current.pending?.content, '我的新问题');
    expect(vm.current.draft, '我的新问题');
    expect(vm.current.messages.map((m) => m.text), [
      '核对文件',
      '正在查文件。',
      '正在整理结果',
    ]);
    await vm.cancel(operationId: original);
    expect(helper.cancellations, isEmpty);
    await vm.cancel(operationId: 'wake-2');
    await tester.pumpAndSettle();
    expect(helper.cancellations.single, wake);
    expect(vm.current.running, isFalse);
    expect(vm.current.draft, '我的新问题');
    await vm.send();
    expect(helper.sends.last['operationId'], helper.sends[1]['operationId']);
  });

  testWidgets('重启后无需凭据也能停止未恢复的分工和主回合，取消后可以关闭会话', (tester) async {
    final helper = LocalAgentFixture();
    const id = 'paused';
    const source = {
      'conversationId': id,
      'taskId': 'first',
      'operationId': 'old-op',
    };
    const active = {
      'conversationId': id,
      'taskId': 'second',
      'operationId': 'active',
    };
    helper.conversations[id] = {
      'id': id,
      'status': 'running',
      'updatedAt': 1700000000000,
      'taskId': 'second',
      'operationId': 'active',
      'resumable': true,
      'provider': 'openai',
      'model': 'demo',
      'requiresMcp': false,
      'messages': [
        {'role': 'user', 'text': '查看资料', 'operationId': 'old-op'},
        {
          ...localTurnDetails,
          'role': 'assistant',
          'text': '正在核对。',
          'operationId': 'old-op',
          'taskId': 'first',
          'status': 'completed',
        },
        {'role': 'user', 'text': '继续分析', 'operationId': 'active'},
      ],
      'children': [_child(1, task: 'first', operation: 'old-op')],
    };
    helper.onStop = (request) {
      if (request.containsKey('childId')) {
        helper.pipe.emit({
          ...source,
          'event': 'child',
          'child': _child(1, task: 'first', status: 'cancelled'),
        });
        return {
          'resumable': true,
          'provider': 'gemini',
          'model': 'another',
          'requiresMcp': false,
        };
      }
      helper.pipe.emit({
        ...active,
        ...localTurnDetails,
        'event': 'done',
        'status': 'cancelled',
        'text': '',
      });
      return {'taskIds': []};
    };
    final vm = await _open(tester, helper);
    await vm.select(id);
    await tester.pumpAndSettle();
    expect(vm.current.suspended('first'), isTrue);
    expect(vm.current.suspended('second'), isTrue);
    expect(vm.current.resumeTarget?.model, 'demo');
    await tester.tap(find.byTooltip('停止子任务 1'));
    await tester.pumpAndSettle();
    expect(helper.stoppedChildren.single, {
      'conversationId': id,
      'taskId': 'first',
      'childId': 'worker-1',
    });
    expect(vm.current.children, isEmpty);
    expect(vm.current.resumeTarget?.model, 'another');
    await vm.cancel(operationId: 'active');
    await tester.pumpAndSettle();
    expect(helper.cancellations.single, active);
    expect(vm.current.stopping, isFalse);
    expect(vm.current.hasWork, isFalse);
    expect(vm.error, isNull);
    expect(helper.resumes, isEmpty);
    expect(helper.sends, isEmpty);
    await vm.delete(id);
    expect(helper.conversations, isNot(contains(id)));
  });

  testWidgets('恢复缺少原 MCP 时不自动换连接，可直接取消待汇报任务', (tester) async {
    const source = {
      'conversationId': 'offline',
      'taskId': 'first',
      'operationId': 'old-op',
    };
    final helper = LocalAgentFixture()..resumeFailure = 'mcp_changed';
    helper.conversations['offline'] = {
      'id': 'offline',
      'status': 'idle',
      'updatedAt': 1700000000000,
      'resumable': true,
      'provider': 'openai',
      'model': 'demo',
      'requiresMcp': true,
      'messages': [
        {'role': 'user', 'text': '查看资料', 'operationId': 'old-op'},
        {
          ...source,
          ...localTurnDetails,
          'role': 'assistant',
          'text': '正在核对。',
          'status': 'completed',
        },
      ],
      'children': [
        _child(
          1,
          task: 'first',
          status: 'succeeded',
          reporting: true,
          operation: 'old-op',
        ),
      ],
    };
    helper.onStop = (request) {
      helper.pipe.emit({
        ...source,
        'event': 'child',
        'child': _child(1, task: 'first', status: 'succeeded'),
      });
      return {'taskIds': []};
    };
    final vm = await _open(tester, helper);
    await vm.configure(LocalProvider.openai, 'demo', 'test-secret');
    await vm.select('offline');
    await tester.pumpAndSettle();
    expect(helper.resumes, isEmpty);
    expect(find.text('核对连接'), findsOneWidget);
    await _configureMcp(vm);
    await vm.resume();
    await tester.pumpAndSettle();
    expect(helper.resumes, hasLength(1));
    expect(vm.error?.code, 'mcp_changed');
    expect(find.text('核对连接'), findsOneWidget);
    expect(vm.current.suspended('first'), isTrue);
    await tester.tap(find.byTooltip('取消待汇报的子任务 1'));
    await tester.pumpAndSettle();
    expect(helper.stoppedChildren.single, {
      'conversationId': 'offline',
      'taskId': 'first',
      'childId': 'worker-1',
    });
    expect(vm.current.hasWork, isFalse);
    expect(vm.current.messages.last.text, '正在核对。');
    expect(helper.sends, isEmpty);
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
      'requiresMcp': false,
      'messages': <LocalPayload>[
        {'role': 'user', 'text': '核对资料', 'operationId': 'turn-1'},
        {
          ...localTurnDetails,
          'role': 'assistant',
          'status': 'completed',
          'text': '正在核对。',
          'operationId': 'turn-1',
          'taskId': 'first',
        },
        {'role': 'user', 'text': '核对第二份资料', 'operationId': 'turn-2'},
        {
          ...localTurnDetails,
          'role': 'assistant',
          'status': 'completed',
          'text': '正在查第二份资料。',
          'operationId': 'turn-2',
          'taskId': 'second',
        },
      ],
      'children': [
        _child(1, task: 'first', operation: 'turn-1'),
        _child(2, task: 'second', operation: 'turn-2'),
        _child(
          3,
          task: 'first',
          status: 'succeeded',
          reporting: true,
          operation: 'turn-1',
        ),
      ],
    };
    helper.onResume = () => helper.resumes.length == 1
        ? {
            'resumable': true,
            'provider': 'gemini',
            'model': 'other',
            'requiresMcp': true,
          }
        : {
            'taskIds': ['first', 'second'],
          };
    final vm = await _open(tester, helper);
    await _configureMcp(vm);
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
    final input = find.byKey(const ValueKey('local-agent-input'));
    final send = find.byKey(const ValueKey('agent-composer-send'));
    await tester.enterText(input, '新的问题');
    await tester.pump();
    expect(tester.widget<IconButton>(send).onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await vm.send();
    await tester.pump();
    expect(helper.sends, isEmpty);
    expect(vm.current.pending, isNull);
    expect(vm.current.draft, '新的问题');
    await vm.configure(LocalProvider.gemini, 'other', '');
    await vm.select(id);
    await tester.pumpAndSettle();
    expect(vm.current.resumeTarget, isNull);
    expect(helper.resumes, hasLength(2));
    expect(helper.resumes.last['apiKey'], 'another-key');
    expect(helper.resumes.last['provider'], 'gemini');
    expect(helper.resumes.last['mcp'], {
      'endpoint': 'https://docs.example.com/mcp',
      'readTools': ['read_doc'],
      'token': 'mcp-test-token',
    });
    expect(vm.mcpSelected, isFalse);
    expect(vm.running, isTrue);
    expect(find.text('后台运行中'), findsNWidgets(2));
    expect(find.text('汇报中'), findsOneWidget);
    expect(find.byTooltip('停止子任务 3'), findsNothing);
    helper.onStop = (request) {
      for (final report in [
        _child(1, task: 'first', status: 'cancelled'),
        _child(3, task: 'first', status: 'succeeded'),
      ]) {
        helper.pipe.emit({...request, 'event': 'child', 'child': report});
      }
      return {};
    };
    expect(tester.widget<TextField>(input).controller!.text, '新的问题');
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pump();
    expect(helper.sends.single['text'], '新的问题');
    helper.event('delta', {'text': '新答'});
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('local-stop-batch-first')));
    await tester.pumpAndSettle();
    expect(helper.cancellations.single, {
      'conversationId': id,
      'taskId': 'first',
      'operationId': 'turn-1',
    });
    expect(vm.current.messages.last.text, '新答');
    expect(vm.current.stopping, isFalse);
    expect(vm.current.running, isTrue);
    expect(vm.current.children.keys, ['worker-2']);
    expect(helper.sends.single.containsKey('mcp'), isFalse);
  });

  testWidgets('恢复唤醒后的主回合，保留原答案、审批和追加委派的独立状态', (tester) async {
    final helper = LocalAgentFixture()..commandMode = 'shell';
    const id = 'saved-main';
    const event = {
      'conversationId': id,
      'taskId': 'resumed',
      'operationId': 'active-turn',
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
      'operationId': 'active-turn',
      'waking': true,
      'resumable': true,
      'requiresMcp': false,
      'commandMode': 'shell',
      'provider': 'openai',
      'model': 'demo',
      'messages': [
        {'role': 'user', 'text': '请执行检查', 'operationId': 'initial'},
        {
          ...localTurnDetails,
          'role': 'assistant',
          'text': '已交给后台。',
          'taskId': 'resumed',
          'operationId': 'initial',
          'status': 'completed',
        },
        {
          ...localTurnDetails,
          'role': 'assistant',
          'waking': true,
          'text': '检查',
          'taskId': 'resumed',
          'operationId': 'active-turn',
          'status': 'running',
        },
      ],
      'children': [
        {
          ..._child(1, task: 'resumed', operation: 'active-turn'),
          'steps': [
            {'tool': 'list_files', 'status': 'running'},
          ],
        },
      ],
    };
    helper.onResume = () {
      // The approval and a replayed notification can precede the resume reply.
      helper.pipe.emit({...event, 'event': 'approval', ...approval});
      helper.pipe.emit({...event, 'event': 'wake'});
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
    expect(vm.current.messages.map((m) => m.text), ['请执行检查', '已交给后台。', '检查']);
    await tester.tap(find.text('允许一次'));
    await tester.pump();
    expect(helper.decisions.single, {
      ...event,
      'approvalId': 'new-approval',
      'approved': true,
    });
    helper.pipe.emit({...event, 'event': 'delta', 'text': '成功'});
    helper.pipe.emit({
      ...event,
      'event': 'child',
      'child': _child(2, task: 'resumed'),
    });
    helper.pipe.emit({
      ...event,
      ...localTurnDetails,
      'event': 'done',
      'status': 'completed',
      'text': '检查成功',
      'access': 'execute',
      'commandMode': 'shell',
      'children': [
        _child(1, task: 'resumed', status: 'succeeded'),
        _child(2, task: 'resumed'),
      ],
    });
    await tester.pumpAndSettle();
    expect(vm.current.messages.map((m) => m.text), ['请执行检查', '已交给后台。', '检查成功']);
    expect(vm.current.approval, isNull);
    expect(vm.current.running, isFalse);
    expect(vm.current.children.values.single.taskId, 'resumed');
    expect(vm.running, isTrue);
    expect(helper.decisions, hasLength(1));
    expect(helper.sends, isEmpty);
  });
}

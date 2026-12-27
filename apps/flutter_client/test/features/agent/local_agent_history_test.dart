import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_controller.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_process.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_screen.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_storage.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

import '../../support/local_agent_fixture.dart';

const _id = 'local-project';

LocalPayload _turn(int i, {bool user = false, int? wakeTask}) => {
  if (!user) ...localTurnDetails,
  'operationId': 'op-$i',
  'taskId': 'task-${wakeTask ?? i}',
  'role': user ? 'user' : 'assistant',
  'text': user ? '核对第 $i 份记录' : '已核对第 $i 份记录。' * (1 + i % 9),
  'status': 'completed',
  if (wakeTask != null) 'waking': true,
};

LocalPayload _history() => {
  'id': _id,
  'title': '长对话',
  'status': 'idle',
  'contextUsage': {
    'usedTokens': 25000,
    'meterMaxTokens': 100000,
    'canCompact': true,
  },
  'updatedAt': DateTime.now().millisecondsSinceEpoch,
  'children': <LocalPayload>[],
  'messages': <LocalPayload>[
    for (var i = 1; i <= 67; i++) ...[
      if (i != 41) _turn(i, user: true),
      _turn(i, wakeTask: i == 41 ? 40 : null),
    ],
  ],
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
      'scroll',
      outbox: LocalAgentMemoryOutbox(),
    ),
  );
  addTearDown(vm.dispose);
  await tester.pumpWidget(
    buildWorkspaceShadApp(
      themeMode: ThemeMode.light,
      appBuilder: (_) => MaterialApp(
        theme: workspaceTheme(Brightness.light),
        home: Scaffold(
          body: LocalAgentScreen(controller: vm, onCloud: () {}),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await vm.select(_id);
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

  testWidgets('上滚加载时主任务唤醒，阅读位置不跳，重连保留连续历史与同一任务的多次回答', (tester) async {
    final helper = LocalAgentFixture()..conversations[_id] = _history();
    final vm = await _open(tester, helper);
    final first = vm.current;
    expect(find.byTooltip('上下文窗口 · 25%'), findsOneWidget);
    expect(first.messages, hasLength(59));
    expect(first.beforeOperationId, 'op-38');
    expect(helper.history, isEmpty);
    final scroll = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(const ValueKey('agent-message-stream')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final waiting = helper.waitForHistory = Completer<void>();
    scroll.position.jumpTo(42);
    await tester.pumpAndSettle();
    final anchor = find.byKey(const ValueKey('cmsg:op-39-user'));
    final position = tester.getTopLeft(anchor);
    expect(helper.history.single, {
      'conversationId': _id,
      'beforeOperationId': 'op-38',
    });
    await vm.loadEarlier(first);
    expect(helper.history, hasLength(1));
    const wake = {
      'conversationId': _id,
      'taskId': 'task-40',
      'operationId': 'op-68',
    };
    final done = _turn(68, wakeTask: 40);
    helper.pipe.emit({...wake, 'event': 'wake'});
    helper.pipe.emit({
      ...wake,
      'event': 'done',
      ...done,
      'contextUsage': {
        'usedTokens': 32000,
        'meterMaxTokens': 100000,
        'canCompact': true,
      },
    });
    (helper.conversations[_id]!['messages'] as List).add(done);
    waiting.complete();
    helper.waitForHistory = null;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(anchor).dy, closeTo(position.dy, 1));
    expect(find.byTooltip('上下文窗口 · 32%'), findsOneWidget);
    expect(first.messages.first.operationId, 'op-8');
    expect(first.beforeOperationId, 'op-8');
    expect(first.messages.last.operationId, 'op-68');
    helper.pipe.finish();
    await tester.pumpAndSettle();
    await vm.connect();
    await tester.pumpAndSettle();
    expect(vm.current.beforeOperationId, 'op-8');
    expect(tester.getTopLeft(anchor).dy, closeTo(position.dy, 1));
    await vm.loadEarlier(vm.current);
    await tester.pumpAndSettle();
    final replies = vm.current.messages.where((m) => !m.user);
    expect(replies.map((m) => m.operationId), [
      for (var i = 1; i <= 68; i++) 'op-$i',
    ]);
    expect(replies.where((m) => m.taskId == 'task-40'), hasLength(3));
    expect(vm.current.beforeOperationId, isNull);
    expect(tester.getTopLeft(anchor).dy, closeTo(position.dy, 1));
  });

  test('首页外已收的待发精确对账，后台仍能整组停止，迟到的旧页不串会话', () async {
    final helper = LocalAgentFixture()..conversations[_id] = _history();
    helper.conversations[_id]!['contextUsage'] = {
      'canCompact': false,
      'compactableTurns': 40,
    };
    helper.conversations[_id]!['children'] = [
      {
        'taskId': 'task-1',
        'operationId': 'op-1',
        'childId': 'worker',
        'reporting': false,
        'steps': <LocalPayload>[],
        'ordinal': 1,
        'title': '开始核对',
        'status': 'running',
      },
    ];
    final outbox = LocalAgentMemoryOutbox();
    final storage = LocalAgentStorage(
      'https://test.invalid',
      'pending',
      outbox: outbox,
    );
    await storage.stage(
      const LocalSubmission(
        conversationId: _id,
        operationId: 'op-1',
        content: '核对第 1 份记录',
        workspace: null,
        provider: LocalProvider.openai,
        model: 'demo',
        access: LocalAccess.read,
      ),
    );
    final vm = helper.start(storage);
    addTearDown(vm.dispose);
    await vm.connect();
    expect(outbox.values, isEmpty);
    expect(helper.history, isEmpty);
    final thread = vm.current;
    expect(thread.pending, isNull);
    expect(thread.batchOperation('task-1'), 'op-1');
    expect(vm.canCompact, isFalse);
    helper.onStop = (params) {
      final saved = helper.conversations[_id]!;
      final child = (saved['children'] as List).single as LocalPayload;
      helper.pipe.emit({
        ...params,
        'event': 'child',
        'child': {...child, 'status': 'cancelled'},
      });
      saved['children'] = [];
      saved['contextUsage'] = {'canCompact': true, 'compactableTurns': 40};
      return {};
    };
    await vm.stopBatch('task-1', 'op-1');
    expect(vm.canCompact, isTrue);
    expect(thread.contextUsage?['canCompact'], isTrue);
    expect(helper.cancellations.single['operationId'], 'op-1');
    helper.historyFailure = 'storage_error';
    await vm.loadEarlier(thread);
    expect(thread.historyFailed, isTrue);
    expect(thread.beforeOperationId, 'op-38');
    helper.historyFailure = null;
    final waiting = helper.waitForHistory = Completer<void>();
    final result = vm.loadEarlier(thread);
    await vm.newConversation();
    waiting.complete();
    await result;
    expect(vm.current.messages, isEmpty);
    await vm.select(_id);
    expect(vm.current.beforeOperationId, 'op-38');
    await vm.loadEarlier(vm.current);
    expect(vm.current.beforeOperationId, 'op-8');
    final page = await vm.executionHistory();
    final older = await vm.executionHistory(
      beforeOperationId: page.beforeOperationId,
    );
    expect(page.turns.first.operationId, 'op-38');
    expect(older.turns.last.operationId, 'op-37');
  });

  testWidgets('按钮和 /compact 复用选中的本机模型，允许查看历史，不创建伪消息，失败保留草稿', (tester) async {
    final helper = LocalAgentFixture()..conversations[_id] = _history();
    final vm = await _open(tester, helper);
    await vm.configure(LocalProvider.openai, 'demo', 'test-secret');
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('local-agent-input'));
    await tester.enterText(input, '下次继续核对');
    await tester.pumpAndSettle();
    final waiting = helper.waitForCompaction = Completer<void>();
    await tester.tap(find.byTooltip('压缩上下文').first);
    await tester.pumpAndSettle();
    expect(find.text('正在压缩上下文…'), findsOneWidget);
    final request = helper.compactions.single;
    expect(request['operationId'], matches(r'^[a-f0-9-]{36}$'));
    expect(request['model'], 'demo');
    expect(request['conversationId'], _id);
    expect(request, isNot(contains('instruction')));
    await vm.loadEarlier(vm.current);
    expect(vm.current.beforeOperationId, 'op-8');
    waiting.complete();
    await tester.pumpAndSettle();
    expect(vm.current.draft, '下次继续核对');
    expect(find.byTooltip('上下文窗口 · 12%'), findsOneWidget);
    final messages = vm.current.messages.length;
    helper.compactFailure = 'history_too_short';
    await tester.enterText(input, '/compact 保留进度');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agent-composer-send')));
    await tester.pumpAndSettle();
    expect(helper.compactions.last['instruction'], '保留进度');
    expect(vm.current.draft, '/compact 保留进度');
    expect(vm.error?.code, 'history_too_short');
    helper.compactFailure = null;
    await tester.tap(find.byKey(const ValueKey('agent-composer-send')));
    await tester.pumpAndSettle();
    expect(vm.current.draft, isEmpty);
    expect(vm.current.messages, hasLength(messages));
    expect(helper.sends, isEmpty);
    await tester.tap(find.byKey(const ValueKey('agent-context-meter-button')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('agent-session-usage-footer')),
      findsNothing,
    );
    await tester.tap(
      find.byKey(const ValueKey('agent-context-meter-compact-shortcut')),
    );
    await tester.pumpAndSettle();
    expect(vm.current.draft, '/compact ');
    expect(helper.compactions, hasLength(3));
  });

  testWidgets('压缩只占用发起会话，其他会话仍可审批和停止，切换项目不能重启进程', (tester) async {
    final helper = LocalAgentFixture()..conversations[_id] = _history();
    final vm = await _open(tester, helper);
    await vm.configure(LocalProvider.openai, 'demo', 'test-secret');
    await vm.newConversation();
    final active = vm.current;
    active.draft = '请记住我的偏好';
    await vm.send();
    helper.event('approval', {
      'tool': 'memory',
      'approvalId': 'approval-1',
      'preview': '记住本机偏好',
    });
    await tester.pumpAndSettle();
    expect(active.approval, isNotNull);
    await vm.select(_id);
    await tester.pumpAndSettle();
    final waiting = helper.waitForCompaction = Completer<void>();
    final compacted = vm.current;
    await tester.tap(find.byTooltip('压缩上下文').first);
    await tester.pumpAndSettle();
    expect(helper.compactions, hasLength(1));
    expect(vm.compacting, isTrue);
    expect(vm.canCompact, isFalse);
    expect(compacted.canStartTurn, isFalse);
    await vm.select(active.id);
    await tester.pumpAndSettle();
    expect(vm.current, same(active));
    expect(vm.compacting, isFalse);
    await tester.tap(find.text('允许一次'));
    await tester.pumpAndSettle();
    expect(helper.decisions.single['conversationId'], active.id);
    await tester.tap(find.byTooltip('停止本机任务'));
    await tester.pumpAndSettle();
    expect(helper.cancellations.single['conversationId'], active.id);
    expect(active.running, isFalse);
    expect(vm.running, isTrue);
    await vm.newConversation();
    await vm.chooseWorkspace(pick: () async => fail('压缩期间不能重新启动执行器'));
    expect(vm.error?.code, 'busy');
    expect(helper.processes, hasLength(1));
    await vm.select(_id);
    expect(vm.current, same(compacted));
    expect(vm.compacting, isTrue);
    await vm.newConversation();
    vm.current.draft = '下一段对话';
    waiting.complete();
    await tester.pumpAndSettle();
    expect(vm.current.draft, '下一段对话');
    expect(vm.current.contextUsage, isNull);
    expect(find.textContaining('已压缩 21 轮'), findsNothing);
    expect(compacted.contextUsage?['usedTokens'], 12000);
    expect(vm.running, isFalse);
    await vm.chooseWorkspace(pick: () async => '/tmp/test');
    expect(helper.processes, hasLength(2));
  });

  testWidgets('压缩回执超时后管道仍可用，晚到回执只更新原会话，不重复发起压缩', (tester) async {
    final helper = LocalAgentFixture()..conversations[_id] = _history();
    final vm = await _open(tester, helper);
    await vm.configure(LocalProvider.openai, 'demo', 'test-secret');
    final waiting = helper.waitForCompaction = Completer<void>();
    final original = vm.current;
    const command = '/compact 保留日期';
    original.draft = command;
    final pending = vm.compact(instruction: '保留日期', command: command);
    await tester.pumpAndSettle();
    await vm.newConversation();
    final other = vm.current;
    other.draft = '查询最新进度';
    await vm.send();
    await tester.pump(const Duration(minutes: 3, seconds: 1));
    expect(await pending, isNull);
    expect(vm.ready, isTrue);
    expect(vm.error, isNull);
    expect(vm.current, same(other));
    helper.event('delta', {'text': '确认中'});
    await tester.pumpAndSettle();
    expect(other.messages.last.text, '确认中');
    await vm.select(_id);
    expect(vm.error?.code, 'compact_timeout');
    expect(vm.current.draft, command);
    expect(vm.canCompact, isFalse);
    await vm.compact();
    expect(helper.compactions, hasLength(1));
    await vm.select(other.id);
    waiting.complete();
    await tester.pumpAndSettle();
    expect(vm.current, same(other));
    expect(vm.error, isNull);
    expect(other.contextUsage, isNull);
    expect(original.draft, isEmpty);
    expect(original.contextUsage?['usedTokens'], 12000);
    expect(helper.processes, hasLength(1));
    await vm.cancel();
    expect(helper.cancellations.single['conversationId'], other.id);
  });

  testWidgets('压缩中管道真正断开，重连核对同一会话，保留草稿且不重放', (tester) async {
    final helper = LocalAgentFixture()..conversations[_id] = _history();
    final vm = await _open(tester, helper);
    await vm.configure(LocalProvider.openai, 'demo', 'test-secret');
    helper.waitForCompaction = Completer<void>();
    vm.current.draft = '/compact';
    final pending = vm.compact(command: '/compact');
    await tester.pumpAndSettle();
    helper.pipe.finish();
    await tester.pumpAndSettle();
    expect(await pending, isNull);
    expect(vm.ready, isFalse);
    expect(vm.error?.code, 'disconnected');
    expect(vm.compacting, isFalse);
    await vm.connect();
    await tester.pumpAndSettle();
    expect(vm.ready, isTrue);
    expect(vm.current.id, _id);
    expect(vm.current.draft, '/compact');
    expect(vm.canCompact, isTrue);
    expect(helper.compactions, hasLength(1));
    expect(helper.processes, hasLength(2));
  });
}

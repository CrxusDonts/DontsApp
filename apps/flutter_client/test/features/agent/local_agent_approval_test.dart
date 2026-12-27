import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_screen.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_storage.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_thread.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

import '../../support/local_agent_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('冷启动列表提示未打开的待审批和待恢复对话，选中后只以实时状态为准', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    DaMotion.disableContinuousAnimations = true;
    addTearDown(() => DaMotion.disableContinuousAnimations = false);
    tester.view.physicalSize = const Size(1120, 830);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final helper = LocalAgentFixture();
    final vm = helper.start(
      LocalAgentStorage(
        'https://test.invalid',
        'cold-list',
        outbox: LocalAgentMemoryOutbox(),
      ),
    );
    addTearDown(vm.dispose);
    final today = DateTime.now();
    final yesterday = DateTime(today.year, today.month, today.day - 1, 23, 59);
    for (final id in ['approval', 'task']) {
      helper.conversations[id] = {
        'id': id,
        'title': id == 'approval' ? '准备写入' : '整理资料',
        'updatedAt':
            (id == 'approval' ? today : yesterday).millisecondsSinceEpoch,
        'attention': [
          {'kind': id, 'taskId': 'task-$id'},
        ],
        'status': id == 'approval' ? 'awaiting_approval' : 'running',
        'taskId': 'task-$id',
        'operationId': 'op-$id',
        'provider': 'openai',
        'model': 'demo',
        'resumable': true,
        'requiresMcp': false,
        'messages': [
          {'role': 'user', 'operationId': 'op-$id', 'text': '未展开的正文'},
        ],
        'children': [],
      };
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: workspaceTheme(Brightness.light),
        home: LocalAgentScreen(controller: vm, onCloud: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(vm.awaitingApproval, isTrue);
    expect(vm.running, isFalse);
    expect(find.text('待确认'), findsOneWidget);
    expect(find.text('待恢复').hitTestable(), findsOneWidget);
    expect(find.text('未展开的正文'), findsNothing);
    expect(helper.opened, isEmpty);
    expect(helper.resumes, isEmpty);
    await tester.tap(find.text('待确认'));
    await tester.pumpAndSettle();
    expect(helper.opened, ['approval']);
    expect(vm.current.approval, isNull);
    expect(find.textContaining('任务待审批'), findsOneWidget);
    expect(find.text('允许一次'), findsNothing);
    helper.onStop = (params) {
      helper.pipe.emit({
        ...params,
        ...localTurnDetails,
        'event': 'done',
        'text': '',
        'status': 'cancelled',
      });
      return {'taskIds': []};
    };
    await vm.cancel();
    await vm.newConversation();
    await tester.pumpAndSettle();
    expect(vm.awaitingApproval, isFalse);
    expect(find.text('待确认'), findsNothing);
    expect(find.text('待恢复'), findsOneWidget);
    await tester.tap(find.text('待恢复'));
    await tester.pumpAndSettle();
    expect(helper.opened, ['approval', 'task']);
    expect(vm.current.resumeTarget?.model, 'demo');
    expect(find.text('待恢复'), findsOneWidget);
    expect(helper.resumes, isEmpty);
    expect(helper.decisions, isEmpty);
    helper.onResume = () => {
      'taskIds': ['task-task'],
    };
    await vm.configure(LocalProvider.openai, 'demo', 'test-credential');
    await tester.pumpAndSettle();
    expect(helper.resumes.single['conversationId'], 'task');
    expect(vm.running, isTrue);
    expect(find.text('待恢复'), findsNothing);
    expect(find.byTooltip('处理中'), findsOneWidget);
  });

  testWidgets('待审命令中断后绑定原项目和模型才可操作，未获授权仍可停止', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    DaMotion.disableContinuousAnimations = true;
    addTearDown(() => DaMotion.disableContinuousAnimations = false);
    tester.view.physicalSize = const Size(1120, 830);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final helper = LocalAgentFixture()..commandMode = 'shell';
    final vm = helper.start(
      LocalAgentStorage(
        'https://test.invalid',
        'approval',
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
    const workspace = '/tmp/授权项目';
    final identity = helper.workspaceIdentity;
    await vm.configure(LocalProvider.openai, 'demo', 'test-credential');
    await vm.chooseWorkspace(pick: () async => workspace);
    vm.setAccess(LocalAccess.execute);
    vm.current.draft = '写入项目检查结果';
    await vm.send();
    final id = vm.current.id;
    final task = vm.current.taskId!;
    final operation = vm.current.operationId!;
    final target = {
      'conversationId': id,
      'taskId': task,
      'operationId': operation,
    };
    const approval = {
      'tool': 'execute',
      'path': '.',
      'commandMode': 'shell',
      'approvalId': 'approval-1',
      'preview': 'echo approved > result.txt',
    };
    final saved = helper.conversations[id]!;
    final approve = find.text('允许一次');
    Future<void> interrupt() async {
      saved.addAll({
        'status': 'awaiting_approval',
        'resumable': true,
        'provider': 'openai',
        'model': 'demo',
        'requiresMcp': false,
        'commandMode': 'shell',
        'taskId': task,
        'operationId': operation,
      });
      helper.pipe.finish();
      await tester.pumpAndSettle();
      expect(vm.ready, isFalse);
      expect(vm.current.approval, isNull);
      expect(approve, findsNothing);
    }

    helper.event('approval', approval);
    await tester.pumpAndSettle();
    final stale = vm.current.approval!;
    expect(stale.preview, approval['preview']);
    expect(approve, findsOneWidget);
    await interrupt();

    // A pre-authorization snapshot cannot grant access, even if a stale
    // transport supplied the preview. Only the newly bound host may emit it.
    final snapshot = LocalThread.read({...saved, 'approval': approval});
    snapshot.acceptResume({
      'taskIds': [task],
    });
    expect(snapshot.approval, isNull);

    helper.workspaceIdentity = 'different-folder-at-same-path';
    await vm.connect();
    await tester.pumpAndSettle();
    expect(vm.current.workspaceIssue?.code, 'workspace_mismatch');
    expect(vm.awaitingApproval, isTrue);
    expect(find.textContaining('任务待审批'), findsOneWidget);
    expect(helper.resumes, isEmpty);
    expect(approve, findsNothing);

    await vm.configure(LocalProvider.gemini, 'other', 'another-credential');
    helper.workspaceIdentity = identity;
    await vm.chooseWorkspace(pick: () async => workspace);
    await tester.pumpAndSettle();
    expect(vm.current.workspaceIssue, isNull);
    expect(find.textContaining('恢复任务需要原模型'), findsOneWidget);
    expect(helper.resumes, isEmpty);
    expect(vm.current.approval, isNull);

    final binding = Completer<Map<String, dynamic>>();
    helper.onResume = () {
      helper.event('approval', approval);
      return binding.future;
    };
    final resume = vm.configure(LocalProvider.openai, 'demo', '');
    await tester.pumpAndSettle();
    expect(helper.resumes.single, {
      'conversationId': id,
      'workspace': workspace,
      'workspaceIdentity': identity,
      'provider': 'openai',
      'model': 'demo',
      'apiKey': 'test-credential',
    });
    expect(vm.current.approval, isNull);
    expect(approve, findsNothing);
    expect(helper.decisions, isEmpty);

    binding.complete({
      'taskIds': [task],
    });
    await resume;
    await tester.pumpAndSettle();
    expect(vm.current.approval!.preview, approval['preview']);
    expect(approve, findsOneWidget);
    await vm.decide(stale, true);
    await vm.decide(stale, false);
    expect(helper.decisions, isEmpty);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    expect(helper.decisions.single, {
      ...target,
      'approvalId': 'approval-1',
      'approved': true,
    });
    expect(vm.awaitingApproval, isFalse);

    // A different pending request can still be cancelled if its original
    // credentials were removed. No send, approval or resume is replayed.
    helper.event('approval', {
      ...approval,
      'approvalId': 'approval-2',
      'preview': 'cat result.txt',
    });
    await tester.pumpAndSettle();
    expect(approve, findsOneWidget);
    await interrupt();
    await vm.forget(LocalProvider.openai);
    await vm.connect();
    await tester.pumpAndSettle();
    expect(vm.current.suspended(task), isTrue);
    expect(vm.current.approval, isNull);
    helper.onStop = (params) {
      helper.pipe.emit({
        ...params,
        ...localTurnDetails,
        'event': 'done',
        'text': '',
        'status': 'cancelled',
        'access': 'execute',
        'commandMode': 'shell',
      });
      return {'taskIds': <String>[]};
    };
    final stop = find.byKey(const ValueKey('agent-composer-stop'));
    await tester.ensureVisible(stop);
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(helper.cancellations.single, target);
    expect(helper.sends, hasLength(1));
    expect(helper.resumes, hasLength(1));
    expect(helper.decisions, hasLength(1));
    expect(vm.current.hasWork, isFalse);
    expect(vm.awaitingApproval, isFalse);
    expect(vm.current.failure?.code, 'cancelled');
  });
}

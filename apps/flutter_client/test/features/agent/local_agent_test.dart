import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/agent/agent_interactive_card.dart';
import 'package:dontsapp_client/features/agent/agent_location.dart';
import 'package:dontsapp_client/features/agent/agent_markdown_view.dart';
import 'package:dontsapp_client/features/agent/agent_submission_store.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_controller.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_process.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_screen.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_storage.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

import '../../support/agent_interactive_fixture.dart';
import '../../support/local_agent_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    DaMotion.disableContinuousAnimations = true;
  });
  tearDown(() => DaMotion.disableContinuousAnimations = false);

  testWidgets('本机项目对话在原端收发、审批、停止，重开历史后仍绑定原目录', (tester) async {
    tester.view.physicalSize = const Size(1120, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final helper = LocalAgentFixture();
    final outbox = LocalAgentMemoryOutbox();
    final storage = LocalAgentStorage('http://localhost', 'me', outbox: outbox);
    final vm = helper.start(storage);
    var switched = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: workspaceTheme(Brightness.light),
        home: LocalAgentScreen(controller: vm, onCloud: () => switched = true),
      ),
    );
    await tester.pumpAndSettle();
    expect(vm.available, isTrue);
    await tester.tap(find.text('设置本机模型'));
    await tester.pumpAndSettle();
    const model = ValueKey('local-agent-model');
    const secret = ValueKey('local-agent-key');
    expect(tester.widget<TextField>(find.byKey(secret)).obscureText, isTrue);
    String selectedModel() =>
        tester.widget<TextField>(find.byKey(model)).controller!.text;
    expect(selectedModel(), 'gpt-6.2-sol');
    await tester.tap(find.text('Gemini'));
    await tester.pumpAndSettle();
    expect(selectedModel(), 'gemini-4-hydrogen');
    await tester.tap(find.text('GPT Responses'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(model), 'test-model');
    await tester.enterText(find.byKey(secret), 'test-secret');
    await tester.tap(find.text('保存并使用'));
    await tester.pumpAndSettle();
    expect(vm.models.model, 'test-model');
    await vm.chooseWorkspace(pick: () async => '/tmp/示例 项目');
    await tester.pumpAndSettle();
    expect(helper.processes, hasLength(2));
    expect(await helper.processes.first.exitCode, 0);
    expect(vm.current.access, LocalAccess.read);
    expect(find.textContaining('当前环境不支持隔离命令'), findsOneWidget);
    helper.probeFailure = 'workspace_unavailable';
    await vm.chooseWorkspace(pick: () async => '/tmp/不可访问');
    await tester.pumpAndSettle();
    expect(vm.available, isTrue);
    expect(find.textContaining('无法访问项目'), findsOneWidget);
    expect(vm.current.workspace, '/tmp/示例 项目');
    helper.probeFailure = null;
    vm.setAccess(LocalAccess.execute);
    expect(vm.current.access, LocalAccess.read);
    vm.setAccess(LocalAccess.edit);
    expect(vm.current.access, LocalAccess.edit);
    helper.execute = true;
    await vm.chooseWorkspace(pick: () async => '/tmp/示例 项目');
    vm.setAccess(LocalAccess.execute);
    await tester.pumpAndSettle();
    expect(find.textContaining('可修改或删除项目文件'), findsOneWidget);
    expect(find.textContaining('停止不会撤销已有修改'), findsNothing);
    const input = ValueKey('local-agent-input');
    await tester.enterText(find.byKey(input), '查看并修改\n项目说明');
    await tester.pump();
    expect(vm.current.draft, isNotEmpty);
    await tester.tap(find.byKey(const ValueKey('agent-composer-send')));
    await tester.pumpAndSettle();
    final conversation = vm.current.id;
    expect(helper.sends.single['workspace'], '/tmp/示例 项目');
    expect(helper.sends.single['workspaceIdentity'], helper.workspaceIdentity);
    expect(helper.sends.single['access'], 'execute');
    expect(helper.sends.single['commandMode'], 'shell');
    expect(helper.sends.single['provider'], 'openai');
    expect(helper.sends.single['apiKey'], 'test-secret');
    expect(helper.sends.single.containsKey('content'), isFalse);
    expect(outbox.values, isEmpty);
    helper.event('activity', {'action': 'read_file'});
    await tester.pumpAndSettle();
    expect(find.text('读取文件'), findsOneWidget);
    helper.event('delta', {'text': '正在检查'});
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AgentMarkdownView>(find.byType(AgentMarkdownView))
          .isStreaming,
      isTrue,
    );
    helper.event('approval', {
      'approvalId': 'write-1',
      'tool': 'edit_file',
      'path': 'README.md',
      'preview': '-before\n+after',
    });
    await tester.pumpAndSettle();
    expect(find.text('README.md'), findsOneWidget);
    final approval = vm.current.approval!;
    await tester.tap(find.text('拒绝'));
    await tester.pumpAndSettle();
    expect(helper.decisions.single['approved'], isFalse);
    helper.event('approval', {
      'approvalId': 'cmd-2',
      'tool': 'execute',
      'path': '.',
      'commandMode': 'shell',
      'preview': 'cat README.md | grep missing',
    });
    await tester.pumpAndSettle();
    expect(find.text('完整命令 · /bin/sh'), findsOneWidget);
    expect(find.text('.'), findsNothing);
    vm.newConversation();
    await tester.pumpAndSettle();
    expect(find.text('允许一次'), findsNothing);
    await vm.chooseWorkspace(pick: () async => '/tmp/other');
    expect(vm.error?.code, 'busy');
    await vm.select(conversation);
    await tester.pumpAndSettle();
    await vm.decide(approval, true);
    expect(helper.decisions, hasLength(1));
    await tester.tap(find.text('允许一次'));
    await tester.pumpAndSettle();
    expect(helper.decisions.last, {
      'conversationId': conversation,
      'approvalId': 'cmd-2',
      'approved': true,
    });
    helper.event('reset', {'text': '检查'});
    helper.event('delta', {'text': '完成'});
    helper.event('done', {
      'status': 'completed',
      'steps': [
        {
          'tool': 'search_files',
          'path': 'src',
          'status': 'completed',
          'output': '不应展示的原文',
        },
        for (var i = 0; i < 3; i++)
          {'tool': 'read_file', 'path': 'README.md', 'status': 'completed'},
      ],
      'requests': 3,
      'settled': 2,
      'effects': [
        {'state': 'denied', 'tool': 'edit_file', 'path': 'README.md'},
        {
          'state': 'resolved',
          'tool': 'execute',
          'path': '.',
          'status': 'failed',
          'command': {'exitCode': 1, 'code': 'command_failed'},
        },
      ],
      'usage': {'inputTokens': 202, 'outputTokens': 7, 'cachedTokens': 4},
    });
    await tester.pumpAndSettle();
    final answer = tester.widget<AgentMarkdownView>(
      find.byType(AgentMarkdownView),
    );
    expect(answer.data, '检查完成');
    expect(answer.isStreaming, isFalse);
    expect(vm.current.access, LocalAccess.read);
    await tester.tap(find.text('已批准 · Shell 命令 1 次失败 · 请核对项目文件'));
    await tester.pumpAndSettle();
    expect(
      find.text('GPT Responses · test-model · 可执行 · 隔离 Shell（/bin/sh）'),
      findsOneWidget,
    );
    expect(find.textContaining('退出码 1'), findsOneWidget);
    expect(find.text('搜索文件 · src'), findsOneWidget);
    expect(find.text('读取文件 · README.md · 3 次'), findsOneWidget);
    expect(find.textContaining('不应展示的原文'), findsNothing);
    expect(find.text('已拒绝'), findsOneWidget);
    expect(find.text('已失败'), findsOneWidget);
    expect(find.textContaining('已结算 2/3'), findsOneWidget);
    Navigator.of(tester.element(find.text('已拒绝'))).pop();
    await tester.pumpAndSettle();
    await vm.chooseWorkspace(pick: () async => '/tmp/other');
    expect(vm.error?.code, 'workspace_mismatch');
    expect(vm.current.workspace, '/tmp/示例 项目');
    vm.newConversation();
    await tester.pumpAndSettle();
    expect(vm.current.workspace, isNull);
    expect(vm.current.access, LocalAccess.read);
    helper.probeFailure = 'workspace_unavailable';
    await tester.tap(find.byKey(ValueKey('agent-conv-tile-$conversation')));
    await tester.pumpAndSettle();
    expect(vm.current.id, conversation);
    expect(vm.current.messages.last.text, '检查完成');
    expect(find.text('已批准 · Shell 命令 1 次失败 · 请核对项目文件'), findsOneWidget);
    expect(find.textContaining('无法访问项目'), findsOneWidget);
    helper.probeFailure = null;
    await vm.chooseWorkspace(pick: () async => '/tmp/示例 项目');
    await tester.pumpAndSettle();
    expect(vm.current.workspaceIssue, isNull);
    expect(vm.current.access, LocalAccess.read);
    await tester.enterText(find.byKey(input), '再检查一次');
    await tester.pump();
    expect(vm.current.draft, isNotEmpty);
    await tester.tap(find.byKey(const ValueKey('agent-composer-send')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agent-composer-stop')));
    await tester.pumpAndSettle();
    expect(vm.current.failure?.code, 'cancelled');
    expect(find.text('已批准 · Shell 命令 1 次失败 · 请核对项目文件'), findsNothing);
    await vm.delete(conversation);
    await tester.pumpAndSettle();
    expect(vm.conversations, isEmpty);
    expect(helper.conversations, isEmpty);
    expect(switched, isFalse);
    await tester.tap(find.byTooltip('本机模型'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byKey(secret)).controller?.text,
      isEmpty,
    );
    await tester.enterText(find.byKey(secret), 'unsaved-secret');
    vm.dispose();
    await tester.pumpAndSettle();
    expect(find.byKey(secret), findsNothing);
    expect(switched, isFalse);
    await tester.pumpWidget(const SizedBox());
    expect(await helper.pipe.exitCode, 0);
  });

  testWidgets('助手完成后才显示交互演示，未执行修改的事实与追问始终属于本机原对话', (tester) async {
    tester.view.physicalSize = const Size(1150, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final helper = LocalAgentFixture();
    final vm = helper.start(
      LocalAgentStorage(
        'https://test.invalid',
        'me',
        outbox: LocalAgentMemoryOutbox(),
      ),
    );
    await vm.configure(LocalProvider.gemini, 'demo', 'test-secret');
    await tester.pumpWidget(
      MaterialApp(
        theme: workspaceTheme(Brightness.dark),
        home: LocalAgentScreen(controller: vm, onCloud: () => fail('不得自动切换')),
      ),
    );
    await tester.pumpAndSettle();
    await vm.chooseWorkspace(pick: () async => '/tmp/project');
    vm.setAccess(LocalAccess.edit);
    vm.current.draft = interactiveAnswerFixture();
    await vm.send();
    await tester.pumpAndSettle();
    expect(find.byType(AgentInteractiveCard), findsNothing);
    helper.event('activity', {'action': 'show_interactive'});
    await tester.pumpAndSettle();
    expect(find.text('生成交互演示'), findsOneWidget);
    helper.event('delta', {'text': interactiveAnswerFixture()});
    await tester.pumpAndSettle();
    expect(find.byType(AgentInteractiveCard), findsNothing);
    helper.event('done', {'status': 'completed'});
    await tester.pumpAndSettle();
    expect(find.byType(AgentInteractiveCard), findsOneWidget);
    final noWrite = find.text('本轮未执行文件修改或命令');
    expect(noWrite, findsOneWidget);
    final first = helper.sends.single;
    await vm.newConversation();
    await tester.pumpAndSettle();
    expect(noWrite, findsNothing);
    await vm.select(first['conversationId'] as String);
    await tester.pumpAndSettle();
    expect(noWrite, findsOneWidget);
    await tester.ensureVisible(find.text('服务重启'));
    await tester.tap(find.text('服务重启'));
    await tester.pumpAndSettle();
    final follow = find.text('按这个情况追问');
    await tester.ensureVisible(follow);
    await tester.tap(follow);
    await tester.pumpAndSettle();
    expect(vm.current.draft, contains('服务重启'));
    expect(helper.sends, hasLength(1));
    await vm.send();
    helper.pipe.emit({
      'event': 'done',
      'status': 'completed',
      'operationId': first['operationId'],
      'taskId': 'task-1',
      'conversationId': first['conversationId'],
      'access': 'edit',
      'effects': [],
    });
    await tester.pumpAndSettle();
    expect(vm.current.running, isTrue);
    expect(noWrite, findsNothing);
    helper.event('delta', {'text': interactiveAnswerFixture()});
    await vm.cancel();
    await tester.pumpAndSettle();
    expect(vm.current.messages.last.completed, isFalse);
    expect(noWrite, findsNothing);
    expect(vm.current.failure?.code, 'cancelled');
    final expand = find.byTooltip('展开交互演示');
    await Scrollable.ensureVisible(tester.element(expand), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭交互演示'), findsOneWidget);
    vm.dispose();
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭交互演示'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('回执丢失只核对原端，重启不自动补发，钥匙串与待发文件隔离账号和服务地址', () async {
    final route = readAgentLocation(
      Uri.parse('/agent?view=local&conversation=sensitive'),
    );
    expect(route.view, AgentView.local);
    expect(agentLocationPath(route), '/agent?view=local');
    final directory = await Directory.systemTemp.createTemp(
      'donts-local-agent-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final outbox = LocalAgentSubmissionStore(
      supportDirectory: () async => directory,
    );
    final storage = LocalAgentStorage(
      'https://test.invalid',
      'me',
      outbox: outbox,
    );
    final helper = LocalAgentFixture();
    var vm = helper.start(storage);
    await vm.connect();
    await vm.configure(LocalProvider.gemini, 'test-gemini', 'test-secret');
    vm.current.draft = '核对项目';
    helper.drop = LocalAgentReplyLoss.afterCommit;
    await vm.send();
    expect(vm.ready, isFalse);
    final original = helper.sends.single;
    expect(original['provider'], 'gemini');
    expect(original['access'], 'read');
    expect(original['workspace'], isNull);
    expect(original.containsKey('workspaceIdentity'), isFalse);
    expect(
      (await storage.pending()).single['operationId'],
      original['operationId'],
    );
    for (final other in [
      LocalAgentStorage('https://test.invalid', 'other', outbox: outbox),
      LocalAgentStorage('https://other.invalid', 'me', outbox: outbox),
    ]) {
      expect((await other.models()).names, isEmpty);
      expect(await other.pending(), isEmpty);
    }
    await for (final file
        in directory.list(recursive: true).where((entry) => entry is File)) {
      expect(
        await (file as File).readAsString(),
        isNot(contains('test-secret')),
      );
    }
    vm.dispose();
    vm = helper.start(storage);
    await vm.connect();
    expect(await storage.pending(), isEmpty);
    expect(helper.sends, hasLength(1));
    expect(vm.current.failure?.code, 'outcome_unknown');
    expect(vm.current.messages.single.text, '核对项目');
    vm.current.draft = '继续核对';
    helper.drop = LocalAgentReplyLoss.beforeCommit;
    await vm.send();
    final lost = helper.sends.last;
    await storage.stage(
      LocalSubmission.read({...original, 'content': original['text']}),
    );
    await vm.connect();
    expect(helper.sends, hasLength(2));
    expect(vm.current.pending?.operationId, lost['operationId']);
    expect(vm.current.draft, '继续核对');
    await vm.send();
    expect(helper.sends.last['operationId'], lost['operationId']);
    expect(await storage.pending(), isEmpty);
    await vm.forget(LocalProvider.gemini);
    vm.dispose();
    expect(vm.conversations, isEmpty);
    expect(await helper.pipe.exitCode, 0);
    const damaged = 'damaged';
    helper.conversations[damaged] = {
      'id': damaged,
      'title': '无法打开的会话',
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
      'unavailable': true,
    };
    await storage.stage(
      LocalSubmission.read({
        ...original,
        'conversationId': damaged,
        'content': '仍待核对',
      }),
    );
    vm = helper.start(storage);
    await vm.connect();
    expect(vm.available, isTrue);
    expect(vm.conversations, hasLength(2));
    await vm.select(damaged);
    expect(vm.error?.code, 'storage_error');
    expect(vm.current.id, isNot(damaged));
    await vm.delete(damaged);
    expect(vm.error?.code, 'storage_error');
    expect(helper.conversations, contains(damaged));
    expect((await storage.pending()).single['content'], '仍待核对');
    await vm.select(original['conversationId'] as String);
    expect(vm.error, isNull);
    expect(vm.models.model, isNull);
    expect(vm.current.messages, hasLength(2));
    vm.dispose();
  });

  test('重新打开未确认的命令时，原管道授权不能升级到 Shell，旧版待发须改回草稿', () async {
    final outbox = LocalAgentMemoryOutbox();
    final helper = LocalAgentFixture()..execute = true;
    helper.conversations['saved'] = {
      'id': 'saved',
      'status': 'idle',
      'updatedAt': 10,
      'messages': [
        {'role': 'user', 'operationId': 'old', 'text': '读取项目'},
        {
          'role': 'assistant',
          'operationId': 'old',
          'text': '查询失败',
          'status': 'completed',
          'access': 'execute',
          'commandMode': 'pipeline',
          'effects': [
            {
              'tool': 'execute',
              'state': 'resolved',
              'status': 'failed',
              'command': {'exitCode': 1, 'failedStage': 2},
            },
          ],
        },
      ],
    };
    final storage = LocalAgentStorage(
      'https://test.invalid',
      'mode',
      outbox: outbox,
    );
    final vm = helper.start(storage);
    addTearDown(vm.dispose);
    await vm.connect();
    await vm.select('saved');
    final report = vm.current.latest!;
    expect(report.model, '可执行 · 只读文本命令');
    expect(report.effects.single.diagnostic, '第 2 段 · 退出码 1');
    expect(report.checkShellFiles, isFalse);
    await vm.newConversation();
    await vm.configure(LocalProvider.openai, 'demo', 'test-secret');
    await vm.chooseWorkspace(pick: () async => '/tmp/项目');
    vm.setAccess(LocalAccess.execute);
    vm.current.draft = '检查项目';
    helper.drop = LocalAgentReplyLoss.beforeCommit;
    await vm.send();
    expect(outbox.values.values.single['commandMode'], 'shell');
    // A pre-upgrade pending operation keeps the original command scope.
    outbox.values.values.single['commandMode'] = 'pipeline';
    await vm.connect();
    expect(vm.current.commandBlocked, isTrue);
    await vm.send();
    expect(vm.error?.code, 'command_unavailable');
    outbox.values.values.single.remove('commandMode');
    helper.pipe.finish();
    await Future<void>.delayed(Duration.zero);
    await vm.connect();
    expect(vm.current.commandBlocked, isTrue);
    await vm.send();
    expect(helper.sends, hasLength(1));
    await vm.editPending();
    expect(vm.current.access, LocalAccess.read);
    await vm.send();
    expect(helper.sends.last['access'], 'read');
    expect(helper.sends.last, isNot(contains('commandMode')));
    expect(outbox.values, isEmpty);
  });

  test('同名目录替换不能改变待发授权，旧版待发须重新选择，丢失回执后只核对', () async {
    final outbox = LocalAgentMemoryOutbox();
    final helper = LocalAgentFixture();
    final storage = LocalAgentStorage(
      'https://test.invalid',
      'me',
      outbox: outbox,
    );
    final vm = helper.start(storage);
    addTearDown(vm.dispose);
    await vm.connect();
    await vm.configure(LocalProvider.openai, 'demo', 'test-secret');
    const path = '/tmp/项目';
    final selected = helper.workspaceIdentity;
    await vm.chooseWorkspace(pick: () async => path);
    vm.setAccess(LocalAccess.edit);
    vm.current.draft = '更新说明';
    helper.workspaceIdentity = 'replacement';
    await vm.send();
    expect(vm.error?.code, 'workspace_mismatch');
    final first = helper.sends.single;
    expect(first['workspaceIdentity'], selected);
    expect(outbox.values.values.single['workspaceIdentity'], selected);
    await vm.chooseWorkspace(pick: () async => path);
    expect(vm.error?.code, 'workspace_mismatch');
    expect(vm.current.pending?.workspaceIdentity, selected);
    helper.pipe.finish();
    await Future<void>.delayed(Duration.zero);
    await vm.connect();
    expect(vm.current.workspaceIssue?.code, 'workspace_mismatch');
    await vm.send();
    expect(helper.sends, hasLength(1));

    // Simulate a pre-v2 record from the same account. Only picking the
    // project again may authorize this pending operation.
    helper.workspaceIdentity = selected;
    outbox.values.values.single.remove('workspaceIdentity');
    helper.pipe.finish();
    await Future<void>.delayed(Duration.zero);
    await vm.connect();
    await vm.send();
    expect(vm.error?.code, 'workspace_reauthorize');
    expect(helper.sends, hasLength(1));
    await vm.chooseWorkspace(pick: () async => path);
    expect(outbox.values.values.single['workspaceIdentity'], selected);
    helper.drop = LocalAgentReplyLoss.afterCommit;
    await vm.send();
    expect(helper.sends.last, equals(first));
    helper.workspaceIdentity = 'replacement';
    await vm.connect();
    expect(vm.available, isTrue);
    expect(vm.current.messages.single.text, '更新说明');
    expect(vm.current.pending, isNull);
    expect(vm.current.draft, isEmpty);
    expect(vm.current.workspaceIdentity, selected);
    expect(vm.current.workspaceIssue?.code, 'workspace_mismatch');
    expect(outbox.values, isEmpty);
    expect(helper.sends, hasLength(2));
  });

  test('本机已接收但待发清理失败，重连仍能查看历史且保留下一条草稿', () async {
    final helper = LocalAgentFixture();
    final outbox = LocalAgentMemoryOutbox()..failCleanup = true;
    final vm = helper.start(
      LocalAgentStorage('https://test.invalid', 'me', outbox: outbox),
    );
    addTearDown(vm.dispose);
    await vm.connect();
    await vm.configure(LocalProvider.openai, 'demo', 'test-secret');
    vm.current.draft = '第一条';
    await vm.send();
    expect(vm.error?.code, 'outbox_cleanup');
    helper.event('delta', {'text': '已完成'});
    helper.event('done', {'status': 'completed'});
    await Future<void>.delayed(Duration.zero);
    expect(vm.current.running, isFalse);
    final conversation = vm.current.id;
    vm.current.draft = '尚未发送的下一条';
    for (final failCleanup in [true, false]) {
      outbox.failCleanup = failCleanup;
      if (!failCleanup) {
        await vm.newConversation();
        vm.current.draft = '新对话中也有草稿';
      }
      helper.pipe.finish();
      await Future<void>.delayed(Duration.zero);
      await vm.connect();
      expect(vm.available, isTrue);
      expect(vm.error?.code, failCleanup ? 'outbox_cleanup' : null);
      if (!failCleanup) {
        expect(vm.current.draft, '新对话中也有草稿');
        await vm.select(conversation);
      }
      expect(vm.current.messages.last.text, '已完成');
      expect(vm.current.pending, isNull);
      expect(vm.current.draft, '尚未发送的下一条');
      expect(helper.sends, hasLength(1));
    }
    expect(outbox.values, isEmpty);
  });

  if (const bool.hasEnvironment('DONTS_AGENT_EXECUTABLE')) {
    test('真实进程拒绝失效目录，重新连接只恢复本机待发记录', () async {
      final root = await Directory.systemTemp.createTemp('donts-ipc-');
      final support = await Directory('${root.path}/本机 记录').create();
      final storage = LocalAgentStorage(
        'https://test.invalid',
        'ipc',
        outbox: LocalAgentSubmissionStore(
          supportDirectory: () async => support,
        ),
      );
      final process = LocalAgentProcess(
        storage.scope,
        supportDirectory: () async => support,
      );
      final vm = LocalAgentController(storage, process: process);
      addTearDown(() async {
        vm.dispose();
        await process.disconnect();
        await root.delete(recursive: true);
      });
      await vm.connect();
      expect(vm.ready, isTrue, reason: vm.error?.code);
      expect(vm.conversations, isEmpty);
      await vm.configure(LocalProvider.gemini, 'test-model', 'test-secret');
      final project = await Directory('${root.path}/临时项目').create();
      await vm.chooseWorkspace(pick: () async => project.path);
      final capabilities = await process.request('capabilities', {
        'workspace': project.path,
      });
      expect(capabilities['execute'], isA<bool>());
      expect(vm.current.commandAvailable, capabilities['execute']);
      expect(vm.current.workspaceIdentity, capabilities['workspaceIdentity']);
      await project.rename('${root.path}/原项目');
      vm.current.draft = '读取目录';
      final id = vm.current.id;
      await vm.send();
      expect(vm.error?.code, 'workspace_unavailable');
      final operation = vm.current.pending!.operationId;
      await process.disconnect();
      await project.create();
      await vm.connect();
      expect(vm.current.pending?.operationId, operation);
      expect(vm.current.id, id);
      expect(vm.current.workspace, project.path);
      expect(vm.current.draft, '读取目录');
      expect(vm.current.workspaceIssue?.code, 'workspace_mismatch');
      await vm.chooseWorkspace(pick: () async => project.path);
      expect(vm.error?.code, 'workspace_mismatch');
      expect(
        vm.current.pending?.workspaceIdentity,
        capabilities['workspaceIdentity'],
      );
      await vm.editPending();
      expect((await storage.pending()), isEmpty);
      expect(vm.current.bound, isFalse);
      expect(vm.current.access, LocalAccess.read);
    });
  }
}

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_process.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_screen.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_storage.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_thread.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

import '../../support/local_agent_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    DaMotion.disableContinuousAnimations = true;
  });
  tearDown(() => DaMotion.disableContinuousAnimations = false);

  testWidgets('逐条核对 Shell 命令，非零退出后提示检查项目，探测失败时保留读写权限', (tester) async {
    tester.view.physicalSize = const Size(1120, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final helper = LocalAgentFixture()..commandMode = 'shell';
    final vm = helper.start(
      LocalAgentStorage(
        'https://test.invalid',
        'shell',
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
    await vm.configure(LocalProvider.openai, 'demo', 'test-secret');
    const workspace = '/tmp/示例 项目';
    await vm.chooseWorkspace(pick: () async => workspace);
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    void expectShellNotice() {
      expect(find.textContaining('可修改或删除项目文件'), findsOneWidget);
      expect(find.textContaining('不能联网，输出会发给模型'), findsOneWidget);
      expect(find.textContaining('退出码非零、停止或超时都不会回滚'), findsOneWidget);
    }

    await tap(find.byTooltip('项目权限'));
    expect(vm.current.access, LocalAccess.read);
    expectShellNotice();
    await tap(find.text('可执行 · 任意 Shell（/bin/sh）'));
    expect(vm.current.access, LocalAccess.execute);
    expect(helper.sends, isEmpty);
    await tester.enterText(
      find.byKey(const ValueKey('local-agent-input')),
      '写入检查结果，报告退出码',
    );
    await tester.pump();
    await tap(find.byKey(const ValueKey('agent-composer-send')));
    expect(helper.sends.single['commandMode'], 'shell');
    expect(helper.decisions, isEmpty);

    const preview = "限时 10 秒。\n\nprintf '%s' result > '检查 结果.txt'\nexit 7";
    const shell = <String, dynamic>{
      'tool': 'execute',
      'path': '.',
      'commandMode': 'shell',
    };
    const first = {...shell, 'approvalId': 'shell-1', 'preview': preview};
    helper.event('approval', first);
    await tester.pumpAndSettle();
    expectShellNotice();
    expect(find.text(workspace), findsOneWidget);
    expect(find.text('完整命令 · /bin/sh'), findsOneWidget);
    expect(tester.widget<DaCodeBlock>(find.byType(DaCodeBlock)).code, preview);
    // Reopening before the first answer token still requires independent
    // proof of the permission that was granted for this turn.
    final checkpoint = <String, dynamic>{
      ...helper.conversations[vm.current.id]!,
      'status': 'awaiting_approval',
      'taskId': vm.current.taskId!,
      'operationId': vm.current.operationId!,
      'commandMode': 'shell',
      'approval': first,
    };
    final restored = LocalThread.read(checkpoint);
    expect(restored.canApprove(restored.approval!), isTrue);
    for (final mode in ['none', 'pipeline', null]) {
      final changed = LocalThread.read({...checkpoint, 'commandMode': mode});
      expect(changed.canApprove(changed.approval!), isFalse);
    }
    await tap(find.text('允许一次'));
    expect(helper.decisions.single, {
      'conversationId': vm.current.id,
      'operationId': vm.current.operationId!,
      'taskId': vm.current.taskId!,
      'approvalId': 'shell-1',
      'approved': true,
    });
    helper.event('delta', {'text': '检查结束'});
    helper.event('done', {
      'status': 'completed',
      'effects': [
        {
          'state': 'resolved',
          'tool': 'execute',
          'path': '.',
          'status': 'failed',
          'command': {'exitCode': 7, 'code': 'command_failed'},
        },
      ],
    });
    await tester.pumpAndSettle();
    expect(vm.current.access, LocalAccess.read);
    helper.commandMode = 'none';
    await vm.chooseWorkspace(pick: () async => workspace);
    await tester.pumpAndSettle();
    await tap(find.text('已批准 · Shell 命令 1 次失败 · 请核对项目文件'));
    expect(find.textContaining('隔离 Shell（/bin/sh）'), findsOneWidget);
    expect(find.textContaining('退出码 7'), findsOneWidget);
    expect(find.textContaining('可能已改动项目文件'), findsOneWidget);
    expect(find.textContaining('检查 结果.txt'), findsNothing);
    Navigator.of(tester.element(find.text('已失败'))).pop();
    await tester.pumpAndSettle();

    await tap(find.byTooltip('项目权限'));
    expect(find.textContaining('任意 Shell'), findsNothing);
    expect(find.textContaining('可执行'), findsNothing);
    await tap(find.text('可编辑'));
    await tester.enterText(
      find.byKey(const ValueKey('local-agent-input')),
      '读取检查结果',
    );
    await tester.pump();
    await tap(find.byKey(const ValueKey('agent-composer-send')));
    expect(helper.sends.last['access'], 'edit');
    expect(helper.sends.last, isNot(contains('commandMode')));
    helper.event('approval', {
      'approvalId': 'unexpected-mode',
      'tool': 'execute',
      'path': '.',
      'commandMode': 'shell',
      'preview': preview,
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('与本轮授权不符'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '允许一次'))
          .onPressed,
      isNull,
    );
    await vm.decide(vm.current.approval!, true);
    expect(helper.decisions, hasLength(1));
    await tester.pumpAndSettle();
    await tap(find.text('拒绝'));
    expect(helper.decisions.last['approved'], isFalse);
    await vm.cancel();
    await tester.pumpAndSettle();
    expect(vm.current.access, LocalAccess.read);

    // Git and runtime permissions are attached to one command, never the turn.
    const git = {
      ...shell,
      'approvalId': 'git-1',
      'gitRead': true,
      'preview': 'git log -1 --oneline',
    };
    const java = {
      ...shell,
      'approvalId': 'jdk',
      'runtime': 'java',
      'preview': 'java --version',
    };
    for (final request in [
      {...first, 'commandMode': 'none'},
      {...git, 'commandMode': 'none'},
      {...git, 'tool': 'edit_file'},
      {...git, 'runtime': 'node'},
      {...java, 'commandMode': 'none'},
      {...java, 'tool': 'edit_file'},
      {...java, 'runtime': 'ruby'},
    ]) {
      final invalid = LocalThread.read({
        ...checkpoint,
        'commandMode': request['commandMode'],
        'approval': request,
      });
      expect(invalid.canApprove(invalid.approval!), isFalse);
    }
    helper.commandMode = 'shell';
    await vm.newConversation();
    await vm.chooseWorkspace(pick: () async => workspace);
    vm.setAccess(LocalAccess.execute);
    vm.current.draft = '查询最近提交，再核对工作目录';
    await vm.send();
    helper.event('approval', git);
    await tester.pumpAndSettle();
    expect(find.text('允许只读查询 Git 仓库？'), findsOneWidget);
    expect(find.textContaining('项目文件和 Git 仓库均为只读'), findsOneWidget);
    expect(find.textContaining('索引和提交历史'), findsOneWidget);
    expect(find.textContaining('以往的敏感内容'), findsOneWidget);
    expect(find.textContaining('不能联网，输出会发给模型'), findsOneWidget);
    expect(find.text('完整命令 · /bin/sh'), findsOneWidget);
    expect(find.textContaining('可修改或删除项目文件'), findsNothing);
    await tap(find.text('允许一次'));
    expect(helper.decisions.last['approvalId'], 'git-1');
    helper.event('approval', {
      ...shell,
      'approvalId': 'shell-2',
      'preview': 'pwd',
    });
    await tester.pumpAndSettle();
    expectShellNotice();
    await tap(find.text('允许一次'));
    helper.event('delta', {'text': '无法取得提交记录，已核对目录。'});
    helper.event('done', {
      'status': 'completed',
      'effects': [
        {
          'tool': 'execute',
          'state': 'resolved',
          'gitRead': true,
          'status': 'failed',
          'command': {'code': 'command_git_unavailable'},
        },
        {
          'tool': 'execute',
          'state': 'resolved',
          'status': 'success',
          'command': {'exitCode': 0},
        },
      ],
    });
    await tester.pumpAndSettle();
    expect(vm.current.latest!.checkShellFiles, isFalse);
    await tap(find.text('已批准 · Git 只读查询 1 次失败 · Shell 命令 1 次成功'));
    expect(
      find.textContaining('Git 只读查询 · 请确认已安装 Apple 命令行工具'),
      findsOneWidget,
    );
    expect(find.textContaining('普通 Git 仓库根目录'), findsOneWidget);
    expect(find.textContaining('执行命令 · 退出码 0'), findsOneWidget);
    expect(find.textContaining('可能已改动项目文件'), findsNothing);
    Navigator.of(tester.element(find.text('已失败'))).pop();
    await tester.pumpAndSettle();

    vm.setAccess(LocalAccess.execute);
    vm.current.draft = '分别检查 Java 和 Node.js 版本';
    await vm.send();
    final effects = <LocalPayload>[];
    for (final (runtime, program, scope) in [
      ('java', 'Java/JDK', 'JDK 程序和运行库只读'),
      ('node', 'Node.js', 'Node.js 程序只读'),
    ]) {
      helper.event('approval', {
        ...shell,
        'approvalId': runtime,
        'runtime': runtime,
        'preview': '$runtime --version',
      });
      await tester.pumpAndSettle();
      expect(find.text('仅允许这条命令使用 $program？'), findsOneWidget);
      expect(find.textContaining(scope), findsOneWidget);
      expect(
        find.textContaining('主机名'),
        runtime == 'node' ? findsOneWidget : findsNothing,
      );
      expectShellNotice();
      await tap(find.text('允许一次'));
      expect(helper.decisions.last['approvalId'], runtime);
      effects.add({
        'tool': 'execute',
        'state': 'resolved',
        'runtime': runtime,
        'status': runtime == 'java' ? 'failed' : 'success',
        'command': runtime == 'java'
            ? {'code': 'command_runtime_unavailable'}
            : {'exitCode': 0},
      });
    }
    helper.event('delta', {'text': 'Java 不可用，Node.js 可用。'});
    helper.event('done', {'status': 'completed', 'effects': effects});
    await tester.pumpAndSettle();
    await tap(find.text('已批准 · Java/JDK 命令 1 次失败 · Node.js 命令 1 次成功'));
    expect(
      find.textContaining('Java/JDK 命令 · 请确认已在标准目录安装已签名的 JDK 或 Node.js'),
      findsOneWidget,
    );
    final nodeStatus = find.textContaining('Node.js 命令 · 退出码 0');
    expect(nodeStatus, findsOneWidget);
    Navigator.of(tester.element(nodeStatus)).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('本机记忆只在账号内管理，停用保留条目，更正和遗忘按当前修订提交', (tester) async {
    tester.view.physicalSize = const Size(1120, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final helper = LocalAgentFixture();
    final actions = <String>[];
    final item = <String, dynamic>{
      'id': 'sample',
      'workspace': '/项目',
      'topic': '标题格式',
      'content': '只用日期',
      'revision': 5,
    };
    var enabled = true;
    var removed = false;
    var version = 9;
    helper.onMemory = (params) {
      final action = params['action'] as String;
      actions.add(action);
      switch (action) {
        case 'settings':
          expect(params['revision'], version);
          enabled = params['enabled'] as bool;
          version++;
        case 'correct':
          expect(params['revision'], 5);
          expect(params['id'], 'sample');
          item['content'] = params['content'];
          item['revision'] = 6;
          version++;
        case 'forget':
          expect(params['revision'], 6);
          removed = true;
          version++;
        case 'list':
          break;
        default:
          fail('意外的记忆操作');
      }
      return {
        'enabled': enabled,
        'revision': version,
        'items': [if (!removed) item],
      };
    };
    final vm = helper.start(
      LocalAgentStorage(
        'http://localhost',
        'memory-me',
        outbox: LocalAgentMemoryOutbox(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: workspaceTheme(Brightness.light),
        home: LocalAgentScreen(controller: vm, onCloud: () {}),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('本机记忆'));
    expect(find.text('只用日期'), findsOneWidget);
    await tap(find.byKey(const ValueKey('local-memory-enabled')));
    expect(enabled, isFalse);
    await tap(find.text('清空全部'));
    expect(find.text('确认清空'), findsOneWidget);
    await tap(find.text('取消'));
    await tap(find.byTooltip('更正记忆'));
    await tester.enterText(
      find.byKey(const ValueKey('local-memory-content')),
      '日期和项目名',
    );
    await tap(find.text('保存更正'));
    expect(find.text('日期和项目名'), findsOneWidget);
    await tap(find.byTooltip('遗忘记忆'));
    expect(removed, isFalse);
    await tap(find.text('确认遗忘'));
    expect(find.textContaining('还没有记忆'), findsOneWidget);
    expect(actions, ['list', 'settings', 'correct', 'forget']);
    expect(helper.sends, isEmpty);
    vm.dispose();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('local-memory-enabled')), findsNothing);
  });

  testWidgets('外部工具只绑定勾选的一轮，批准发现后仍可拒绝查询，断线后的待发不能改投', (tester) async {
    tester.view.physicalSize = const Size(980, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final helper = LocalAgentFixture();
    final outbox = LocalAgentMemoryOutbox();
    final storage = LocalAgentStorage(
      'http://localhost',
      'mcp-me',
      outbox: outbox,
    );
    final vm = helper.start(storage);
    const endpoint = 'https://docs.example.org/mcp';
    const name = 'search_docs';
    await tester.pumpWidget(
      MaterialApp(
        theme: workspaceTheme(Brightness.light),
        home: LocalAgentScreen(controller: vm, onCloud: () {}),
      ),
    );
    await tester.pumpAndSettle();
    await vm.configure(LocalProvider.openai, 'test-model', 'test-secret');
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Finder item(String key) => find.byKey(ValueKey('local-mcp-$key'));
    await tap(item('settings'));
    await tester.enterText(item('endpoint'), endpoint);
    await tester.enterText(item('tools'), name);
    await tap(item('save'));
    final saved = vm.mcp!;
    expect(vm.mcpSelected, isFalse);
    expect(helper.sends, isEmpty);
    await tap(item('select'));
    expect(vm.mcpSelected, isTrue);
    vm.current.draft = '查外部文档';
    await vm.send();
    expect(helper.sends.single['mcp'], {
      'endpoint': endpoint,
      'readTools': [name],
    });
    expect(helper.sends.single['access'], 'read');
    expect(vm.mcpSelected, isFalse);
    helper.event('approval', {
      'approvalId': 'directory',
      'tool': 'mcp_discover',
      'path': name,
      'preview': '服务地址 $endpoint\n工具 $name',
    });
    await tester.pumpAndSettle();
    expect(find.text('允许读取外部工具目录？'), findsOneWidget);
    await tap(find.text('允许一次'));
    helper.event('approval', {
      'approvalId': 'query',
      'tool': 'mcp_call',
      'path': name,
      'preview': '服务地址 $endpoint\n工具 $name\n{"query":"文档"}',
    });
    await tester.pumpAndSettle();
    expect(find.text('允许查询外部服务？'), findsOneWidget);
    expect(find.text('外部服务与外发参数'), findsOneWidget);
    await tap(find.text('拒绝'));
    expect(helper.decisions.map((e) => e['approved']), [true, false]);
    helper.event('delta', {'text': '查询未获批准'});
    helper.event('done', {
      'status': 'completed',
      'effects': [
        {
          'tool': 'mcp_discover',
          'path': name,
          'state': 'resolved',
          'status': 'success',
        },
        {'tool': 'mcp_call', 'path': name, 'state': 'denied'},
      ],
    });
    await tester.pumpAndSettle();
    expect(vm.current.latest?.summary, '外部目录 1 次成功 · 外部查询 1 次未发送');
    expect(find.text('外部目录 1 次成功 · 外部查询 1 次未发送'), findsOneWidget);
    vm.current.draft = '接着只看本轮回答';
    await vm.send();
    expect(helper.sends.last, isNot(contains('mcp')));
    helper.event('done', {'status': 'completed'});
    await tester.pumpAndSettle();
    await tap(item('select'));
    vm.current.draft = '再查一次文档';
    helper.drop = LocalAgentReplyLoss.beforeCommit;
    await vm.send();
    expect(outbox.values.values.single['mcpRevision'], saved.revision);
    expect(outbox.values.toString(), isNot(contains(endpoint)));
    final replacement = await storage.saveMcp(
      expectedRevision: saved.revision,
      endpoint: 'https://new.example.org/mcp',
      readTools: [name],
      authenticated: false,
    );
    await vm.connect();
    await tester.pumpAndSettle();
    expect(vm.mcpChanged, isTrue);
    await vm.send();
    expect(vm.error?.code, 'mcp_changed');
    expect(helper.sends, hasLength(3));
    await vm.editPending();
    await tester.pumpAndSettle();
    expect(vm.current.draft, '再查一次文档');
    expect(vm.mcpSelected, isFalse);
    expect(outbox.values, isEmpty);
    // A concurrent settings change also invalidates a checked, unsent draft.
    await tap(item('select'));
    expect(vm.mcpSelected, isTrue);
    await storage.saveMcp(
      expectedRevision: replacement.revision,
      endpoint: endpoint,
      readTools: [name],
      authenticated: false,
    );
    await vm.send();
    await tester.pumpAndSettle();
    expect(vm.error?.code, 'mcp_changed');
    expect(vm.current.draft, '再查一次文档');
    expect(vm.mcp?.endpoint, endpoint);
    expect(vm.mcpSelected, isFalse);
    expect(helper.sends, hasLength(3));
    expect(outbox.values, isEmpty);
    vm.dispose();
    await tester.pumpAndSettle();
  });

  testWidgets('单独停止一项分工，保留同轮其他结果与已计入父任务的子用量', (tester) async {
    tester.view.physicalSize = const Size(1120, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final helper = LocalAgentFixture();
    final vm = helper.start(
      LocalAgentStorage(
        'http://localhost',
        'delegate-me',
        outbox: LocalAgentMemoryOutbox(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: workspaceTheme(Brightness.light),
        home: LocalAgentScreen(controller: vm, onCloud: () {}),
      ),
    );
    await tester.pumpAndSettle();
    await vm.configure(LocalProvider.openai, 'test-model', 'test-secret');
    vm.current.draft = '请分工检查两个文档';
    await vm.send();
    final task = vm.current.taskId;
    LocalPayload child(int n, String status) => {
      'ordinal': n,
      'childId': 'c-$n',
      'reporting': false,
      'taskId': task,
      'title': '检查文档 $n',
      'status': status,
      'requests': 2,
      'settled': status == 'succeeded' ? 2 : 1,
      'steps': [
        {'tool': 'read_file', 'path': 'note$n.md', 'status': 'completed'},
      ],
    };
    helper.event('child', {'child': child(1, 'running')});
    helper.event('child', {'child': child(2, 'running')});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('停止子任务 1'));
    await tester.pump();
    expect(helper.stoppedChildren.single, {
      'conversationId': vm.current.id,
      'taskId': task,
      'childId': 'c-1',
    });
    expect(vm.current.running, isTrue);
    helper.event('child', {'child': child(1, 'cancelled')});
    helper.event('child', {'child': child(2, 'succeeded')});
    helper.event('delta', {'text': '第二份文档已核实'});
    helper.event('done', {
      'status': 'completed',
      'children': [child(1, 'cancelled'), child(2, 'succeeded')],
      'requests': 6,
      'settled': 5,
    });
    await tester.pumpAndSettle();
    expect(vm.current.running, isFalse);
    await tester.tap(find.text('子任务完成 1/2 项'));
    await tester.pumpAndSettle();
    expect(find.textContaining('检查文档 1 · 已停止'), findsOneWidget);
    expect(find.textContaining('检查文档 2 · 已完成'), findsOneWidget);
    expect(find.textContaining('计入本轮合计'), findsOneWidget);
    expect(find.textContaining('模型请求已结算 5/6 次'), findsOneWidget);
    expect(find.textContaining('note2.md'), findsOneWidget);
    vm.dispose();
    await tester.pumpAndSettle();
  });
}

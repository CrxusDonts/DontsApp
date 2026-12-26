// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_process.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_screen.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_storage.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

import '../../support/local_agent_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    DaMotion.disableContinuousAnimations = true;
  });
  tearDown(() => DaMotion.disableContinuousAnimations = false);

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

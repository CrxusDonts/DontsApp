// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/features/agent/agent_compaction_status.dart';
import 'package:dontsapp_client/features/agent/agent_task_thinking_summary.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_process.dart';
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

  testWidgets('本机执行实时展示思考摘要、工具轨迹批量折叠、自动压缩状态与耗时，不暴露 model 原始状态', (tester) async {
    tester.view.physicalSize = const Size(1120, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final helper = LocalAgentFixture();
    final vm = helper.start(
      LocalAgentStorage(
        'https://test.invalid',
        'timeline',
        outbox: LocalAgentMemoryOutbox(),
      ),
    );
    addTearDown(vm.dispose);

    await tester.pumpWidget(localAgentTestApp(vm));
    await tester.pumpAndSettle();
    await vm.chooseWorkspace(pick: () async => '/tmp/DontsApp');
    await tester.pumpAndSettle();

    // Read-only composer stays clean without redundant footnotes below it.
    expect(find.textContaining('项目只读'), findsNothing);

    vm.current.draft = '请阅读项目说明和主要目录';
    await vm.send();
    await tester.pump();

    // 1. Model phase never leaks raw "model" to users.
    helper.event('activity', {'action': 'model'});
    await tester.pump();
    expect(find.text('model'), findsNothing);
    expect(find.text('正在处理'), findsOneWidget);

    // 2. Streaming thinking summary renders inline with Cloud Agent component.
    helper.event('thinking', {'text': '先查看仓库根目录结构，再阅读 README 与主要模块入口。'});
    await tester.pump();
    expect(find.byType(AgentTaskThinkingSummary), findsOneWidget);
    expect(find.text('正在思考…'), findsOneWidget);
    expect(find.textContaining('先查看仓库根目录结构'), findsOneWidget);

    // 3. Live tool steps update in place and collapse consecutive reads.
    helper.event('step', {
      'index': 0,
      'tool': 'list_files',
      'path': '.',
      'status': 'running',
    });
    await tester.pump();
    expect(find.text('正在查看目录'), findsOneWidget);

    helper.event('step', {
      'index': 0,
      'tool': 'list_files',
      'path': '.',
      'status': 'completed',
      'durationMs': 120,
    });
    helper.event('step', {
      'index': 1,
      'tool': 'list_files',
      'path': 'backend',
      'status': 'completed',
      'durationMs': 180,
    });
    helper.event('step', {
      'index': 2,
      'tool': 'read_file',
      'path': 'README.md',
      'status': 'completed',
      'durationMs': 240,
    });
    helper.event('step', {
      'index': 3,
      'tool': 'read_file',
      'path': 'docs/architecture.md',
      'status': 'completed',
      'durationMs': 260,
    });
    await tester.pumpAndSettle();
    expect(find.text('查看目录 · 2 次'), findsOneWidget);
    expect(find.text('读取文件 · 2 次'), findsOneWidget);

    // Expand the read_file batch to verify individual paths and durations.
    final readBatch = find.text('读取文件 · 2 次');
    await tester.ensureVisible(readBatch);
    await tester.tap(readBatch);
    await tester.pumpAndSettle();
    expect(find.text('README.md'), findsOneWidget);
    expect(find.text('docs/architecture.md'), findsOneWidget);

    // 4. Live auto-compaction step shows calm live pill, then completed pill.
    helper.event('step', {
      'index': 4,
      'tool': 'context_compaction',
      'status': 'running',
    });
    await tester.pumpAndSettle();
    expect(find.byType(AgentAutoCompactingStatus), findsOneWidget);

    helper.event('step', {
      'index': 4,
      'tool': 'context_compaction',
      'status': 'completed',
      'durationMs': 1400,
    });
    await tester.pumpAndSettle();
    expect(find.byType(AgentAutoCompactedPill), findsOneWidget);

    // 5. Completing the turn preserves duration, step count, and thinking summary.
    helper.event('delta', {'text': 'DontsApp 是一个面向个人写作与知识管理的全端应用。'});
    helper.event('done', {
      'status': 'completed',
      'activeMillis': 50360,
      'steps': [
        {
          'tool': 'list_files',
          'path': '.',
          'status': 'completed',
          'durationMs': 120,
        },
        {
          'tool': 'list_files',
          'path': 'backend',
          'status': 'completed',
          'durationMs': 180,
        },
        {
          'tool': 'read_file',
          'path': 'README.md',
          'status': 'completed',
          'durationMs': 240,
        },
        {
          'tool': 'read_file',
          'path': 'docs/architecture.md',
          'status': 'completed',
          'durationMs': 260,
        },
        {
          'tool': 'context_compaction',
          'status': 'completed',
          'durationMs': 1400,
        },
      ],
      'requests': 6,
      'settled': 6,
      'usage': {'inputTokens': 98256, 'outputTokens': 2400, 'cachedTokens': 0},
    });
    await tester.pumpAndSettle();

    expect(find.text('已生成回答 · 50 秒'), findsOneWidget);
    expect(find.text('5 步'), findsOneWidget);
    // Because the user expanded a batch during execution, the timeline stays open.
    expect(find.text('模型思考摘要'), findsOneWidget);
    expect(find.text('完整执行记录'), findsOneWidget);
    expect(find.byType(AgentAutoCompactedPill), findsOneWidget);
  });

  testWidgets('打开运行中的本机会话时从快照恢复实时步骤、思考摘要和活动状态', (tester) async {
    tester.view.physicalSize = const Size(1120, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const id = 'live-reconnect';
    final helper = LocalAgentFixture();
    helper.conversations[id] = {
      'id': id,
      'title': '项目概览',
      'model': localModel,
      'status': 'running',
      'taskId': 'task-live',
      'operationId': 'op-live',
      'waking': false,
      'activity': 'read_file',
      'thinkingSummary': '正在核对后端入口模块。',
      'activeMillis': 12000,
      'steps': [
        {
          'tool': 'list_files',
          'path': '.',
          'status': 'completed',
          'durationMs': 90,
        },
        {'tool': 'read_file', 'path': 'README.md', 'status': 'running'},
      ],
      'effects': <LocalPayload>[],
      'children': <LocalPayload>[],
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
      'messages': [
        {
          'role': 'user',
          'operationId': 'op-live',
          'taskId': 'task-live',
          'text': '概括项目入口',
          'status': 'running',
        },
      ],
    };

    final vm = helper.start(
      LocalAgentStorage(
        'https://test.invalid',
        'reconnect',
        outbox: LocalAgentMemoryOutbox(),
      ),
    );
    addTearDown(vm.dispose);

    await tester.pumpWidget(localAgentTestApp(vm));
    await tester.pumpAndSettle();
    await vm.select(id);
    await tester.pumpAndSettle();

    expect(find.text('正在读取文件'), findsOneWidget);
    expect(find.text('README.md'), findsOneWidget);
    expect(find.text('模型思考摘要'), findsOneWidget);
    await tester.tap(find.text('模型思考摘要'));
    await tester.pumpAndSettle();
    expect(find.textContaining('正在核对后端入口模块'), findsOneWidget);
  });
}

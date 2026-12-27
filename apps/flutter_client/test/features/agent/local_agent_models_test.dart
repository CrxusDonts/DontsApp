import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/features/agent/agent_composer_model.dart';
import 'package:dontsapp_client/features/agent/agent_controller.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_controller.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_storage.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

import '../../support/local_agent_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LocalAgentFixture helper;
  late LocalAgentMemoryOutbox outbox;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    DaMotion.disableContinuousAnimations = true;
    helper = LocalAgentFixture();
    outbox = LocalAgentMemoryOutbox();
  });
  tearDown(() => DaMotion.disableContinuousAnimations = false);

  LocalAgentController open() {
    final vm = helper.start(
      LocalAgentStorage('https://test.invalid', 'owner', outbox: outbox),
    );
    addTearDown(vm.dispose);
    return vm;
  }

  testWidgets('两个执行位置共用账号模型、设置与推理强度菜单，切换对话只恢复本会话的选择', (tester) async {
    final vm = open();
    tester.view.physicalSize = const Size(1120, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = helper.api
      ..primary = false
      ..secondary = false
      ..wait = Completer<void>();
    final cloud = AgentController(api);
    addTearDown(cloud.dispose);
    final draft = AgentComposerModel(cloud, models: vm.models);
    addTearDown(draft.dispose);
    final loading = draft.loadHeroCatalog();
    var opened = 0;
    await tester.pumpWidget(
      localAgentTestApp(
        vm,
        onOpenModels: () async {
          opened++;
          api.primary = true;
          api.secondary = true;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(vm.ready, isTrue);
    expect(api.reads, 1);
    api.wait!.complete();
    api.wait = null;
    await loading;
    await tester.pumpAndSettle();

    final input = find.byKey(const ValueKey('local-agent-input'));
    await tester.enterText(input, '帮我整理笔记');
    await tester.tap(find.byKey(const ValueKey('agent-model-service')));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(vm.models.catalog, same(draft.heroCatalog));
    expect(
      draft.initialSelection!['expectedModelVersion'],
      localModel['version'],
    );
    expect(vm.current.draft, '帮我整理笔记');
    expect(find.text('主力'), findsOneWidget);
    expect(find.text('API Key'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('agent-model-picker')));
    await tester.pumpAndSettle();
    expect(find.text('管理模型'), findsOneWidget);
    await tester.tap(find.text('备用'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agent-effort-option-high')));
    await tester.pumpAndSettle();
    await tester.tap(input);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agent-composer-send')));
    await tester.pumpAndSettle();
    final first = vm.current.id;
    final selected = {
      ...otherModel,
      'options': {...otherModel['options'] as Map, 'reasoningEffort': 'high'},
    };
    expect(helper.sends.single, {
      'conversationId': first,
      'operationId': isA<String>(),
      'workspace': null,
      'text': '帮我整理笔记',
      'access': 'read',
      'model': selected,
    });
    helper.event('done', {'status': 'completed', 'text': '已整理。'});
    await tester.pumpAndSettle();
    await vm.newConversation();
    expect(vm.choice.selectedId, localModel['profileId']);
    expect(draft.heroProfileId, localModel['profileId']);
    expect(vm.choice.effort, isNull);
    await vm.select(first);
    expect(vm.choice.selectedId, otherModel['profileId']);
    expect(vm.choice.effort, 'high');
    await vm.compact();
    expect(helper.compactions.single['model'], selected);
    // A choice made while the composer is empty must stay in this draft,
    // even though the host still records the last accepted user message.
    vm.selectModel(localModel['profileId'] as String);
    await vm.newConversation();
    expect(vm.choice.effort, isNull);
    await vm.select(first);
    expect(vm.choice.selectedId, localModel['profileId']);
    expect(vm.choice.effort, 'high');
    vm.current.draft = '检查是否遗漏';
    await vm.send();
    final priorReads = api.reads;
    api.primaryVersion = '01bfc8a6-62db-4151-a9c2-4c97b53dadf3';
    helper.event('done', {
      'status': 'failed',
      'code': 'model_changed',
      'text': '',
    });
    await tester.pumpAndSettle();
    expect(api.reads, priorReads + 1);
    expect(vm.models.loading, isFalse);
    expect(vm.models.failed, isFalse);
    expect(vm.current.model?.version, localModel['version']);
    expect(
      vm.models.catalog?['items'][0]['configurationVersionId'],
      api.primaryVersion,
    );
    expect(helper.sends, hasLength(2));
    expect(vm.choice.selectedId, isNull);
    expect(find.text('选择模型'), findsOneWidget);
    vm.selectModel(localModel['profileId'] as String);
    expect(vm.current.model?.version, api.primaryVersion);
    expect(vm.current.failure, isNull);

    // A cloud draft also consumes its explicit setting exactly once. A
    // missing account default does not silently choose the first profile.
    draft.selectHeroProfile(otherModel['profileId'] as String);
    draft.selectHeroReasoningEffort('high');
    expect(draft.initialSelection?['profileId'], otherModel['profileId']);
    draft.resetDraftModel();
    expect(draft.heroProfileId, localModel['profileId']);
    expect(draft.heroReasoningEffort, isNull);
    api.defaultId = null;
    await vm.refreshModels();
    expect(vm.choice.selectedId, localModel['profileId']);
    await vm.newConversation();
    expect(vm.choice.selectedId, isNull);
    expect(draft.initialSelection, isNull);
    await tester.pumpAndSettle();
  });

  testWidgets('断网仍能查看本机记录并编辑草稿，账号目录恢复后仅显式发送一次', (tester) async {
    final vm = open();
    helper.api.offline = true;
    helper.conversations['notes'] = {
      'id': 'notes',
      'title': '研究笔记',
      'updatedAt': 1700000000000,
      'status': 'idle',
      'model': otherModel,
      'messages': [
        {'role': 'user', 'text': '查看记录', 'operationId': 'view'},
        {
          ...localTurnDetails,
          'model': otherModel,
          'text': '已有进度',
          'role': 'assistant',
          'status': 'completed',
          'operationId': 'view',
          'taskId': 'first',
        },
      ],
      'children': [],
    };
    await vm.browse();
    expect(helper.api.reads, 0);
    expect(helper.opened, isEmpty);
    await vm.select('notes');
    await tester.pumpWidget(localAgentTestApp(vm));
    await tester.pumpAndSettle();
    expect(vm.models.failed, isTrue);
    expect(vm.current.messages.last.text, '已有进度');
    await tester.enterText(
      find.byKey(const ValueKey('local-agent-input')),
      '继续核对',
    );
    await tester.pump();
    await vm.newConversation();
    await vm.select('notes');
    await tester.pumpAndSettle();
    expect(vm.current.draft, '继续核对');
    expect(helper.sends, isEmpty);
    expect(outbox.values, isEmpty);
    helper.api.offline = false;
    await tester.tap(find.text('加载模型'));
    await tester.pumpAndSettle();
    expect(vm.choice.selectedId, otherModel['profileId']);
    expect(vm.current.draft, '继续核对');
    expect(helper.sends, isEmpty);
    await tester.tap(find.byKey(const ValueKey('agent-composer-send')));
    await tester.pumpAndSettle();
    expect(helper.sends.single['model'], otherModel);
    expect(helper.sends.single['text'], '继续核对');
  });

  testWidgets('历史对话没有模型绑定时先明确选择，续聊和压缩都不能套用账号默认值', (tester) async {
    final vm = open();
    helper.conversations['project'] = {
      'id': 'project',
      'title': '项目核对',
      'updatedAt': 1700000000000,
      'status': 'idle',
      'messages': [
        {'role': 'user', 'text': '核对项目', 'operationId': 'check'},
        {
          ...localTurnDetails,
          'model': null,
          'text': '核对完毕',
          'role': 'assistant',
          'status': 'completed',
          'operationId': 'check',
          'taskId': 'first',
        },
      ],
      'children': [],
    };
    await vm.select('project');
    await tester.pumpWidget(localAgentTestApp(vm));
    await tester.pumpAndSettle();
    expect(vm.choice.selectedId, isNull);
    expect(find.textContaining('相关历史会通过 DontsApp 服务端'), findsOneWidget);
    await vm.compact();
    expect(helper.compactions, isEmpty);
    await tester.enterText(
      find.byKey(const ValueKey('local-agent-input')),
      '继续核对',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agent-composer-send')));
    await tester.pumpAndSettle();
    expect(helper.sends, isEmpty);
    expect(outbox.values, isEmpty);
    await tester.tap(find.text('备用'));
    await tester.pumpAndSettle();
    expect(vm.canCompact, isTrue);
    expect(vm.choice.selectedId, otherModel['profileId']);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.textContaining('相关历史会通过 DontsApp 服务端'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('agent-composer-send')));
    await tester.pumpAndSettle();
    expect(helper.sends.single['model'], otherModel);
  });

  test('待发重试锁定原模型版本，显式改为草稿后才可使用调整过的账号配置', () async {
    final vm = open();
    await vm.connect();
    helper.drop = LocalAgentReplyLoss.beforeCommit;
    vm.current.draft = '本轮不要换模型';
    await vm.send();
    final pending = outbox.values.values.single;
    expect(pending['model'], localModel);
    expect(
      pending.keys,
      unorderedEquals([
        'operationId',
        'conversationId',
        'workspace',
        'content',
        'model',
        'access',
      ]),
    );
    helper.api.primaryVersion = '4544af48-46da-4398-9bed-263ec447750a';
    helper.api.defaultId = otherModel['profileId'] as String;
    await vm.connect();
    expect(vm.current.draft, pending['content']);
    expect(vm.modelChanged, isTrue);
    expect(vm.choice.locked, isTrue);
    vm.selectModel(otherModel['profileId'] as String);
    await vm.send();
    expect(vm.error?.code, 'model_changed');
    expect(helper.sends, hasLength(1));
    expect(outbox.values.values.single, pending);
    await vm.editPending();
    expect(vm.choice.locked, isFalse);
    vm.selectModel(localModel['profileId'] as String);
    await vm.send();
    expect(helper.sends.last['operationId'], isNot(pending['operationId']));
    expect(helper.sends.last['model'], {
      ...localModel,
      'version': helper.api.primaryVersion,
    });
    expect(helper.sends.last['text'], pending['content']);
    expect(outbox.values, isEmpty);
  });
}

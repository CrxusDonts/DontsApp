import 'dart:collection';
import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show ShadSwitch;

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/agent/agent_submission_store.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_controller.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_mcp.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_process.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_storage.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

const _origin = 'https://app.example.org';
const _endpoint = 'https://mcp.example.org/mcp';
const _token = 'fixture-bearer';
const _modelKey = 'fixture-model';
const _tools = ['search_docs', 'projects.list'];

// Audit reads as well as writes. A missing token must not affect ordinary turns.
class _Keychain extends MapBase<String, String> {
  final entriesByKey = <String, String>{};
  int bearerReads = 0;

  @override
  String? operator [](Object? key) {
    if (key is String && key.startsWith('mcp.bearer.')) bearerReads++;
    return entriesByKey[key];
  }

  @override
  void operator []=(String key, String value) => entriesByKey[key] = value;
  @override
  Iterable<String> get keys => entriesByKey.keys;
  @override
  void clear() => entriesByKey.clear();
  @override
  String? remove(Object? key) => entriesByKey.remove(key);
}

LocalSubmission _turn([String? revision]) => LocalSubmission(
  conversationId: 'local-dialog',
  operationId: 'local-turn',
  content: '查询本周进度',
  workspace: '/project',
  workspaceIdentity: 'folder',
  mcpRevision: revision,
  provider: LocalProvider.openai,
  model: 'test-model',
  access: LocalAccess.read,
);

Matcher _failure(String code) => throwsA(
  isA<LocalAgentFailure>().having((error) => error.code, 'code', code),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Keychain vault;
  setUp(() {
    vault = _Keychain();
    FlutterSecureStorage.setMockInitialValues(vault);
    DaMotion.disableContinuousAnimations = true;
  });
  tearDown(() => DaMotion.disableContinuousAnimations = false);

  test('本轮显式授权才取令牌，待发重开绑定原配置，不携带密钥或服务资料', () async {
    final temp = await Directory.systemTemp.createTemp('mcp-outbox-');
    addTearDown(() => temp.delete(recursive: true));
    final outbox = LocalAgentSubmissionStore(
      supportDirectory: () async => temp,
    );
    final store = LocalAgentStorage(_origin, 'one', outbox: outbox);
    await store.configure(
      LocalProvider.openai,
      model: 'test-model',
      apiKey: _modelKey,
    );
    expect(await store.mcp(), isNull);
    final modelKey = vault.keys.singleWhere((key) => key.startsWith('model.'));
    final modelRecord = vault[modelKey]!;
    final broken = jsonDecode(modelRecord) as LocalPayload;
    broken.remove('provider');
    vault[modelKey] = jsonEncode(broken);
    await expectLater(store.models(), _failure('keychain'));
    vault[modelKey] = modelRecord;
    final plain = await store.request(_turn());
    expect(plain, {
      'conversationId': 'local-dialog',
      'operationId': 'local-turn',
      'text': '查询本周进度',
      'workspace': '/project',
      'workspaceIdentity': 'folder',
      'provider': 'openai',
      'model': 'test-model',
      'apiKey': _modelKey,
      'access': 'read',
    });

    final saved = await store.saveMcp(
      expectedRevision: null,
      endpoint: _endpoint,
      readTools: _tools,
      authenticated: true,
      token: _token,
    );
    expect(saved.publicDns, isFalse);
    // Missing DNS consent cannot be guessed from a saved endpoint.
    final metadataKey = vault.keys.singleWhere(
      (key) => key.startsWith('mcp.connection.'),
    );
    final original = vault[metadataKey]!;
    final incomplete = jsonDecode(original) as LocalPayload;
    expect(incomplete.remove('publicDns'), isFalse);
    vault[metadataKey] = jsonEncode(incomplete);
    await expectLater(store.mcp(), _failure('keychain'));
    expect(vault.bearerReads, 0);
    vault[metadataKey] = original;
    expect((await store.mcp())?.publicDns, isFalse);
    expect((await store.mcp())?.revision, saved.revision);
    expect(await LocalAgentStorage(_origin, 'two').mcp(), isNull);
    expect(
      await LocalAgentStorage('https://other.example.org', 'one').mcp(),
      isNull,
    );
    expect(await store.request(_turn()), plain);
    expect(vault.bearerReads, 0);

    final turn = _turn(saved.revision);
    await store.stage(turn);
    final file = await temp
        .list(recursive: true)
        .where((entry) => entry is File)
        .cast<File>()
        .singleWhere((file) => file.path.endsWith('.json'));
    expect(jsonDecode(await file.readAsString()), {
      turn.operationId: {..._turn().toJson(), 'mcpRevision': saved.revision},
    });
    final reopened = LocalAgentStorage(_origin, 'one', outbox: outbox);
    final retry = LocalSubmission.read((await reopened.pending()).single);
    expect(vault.bearerReads, 0);
    expect(await reopened.request(retry), {
      ...plain,
      'mcp': {'endpoint': _endpoint, 'readTools': _tools, 'token': _token},
    });
    expect(vault.bearerReads, 1);
    final dnsEnabled = await reopened.saveMcp(
      expectedRevision: saved.revision,
      endpoint: _endpoint,
      readTools: _tools,
      authenticated: true,
      publicDns: true,
    );
    expect(dnsEnabled.revision, isNot(saved.revision));
    expect((await store.mcp())?.publicDns, isTrue);
    expect(await store.request(_turn()), plain);
    await expectLater(store.request(retry), _failure('mcp_changed'));
    final updated = await reopened.saveMcp(
      expectedRevision: dnsEnabled.revision,
      endpoint: _endpoint,
      readTools: const ['search_docs'],
      authenticated: true,
      publicDns: true,
    );
    await expectLater(
      store.request(_turn(dnsEnabled.revision)),
      _failure('mcp_changed'),
    );
    expect(vault.bearerReads, 1);
    expect((await store.request(_turn(updated.revision)))['mcp'], {
      'endpoint': _endpoint,
      'readTools': ['search_docs'],
      'token': _token,
      'publicDns': true,
    });
    final bearerKey = vault.keys.singleWhere(
      (key) => key.startsWith('mcp.bearer.'),
    );
    vault[bearerKey] = 'interrupted-save';
    await expectLater(
      store.request(_turn(updated.revision)),
      _failure('mcp_changed'),
    );
    vault.remove(bearerKey);
    expect(await store.request(_turn()), plain);
    expect((await store.mcp())?.authenticated, isTrue);
    expect(vault.bearerReads, 3);
    await expectLater(
      store.request(_turn(updated.revision)),
      _failure('mcp_changed'),
    );

    await store.forgetMcp(updated.revision);
    expect(await store.mcp(), isNull);
    await expectLater(store.request(retry), _failure('mcp_changed'));
    expect((await reopened.pending()).single, turn.toJson());
    await reopened.confirm(retry);
    expect(await reopened.pending(), isEmpty);
  });

  test('更换服务不沿用旧令牌，双向阻止模型密钥复用，过期表单不能覆盖新配置', () async {
    final store = LocalAgentStorage(_origin, 'one');
    await store.configure(
      LocalProvider.openai,
      model: 'test-model',
      apiKey: _modelKey,
    );
    Future<LocalMcpConnection> save({
      String? revision,
      String endpoint = _endpoint,
      List<String> tools = _tools,
      String token = '',
      bool authenticated = true,
      bool publicDns = false,
    }) => store.saveMcp(
      expectedRevision: revision,
      endpoint: endpoint,
      readTools: tools,
      authenticated: authenticated,
      publicDns: publicDns,
      token: token,
    );

    for (final url in [
      'http://mcp.example.org/mcp',
      'https://user@mcp.example.org/mcp',
      'https://localhost/mcp',
      'https://10.0.0.1/mcp',
      'https://127.0.0.1/mcp',
      'https://[::1]/mcp',
      'https://[fd00::1]/mcp',
      'https://files.local/mcp',
      '$_endpoint?token=fixture',
      '$_endpoint#part',
      '$_endpoint/../other',
    ]) {
      await expectLater(save(endpoint: url), _failure('mcp_endpoint'));
    }
    for (final url in [
      'https://1.1.1.1/mcp',
      'https://[2606:4700:4700::1111]/mcp',
    ]) {
      await expectLater(
        save(endpoint: url, authenticated: false, publicDns: true),
        _failure('mcp_endpoint'),
      );
    }
    for (final names in <List<String>>[
      [],
      ['*'],
      ['lookup', 'LOOKUP'],
      ['get title'],
      ['deleteIssue'],
      ['tickets.update'],
      List.generate(17, (i) => 'list_$i'),
    ]) {
      await expectLater(save(tools: names), _failure('mcp_tools'));
    }
    await expectLater(save(token: 'Bearer $_token'), _failure('mcp_token'));
    await expectLater(
      save(token: _modelKey),
      _failure('mcp_credential_conflict'),
    );
    final first = await save(token: _token, publicDns: true);
    await expectLater(
      store.configure(
        LocalProvider.gemini,
        model: 'other-model',
        apiKey: _token,
      ),
      _failure('mcp_credential_conflict'),
    );
    expect((await store.models()).selected, LocalProvider.openai);
    const other = 'https://other.example.org/api';
    await expectLater(
      save(revision: first.revision, endpoint: other),
      _failure('mcp_token_required'),
    );
    expect((await store.mcp())?.endpoint, first.endpoint);
    // Another window can still be editing the previous snapshot.
    final update = save(
      revision: first.revision,
      endpoint: other,
      authenticated: false,
    );
    await expectLater(
      LocalAgentStorage(_origin, 'one').saveMcp(
        expectedRevision: first.revision,
        endpoint: _endpoint,
        readTools: _tools,
        authenticated: true,
        token: _token,
      ),
      _failure('mcp_changed'),
    );
    final next = await update;
    expect(next.publicDns, isFalse);
    await expectLater(store.forgetMcp(first.revision), _failure('mcp_changed'));
    expect((await store.request(_turn(next.revision)))['mcp'], {
      'endpoint': other,
      'readTools': _tools,
    });
    expect(vault.bearerReads, 0);
    expect(vault.keys.where((key) => key.startsWith('mcp.bearer.')), isEmpty);
    expect(vault.entriesByKey.values.join(), isNot(contains(_token)));
  });

  testWidgets('本机设置支持粘贴与核对，保存不自动勾选，取消和退出保留原配置', (tester) async {
    tester.view.physicalSize = const Size(1120, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final storage = LocalAgentStorage(_origin, 'one');
    final controller = LocalAgentController(storage);
    addTearDown(() {
      if (!controller.closed) controller.dispose();
    });
    LocalMcpConnection? saved;
    bool selected = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: workspaceTheme(Brightness.light),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 178,
              child: StatefulBuilder(
                builder: (context, change) => LocalMcpToggle(
                  connection: saved,
                  selected: selected,
                  enabled: true,
                  onChanged: (value) => change(() => selected = value),
                  onSettings: () => showLocalMcpSettings(
                    context,
                    controller,
                    settings: storage,
                    onChanged: (value) => change(() {
                      saved = value;
                      selected = false;
                    }),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Finder field(String name) => find.byKey(ValueKey('local-mcp-$name'));
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    ShadSwitch dns() => tester.widget<ShadSwitch>(field('public-dns'));
    await tap(field('settings'));
    await tester.enterText(field('endpoint'), _endpoint);
    await tester.pumpAndSettle();
    expect(dns().value, isFalse);
    await tap(field('public-dns'));
    expect(dns().value, isTrue);
    await tester.enterText(field('tools'), 'search_docs，\nprojects.list');
    await tap(field('auth'));
    await tester.enterText(field('token'), _token);
    await tap(field('save'));
    expect(saved?.readTools, _tools);
    expect(saved?.publicDns, isTrue);
    expect(selected, isFalse);
    await tap(field('select'));
    expect(selected, isTrue);
    final original = saved?.revision;
    tester.view.physicalSize = const Size(390, 740);
    await tester.pumpAndSettle();
    await tap(field('settings'));
    expect(dns().value, isTrue);
    expect(find.textContaining('1.1.1.1'), findsOneWidget);
    expect(tester.widget<TextField>(field('token')).controller!.text, isEmpty);
    await tester.enterText(field('endpoint'), 'https://new.example.org/mcp');
    await tester.pumpAndSettle();
    expect(dns().value, isFalse);
    expect(dns().enabled, isTrue);
    await tap(field('public-dns'));
    await tester.enterText(field('endpoint'), 'https://1.1.1.1/mcp');
    await tester.pumpAndSettle();
    expect(dns().value, isFalse);
    expect(dns().enabled, isFalse);
    await tap(field('save'));
    expect(find.textContaining('为这个地址输入'), findsOneWidget);
    await tap(find.text('取消'));
    expect((await storage.mcp())?.revision, original);
    await tap(field('settings'));
    expect(dns().value, isTrue);
    await tap(find.text('移除连接'));
    await tap(find.text('取消'));
    await tester.enterText(field('token'), 'unsaved');
    controller.dispose();
    await tester.pumpAndSettle();
    expect(field('token'), findsNothing);
    expect((await storage.mcp())?.revision, original);
    expect(vault.bearerReads, 0);
  });
}

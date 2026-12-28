import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dontsapp_client/app/donts_app.dart';
import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/data/session.dart';
import 'package:dontsapp_client/features/agent/agent_composer_card.dart';
import 'package:dontsapp_client/features/agent/agent_composer_model.dart';
import 'package:dontsapp_client/features/agent/agent_conversation_list.dart';
import 'package:dontsapp_client/features/agent/agent_home.dart';
import 'package:dontsapp_client/features/agent/agent_location.dart';
import 'package:dontsapp_client/features/agent/agent_screen.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_screen.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_storage.dart';
import 'package:dontsapp_client/features/documents/documents_screen.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/device_clock.dart';
import '../support/local_agent_fixture.dart';

class _Session extends SessionController {
  _Session(Dio dio)
    : super(
        origin: Uri.parse('https://test.invalid'),
        store: const KeychainSessionStore(),
        dio: dio,
      ) {
    account = const Account(id: 'me', email: 'me@example.test');
    restoring = false;
  }

  void expire() {
    reauthenticationRequired = true;
    notifyListeners();
  }
}

final _picker = find.byKey(const ValueKey('agent-execution-picker'));

Future<void> _choose(WidgetTester tester, String place) async {
  await tester.tap(_picker);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('agent-execute-$place')));
  await tester.pumpAndSettle();
}

class _WorkspaceApi extends LocalCatalogApi {
  _WorkspaceApi(this.updated);

  final String updated;
  final requests = <String>[];
  final events = StreamController<List<int>>.broadcast();

  @override
  Future<Object?> get(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    requests.add(path);
    if (path == '/api/v1/agent/conversations') {
      return [
        {'id': 'same', 'title': '读书笔记', 'updatedAt': updated},
      ];
    }
    if (path.endsWith('/snapshot')) {
      return {
        'conversation': {'id': 'same', 'title': '读书笔记'},
        'messages': const [],
        'references': const [],
        'sequence': 1,
        'tasks': const [],
      };
    }
    if (path.endsWith('/model')) {
      return {
        'revision': 1,
        'selection': {'source': 'personal', 'profileId': defaultId},
      };
    }
    if (path.endsWith('/model-providers') || path.endsWith('/model-profiles')) {
      return super.get(path);
    }
    return const <Object>[];
  }

  @override
  Stream<List<int>> stream(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) {
    requests.add(path);
    return events.stream;
  }
}

void main() {
  mockDeviceClock();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    DaMotion.disableContinuousAnimations = true;
  });
  tearDown(() => DaMotion.disableContinuousAnimations = false);

  testWidgets('本机入口只在支持的桌面出现，登录过期后本机链接不会取云端会话', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });
    final calls = <Uri>[];
    final catalog = LocalCatalogApi();
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          calls.add(request.uri);
          final data = switch (request.uri.path) {
            '/api/v1/agent/model-providers' || '/api/v1/agent/model-profiles' =>
              await catalog.get(request.uri.path),
            '/api/v1/navigation' => {'recent': [], 'favorites': []},
            '/api/v1/captures' => {'items': []},
            '/api/v1/captures/stats' => {'total': 0},
            '/api/v1/settings/preferences' => {'theme': 'system'},
            _ => <Object>[],
          };
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: {'code': 'success', 'data': data},
            ),
          );
        },
      ),
    );
    final session = _Session(dio);
    addTearDown(session.dispose);
    await tester.pumpWidget(DontsApp(session: session, isMobile: false));
    await tester.pumpAndSettle();
    final router = GoRouter.of(tester.element(find.byType(DocumentsScreen)));
    router.go('/agent');
    await tester.pumpAndSettle();
    expect(find.byType(AgentScreen), findsOneWidget);
    expect(_picker, supportsLocalAgent ? findsOneWidget : findsNothing);
    final local = tester
        .widget<AgentScreen>(find.byType(AgentScreen))
        .localAgent;
    if (local != null) {
      expect(local.choice.selectedId, localModel['profileId']);
      // The app menu can change the account default without opening the picker.
      // A retained Mac controller must see that change on either entry route.
      for (final view in ['/agent?view=local', '/agent']) {
        router.go('/settings');
        await tester.pumpAndSettle();
        catalog.defaultId =
            (view == '/agent' ? localModel : otherModel)['profileId'] as String;
        router.go(view);
        await tester.pumpAndSettle();
        expect(local.choice.selectedId, catalog.defaultId);
        expect(
          tester.widget<AgentScreen>(find.byType(AgentScreen)).localAgent,
          same(local),
        );
      }
      router.go('/agent?view=new&document=article');
      await tester.pumpAndSettle();
      expect(_picker, findsNothing);
      // NSWindow's minimum still has the workspace sidebar. The remaining
      // column is narrower than a phone breakpoint but stays on Mac controls.
      tester.view.physicalSize = const Size(820, 540);
      router.go('/agent?view=new');
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(AgentHome), matching: _picker),
        findsOneWidget,
      );
      await _choose(tester, 'local');
      expect(find.byType(AgentScreen), findsOneWidget);
      expect(find.byType(LocalAgentScreen), findsOneWidget);
      expect(
        router.routeInformationProvider.value.uri.toString(),
        '/agent?view=local',
      );
      await _choose(tester, 'cloud');
      expect(find.byType(AgentScreen), findsOneWidget);
      expect(find.byType(LocalAgentScreen), findsNothing);
      expect(router.routeInformationProvider.value.uri.toString(), '/agent');
      await _choose(tester, 'local');
      expect(
        tester
            .widget<LocalAgentScreen>(find.byType(LocalAgentScreen))
            .controller,
        same(local),
      );
    }
    session.expire();
    await tester.pumpAndSettle();
    expect(_picker, findsNothing);
    if (local != null) expect(local.closed, isTrue);
    calls.clear();
    router.go('/agent?view=local&conversation=private-id');
    await tester.pumpAndSettle();
    expect(find.text('本机对话不可用'), findsOneWidget);
    expect(find.byType(AgentScreen), findsNothing);
    expect(
      calls.where((uri) => uri.path.startsWith('/api/v1/agent/')),
      isEmpty,
    );
    expect(
      calls.where((uri) => uri.toString().contains('private-id')),
      isEmpty,
    );
    await tester.tap(find.text('查看云端对话'));
    await tester.pumpAndSettle();
    expect(find.byType(AgentScreen), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.toString(), '/agent');
  });

  testWidgets('同一个工作区混排历史，草稿独立，重名 ID 只在各自宿主打开和删除', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1220, 800);
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final newest = DateTime(now.year, now.month, now.day, 13, 30);
    // The cloud timestamp has a later clock reading but is one minute older.
    final older = newest.toUtc().add(const Duration(hours: 8, minutes: -1));
    final api = _WorkspaceApi(
      older.toIso8601String().replaceFirst('Z', '+08:00'),
    );
    final helper = LocalAgentFixture()..commandMode = 'shell';
    helper.conversations['same'] = {
      'id': 'same',
      'title': '检查项目依赖',
      'updatedAt': newest.millisecondsSinceEpoch,
      'status': 'idle',
      'children': [],
      'messages': [
        for (final user in [true, false])
          {
            if (!user) ...localTurnDetails,
            'operationId': 'op',
            'taskId': 'task',
            'role': user ? 'user' : 'assistant',
            'text': user ? '帮我看看依赖' : '依赖清单已核对。',
            'status': 'completed',
          },
      ],
    };
    final local = helper.start(
      LocalAgentStorage(
        'https://test.invalid',
        'workspace',
        outbox: LocalAgentMemoryOutbox(),
      ),
    );
    final location = ValueNotifier(agentLocation(AgentView.home));
    final settings = <(String?, String)>[];
    addTearDown(local.dispose);
    addTearDown(location.dispose);
    addTearDown(api.events.close);
    await tester.pumpWidget(
      buildWorkspaceShadApp(
        themeMode: ThemeMode.light,
        appBuilder: (_) => MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: location,
              builder: (_, value, _) => AgentScreen(
                api: api,
                isMobile: false,
                localAgent: local,
                location: value,
                onLocationChanged: (next) => location.value = next,
                onOpenSettingsSection: (id, section) async {
                  settings.add((id, section));
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(local.browsed, isTrue);
    expect(local.ready, isFalse);
    expect(helper.opened, isEmpty);
    expect(helper.resumes, isEmpty);
    final mac = find.byKey(const ValueKey('agent-conv-tile-local:same'));
    final server = find.byKey(const ValueKey('agent-conv-tile-cloud:same'));
    expect(tester.getTopLeft(mac).dy, lessThan(tester.getTopLeft(server).dy));
    expect(find.text('检查项目依赖'), findsOneWidget);
    expect(find.text('读书笔记'), findsOneWidget);
    Future<void> manageModels() async {
      expect(find.byType(AgentModelPicker), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('agent-model-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('管理模型'));
      await tester.pumpAndSettle();
    }

    await manageModels();
    final search = find.descendant(
      of: find.byType(AgentConversationList),
      matching: find.byType(TextField),
    );
    final beforeSearch = List.of(api.requests);
    await tester.enterText(search, '项目依赖');
    await tester.pumpAndSettle();
    expect(mac, findsOneWidget);
    expect(server, findsNothing);
    expect(api.requests, beforeSearch);
    expect(helper.opened, isEmpty);
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    expect(server, findsOneWidget);
    final cloudComposer = find.descendant(
      of: find.byType(AgentComposerCard),
      matching: find.byType(TextField),
    );
    await tester.enterText(cloudComposer, '稍后整理笔记');
    await _choose(tester, 'local');
    expect(find.byType(AgentHome), findsOneWidget);
    await manageModels();
    expect(settings, [(null, 'models'), (null, 'models')]);
    expect(find.textContaining('通过 DontsApp 服务端发给所选模型'), findsOneWidget);
    expect(find.text('API Key'), findsNothing);
    final localComposer = find.byKey(const ValueKey('local-agent-input'));
    const project = '/projects/白露';
    await local.chooseWorkspace(pick: () async => project);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('local-access-picker')),
        matching: find.text('只读'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('项目只读'), findsNothing);
    expect(find.textContaining('通过 DontsApp 服务端发给所选模型'), findsOneWidget);
    await tester.tap(find.text('了解项目'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(localComposer).controller?.text,
      contains('项目说明'),
    );
    expect(helper.sends, isEmpty);
    await tester.enterText(localComposer, '仅留在本机的草稿');
    tester.view.physicalSize = const Size(860, 660);
    await tester.pumpAndSettle();
    await _choose(tester, 'cloud');
    expect(tester.widget<TextField>(cloudComposer).controller?.text, '稍后整理笔记');
    expect(find.textContaining('白露'), findsNothing);
    await _choose(tester, 'local');
    expect(local.current.workspace, project);
    expect(
      tester.widget<TextField>(localComposer).controller?.text,
      '仅留在本机的草稿',
    );

    await tester.tap(mac);
    await tester.pumpAndSettle();
    expect(_picker, findsNothing);
    expect(helper.opened, ['same']);
    expect(agentLocationPath(location.value), '/agent?view=local');
    expect(api.requests.where((path) => path.contains('same')), isEmpty);
    expect(find.byType(AgentConversationList), findsOneWidget);
    final host = find.byKey(const ValueKey('agent-conversation-place'));
    await tester.tap(host);
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建云端对话'));
    await tester.pumpAndSettle();
    expect(location.value.view, AgentView.home);
    expect(tester.widget<TextField>(cloudComposer).controller?.text, '稍后整理笔记');
    await tester.tap(mac);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('agent-conversation-menu-local:same')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除对话'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除对话'));
    await tester.pumpAndSettle();
    expect(helper.conversations, isEmpty);
    expect(mac, findsNothing);
    expect(server, findsOneWidget);
    expect(api.requests.where((path) => path.contains('same')), isEmpty);
    await tester.tap(server);
    await tester.pumpAndSettle();
    expect(
      location.value,
      agentLocation(AgentView.conversation, conversation: 'same'),
    );
    expect(api.requests, contains('/api/v1/agent/conversations/same/snapshot'));
    expect(find.byType(LocalAgentScreen), findsNothing);
    expect(_picker, findsNothing);
    await tester.tap(host);
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建本机对话'));
    await tester.pumpAndSettle();
    expect(agentLocationPath(location.value), '/agent?view=local');
    expect(
      tester.widget<TextField>(localComposer).controller?.text,
      '仅留在本机的草稿',
    );
    expect(helper.sends, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 31));
  });
}

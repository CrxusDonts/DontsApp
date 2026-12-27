import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/features/agent/agent_conversation_header.dart';
import 'package:dontsapp_client/features/agent/agent_conversation_list.dart';
import 'package:dontsapp_client/features/agent/agent_conversation_list_items.dart';
import 'package:dontsapp_client/features/agent/agent_controller.dart';
import 'package:dontsapp_client/features/agent/agent_protocol.dart';
import 'package:dontsapp_client/features/agent/agent_soft_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

class _DeleteApi extends ApiClient {
  _DeleteApi() : super(origin: Uri.parse('http://localhost'));

  final deletedIds = <String>[];
  bool failBusy = false;
  bool failNotFound = false;

  final List<Map<String, dynamic>> serverConversations = [
    {
      'id': 'conv-1',
      'title': '工作区梳理',
      'updatedAt': DateTime.now().toIso8601String(),
    },
    {
      'id': 'conv-2',
      'title': '待删会话',
      'updatedAt': DateTime.now().toIso8601String(),
    },
  ];

  @override
  Future<Object?> get(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    if (path == '/api/v1/agent/conversations') {
      return List<Map<String, dynamic>>.of(serverConversations);
    }
    if (path.endsWith('/snapshot')) {
      return {
        'conversation': serverConversations.first,
        'tasks': <Object>[],
        'messages': <Object>[],
        'sequence': 0,
      };
    }
    return {};
  }

  @override
  Future<Object?> delete(
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    if (failBusy) {
      throw const ApiException(
        message: '当前对话存在执行中或待处理任务，请先停止后再删除',
        statusCode: 409,
        code: 'conversation_busy',
      );
    }
    if (failNotFound) {
      throw const ApiException(
        message: 'not found',
        statusCode: 404,
        code: 'not_found',
      );
    }
    const prefix = '/api/v1/agent/conversations/';
    if (path.startsWith(prefix)) {
      final id = Uri.decodeComponent(path.substring(prefix.length));
      deletedIds.add(id);
      serverConversations.removeWhere((row) => row['id'] == id);
    }
    return null;
  }
}

void main() {
  setUp(() => DaMotion.disableContinuousAnimations = true);
  tearDown(() => DaMotion.disableContinuousAnimations = false);

  test('AgentController.deleteConversation removes current/listed conversations and surfaces 409 busy', () async {
    final api = _DeleteApi();
    final controller = AgentController(api);
    addTearDown(controller.dispose);

    await controller.loadList();
    await controller.select('conv-1');
    expect(controller.id, 'conv-1');
    expect(controller.conversations.length, 2);

    // 409 conversation_busy must throw and leave conversation intact.
    api.failBusy = true;
    await expectLater(
      () => controller.deleteConversation('conv-1'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 409)
            .having((e) => e.code, 'code', 'conversation_busy'),
      ),
    );
    expect(controller.id, 'conv-1');
    expect(controller.conversations.length, 2);

    // 200 deletes active conversation and clears selection.
    api.failBusy = false;
    await controller.deleteConversation('conv-1');
    expect(api.deletedIds, ['conv-1']);
    expect(controller.id, isNull);
    expect(controller.conversations.map((c) => c['id']), ['conv-2']);

    // 404 treats missing conversation as already deleted locally.
    api.failNotFound = true;
    await controller.deleteConversation('conv-2');
    expect(controller.conversations, isEmpty);
  });

  testWidgets(
    'sidebar conversation menu and header overflow confirm before deleting and show 409 toast',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final api = _DeleteApi();
      final controller = AgentController(api);
      addTearDown(controller.dispose);
      await controller.loadList();
      await controller.select('conv-1');

      final search = TextEditingController();
      addTearDown(search.dispose);
      var headerDeleteCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: AgentSoftTheme(
            child: Scaffold(
              body: Column(
                children: <Widget>[
                  AgentConversationHeader(
                    snapshot: AgentSnapshot.fromJson({
                      'conversation': {'id': 'conv-1', 'title': '工作区梳理'},
                      'tasks': <Object>[],
                      'messages': <Object>[],
                      'sequence': 0,
                    }),
                    conversations: controller.conversations,
                    hideSidebar: false,
                    sidebarVisible: true,
                    unifiedSidebar: true,
                    heroEmpty: false,
                    workspaceOpen: false,
                    onToggleSidebar: () {},
                    onSelectConversation: (_) {},
                    onCreateConversation: () {},
                    onSettings: () {},
                    onDeleteConversation: () => headerDeleteCount++,
                  ),
                  Expanded(
                    child: ListenableBuilder(
                      listenable: controller,
                      builder: (context, _) => SizedBox(
                        width: 280,
                        child: AgentConversationList(
                          conversations: controller.conversations,
                          selectedId: controller.id,
                          searchController: search,
                          expandedGroups: const {'今天'},
                          collapsedSearchGroups: const {},
                          onCreateConversation: () {},
                          onSelectConversation: (_) {},
                          onLocateAttention: (_, _) {},
                          onSearchChanged: (_) {},
                          onToggleGroup: (_) {},
                          onDeleteConversation: (id, conversation) =>
                              deleteAgentConversationWithConfirm(
                                context,
                                controller: controller,
                                conversationId: id,
                                title: '${conversation['title'] ?? ''}',
                              ),
                          touchMode: false,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Desktop conversation rows stay compact instead of inflating to a 48px
      // Material 3 IconButton minimum tap target (+ vertical padding = 64px).
      final tiles = find.byType(AgentConversationTile);
      expect(tiles, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        final height = tester.getSize(tiles.at(i)).height;
        expect(
          height,
          lessThanOrEqualTo(40),
          reason: 'Desktop conversation tile should stay compact, got $height',
        );
      }
      final menuButton = tester.widget<DaPopupMenuButton<String>>(
        find.byKey(const ValueKey('agent-conversation-menu-conv-2')),
      );
      expect(menuButton.menuConstraints, isNull);

      // Desktop header more menu invokes onDeleteConversation.
      await tester.tap(find.byKey(const ValueKey('agent-desktop-header-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除对话').last);
      await tester.pumpAndSettle();
      expect(headerDeleteCount, 1);

      // Sidebar row DaPopupMenuButton opens confirmation and handles 409 busy.
      api.failBusy = true;
      await tester.tap(
        find.byKey(const ValueKey('agent-conversation-menu-conv-2')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除对话').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('确定删除“待删会话”'), findsOneWidget);
      await tester.tap(find.text('删除对话').last);
      await tester.pumpAndSettle();
      expect(find.text('当前对话存在执行中或待处理任务，请先停止后再删除'), findsOneWidget);
      expect(find.text('待删会话'), findsOneWidget);

      // Confirm again when idle removes the row.
      api.failBusy = false;
      await tester.tap(
        find.byKey(const ValueKey('agent-conversation-menu-conv-2')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除对话').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除对话').last);
      await tester.pumpAndSettle();
      expect(api.deletedIds, ['conv-2']);
      expect(find.text('待删会话'), findsNothing);
    },
  );
}

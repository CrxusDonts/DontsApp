import 'package:dio/dio.dart';
import 'package:dontsapp_client/app/workspace_sidebar_footer.dart';
import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/features/agent/agent_approval_mode_picker.dart';
import 'package:dontsapp_client/features/agent/agent_composer_context_menu.dart';
import 'package:dontsapp_client/features/agent/agent_composer_model.dart';
import 'package:dontsapp_client/features/agent/agent_context_meter.dart';
import 'package:dontsapp_client/features/agent/agent_controller.dart';
import 'package:dontsapp_client/features/agent/agent_overview_hub.dart';
import 'package:dontsapp_client/features/agent/agent_overview_hub_panel.dart';
import 'package:dontsapp_client/features/agent/agent_overview_summary.dart';
import 'package:dontsapp_client/features/agent/agent_protocol.dart';
import 'package:dontsapp_client/features/agent/agent_soft_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _PopoverApi extends ApiClient {
  _PopoverApi() : super(origin: Uri.parse('http://localhost'));

  @override
  Future<Object?> get(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    if (path.endsWith('/snapshot')) {
      final id = path.split('/')[4];
      return {
        'conversation': {
          'id': id,
          'title': '会话 $id',
          'approvalMode': 'default',
          'modelSelection': {'source': 'profile', 'profileId': 'p1'},
        },
        'tasks': <Object>[],
        'messages': <Object>[],
        'sequence': 0,
      };
    }
    if (path.endsWith('/model')) {
      return {
        'revision': 1,
        'selection': {'source': 'personal', 'profileId': 'p1'},
      };
    }
    if (path == '/api/v1/agent/model-providers') {
      return {
        'revision': 1,
        'items': [
          {'id': 'prov-1', 'name': 'Anthropic', 'apiStyle': 'anthropic'},
          {'id': 'prov-2', 'name': 'Google', 'apiStyle': 'google'},
        ],
      };
    }
    if (path == '/api/v1/agent/model-profiles') {
      return {
        'revision': 1,
        'items': [
          {
            'id': 'p1',
            'name': 'Claude',
            'providerId': 'prov-1',
            'providerName': 'Anthropic',
            'modelName': 'claude',
            'enabled': true,
            'archived': false,
          },
          {
            'id': 'p2',
            'name': 'Gemini',
            'providerId': 'prov-2',
            'providerName': 'Google',
            'modelName': 'gemini',
            'enabled': true,
            'archived': false,
          },
        ],
        'defaultSource': 'personal',
        'defaultProfileId': 'p1',
      };
    }
    if (path == '/api/v1/agent/approval-settings') {
      return {'revision': 1, 'defaultMode': 'default'};
    }
    return {};
  }
}

void main() {
  setUp(() => DaMotion.disableContinuousAnimations = true);
  tearDown(() => DaMotion.disableContinuousAnimations = false);

  testWidgets(
    'Agent model, approval, context-menu, context-meter, and overview popovers hide when conversation switches',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final api = _PopoverApi();
      final controller = AgentController(api);
      final composerModel = AgentComposerModel(controller);
      addTearDown(() {
        composerModel.dispose();
        controller.dispose();
      });

      await controller.select('c1');
      await controller.loadModels();

      String scope = 'c1';
      await tester.pumpWidget(
        MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: AgentSoftTheme(
            child: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                body: Stack(
                  children: <Widget>[
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        AgentOverviewHub(
                          scopeKey: scope,
                          summary: AgentOverviewSummary.fromTasks(
                            const [],
                            approvalMode: 'default',
                          ),
                          workspaceOpen: false,
                          onOpenReview: (_, _) {},
                          onOpenOutputsOrFiles: (_, {required openOutputs}) {},
                          onOpenTerminal: (_) {},
                          onOpenTrace: (_) {},
                          onOpenSubagent: (_, _) {},
                          onOpenSkills: () {},
                          onOpenConnections: () {},
                          onOpenSchedules: () {},
                          onOpenSettings: () {},
                        ),
                        AgentApprovalModePicker(controller: controller),
                        AgentModelPicker(model: composerModel),
                        AgentComposerContextMenu(
                          enabled: true,
                          scopeKey: scope,
                          onOrganizeCapture: null,
                          onPickFiles: () {},
                          onPasteImage: () {},
                          onPickContext: (_) {},
                        ),
                        AgentContextMeter(
                          snapshot: AgentSnapshot.fromJson({
                            'conversation': {'id': scope},
                            'tasks': <Object>[],
                            'contextUsage': {
                              'usedTokens': 1000,
                              'meterMaxTokens': 100000,
                            },
                            'sequence': 0,
                          }),
                        ),
                      ],
                    ),
                    Positioned(
                      right: 16,
                      bottom: 16,
                      child: TextButton(
                        onPressed: () async {
                          final next = scope == 'c1' ? 'c2' : 'c1';
                          await controller.select(next);
                          setState(() => scope = next);
                        },
                        child: const Text('切换会话'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Model popover hides on conversation switch.
      await tester.tap(find.text('Claude'));
      await tester.pumpAndSettle();
      expect(find.text('Gemini'), findsOneWidget);
      await tester.tap(find.text('切换会话'));
      await tester.pumpAndSettle();
      expect(find.text('Gemini'), findsNothing);

      // 2. Approval popover hides on conversation switch.
      await tester.tap(find.text('默认审批'));
      await tester.pumpAndSettle();
      expect(find.text('本对话执行与写入审批策略'), findsOneWidget);
      await tester.tap(find.text('切换会话'));
      await tester.pumpAndSettle();
      expect(find.text('本对话执行与写入审批策略'), findsNothing);

      // 3. Context menu popover hides when scopeKey changes.
      await tester.tap(find.byTooltip('添加上下文'));
      await tester.pumpAndSettle();
      expect(find.text('添加本地文件'), findsOneWidget);
      await tester.tap(find.text('切换会话'));
      await tester.pumpAndSettle();
      expect(find.text('添加本地文件'), findsNothing);

      // 4. Context meter popover hides when conversation id changes.
      await tester.tap(find.byType(AgentContextMeter));
      await tester.pumpAndSettle();
      expect(find.text('上下文窗口'), findsOneWidget);
      await tester.tap(find.text('切换会话'));
      await tester.pumpAndSettle();
      expect(find.text('上下文窗口'), findsNothing);

      // 5. Overview popover hides when scopeKey changes.
      await tester.tap(find.text('概览'));
      await tester.pumpAndSettle();
      expect(find.byType(AgentOverviewPanelContent), findsOneWidget);
      await tester.tap(find.text('切换会话'));
      await tester.pumpAndSettle();
      expect(find.byType(AgentOverviewPanelContent), findsNothing);
    },
  );

  testWidgets(
    'WorkspaceSidebarFooter account popover hides on route path change',
    (tester) async {
      String path = '/documents';
      await tester.pumpWidget(
        MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: Builder(
            builder: (context) => ensureDaShadTheme(
              context,
              child: StatefulBuilder(
                builder: (context, setState) => Scaffold(
                  body: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 240,
                        child: Column(
                          children: <Widget>[
                            const Spacer(),
                            WorkspaceSidebarFooter(
                              path: path,
                              username: '测试用户',
                              themePreference: 'system',
                              onToggleTheme: () {},
                              onQuickCapture: () {},
                              onAccountAction: (_) {},
                              onNavigate: (next) => setState(() => path = next),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() => path = '/blog'),
                        child: const Text('切换路由'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('测试用户'));
      await tester.pumpAndSettle();
      expect(find.text('个人资料'), findsOneWidget);

      await tester.tap(find.text('切换路由'));
      await tester.pumpAndSettle();
      expect(find.text('个人资料'), findsNothing);
    },
  );
}

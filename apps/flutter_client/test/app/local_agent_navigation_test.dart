import 'package:dio/dio.dart';
import 'package:dontsapp_client/app/donts_app.dart';
import 'package:dontsapp_client/data/session.dart';
import 'package:dontsapp_client/features/agent/agent_screen.dart';
import 'package:dontsapp_client/features/agent/local/local_agent_screen.dart';
import 'package:dontsapp_client/features/documents/documents_screen.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/device_clock.dart';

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

void main() {
  mockDeviceClock();

  testWidgets('本机入口只在支持的桌面出现，登录过期后本机链接不会取云端会话', (tester) async {
    DaMotion.disableContinuousAnimations = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(() {
      DaMotion.disableContinuousAnimations = false;
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });
    final calls = <Uri>[];
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          calls.add(request.uri);
          final data = switch (request.uri.path) {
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
    final selector = find.byType(LocalAgentSwitcher);
    expect(selector, supportsLocalAgent ? findsOneWidget : findsNothing);
    final local = supportsLocalAgent
        ? tester.widget<LocalAgentSwitcher>(selector).controller
        : null;
    if (local != null) {
      router.go('/agent?view=new');
      await tester.pumpAndSettle();
      Future<void> switchTo(String tab) async {
        await tester.tap(
          find.descendant(of: selector, matching: find.text(tab)),
        );
        await tester.pumpAndSettle();
      }

      await switchTo('本机');
      expect(find.byType(LocalAgentScreen), findsOneWidget);
      expect(
        router.routeInformationProvider.value.uri.toString(),
        '/agent?view=local',
      );
      await switchTo('云端');
      expect(find.byType(AgentScreen), findsOneWidget);
      expect(
        router.routeInformationProvider.value.uri.toString(),
        '/agent?view=new',
      );
      await switchTo('本机');
      expect(
        tester
            .widget<LocalAgentScreen>(find.byType(LocalAgentScreen))
            .controller,
        same(local),
      );
    }
    session.expire();
    await tester.pumpAndSettle();
    expect(selector, findsNothing);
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
}

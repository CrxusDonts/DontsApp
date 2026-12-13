import 'dart:typed_data';

// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/features/agent/agent_composer_card.dart';
import 'package:dontsapp_client/features/agent/agent_input_uploads.dart';
import 'package:dontsapp_client/features/agent/agent_mobile_composer_sheet.dart';
import 'package:dontsapp_client/features/agent/agent_mobile_layout.dart';
import 'package:dontsapp_client/features/agent/agent_quick_menu.dart';

void _noop() {}

Future<Map<String, dynamic>> _stubUpload({
  required String filename,
  required String mimeType,
  required Uint8List bytes,
  required String operationId,
}) async =>
    <String, dynamic>{};

void main() {
  Future<void> pumpComposer(
    WidgetTester tester, {
    required Size viewportSize,
    String initialText = '',
    double textScaleFactor = 1.0,
  }) async {
    tester.view.physicalSize = viewportSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = ApiClient(origin: Uri.parse('http://localhost'));
    final input = TextEditingController(text: initialText);
    final focusNode = FocusNode();
    final quickMenu = AgentQuickMenu(api, input, canTrigger: () => false);
    final uploads = AgentInputUploads(upload: _stubUpload);

    addTearDown(() {
      quickMenu.dispose();
      uploads.dispose();
      focusNode.dispose();
      input.dispose();
    });

    final base = workspaceTheme(Brightness.light);
    final mobileConfig = AgentMobileComposerConfig(
      modelSummary: 'GPT-6.2 Sol · 高',
      bypassApproval: true,
      contextPct: 0.2,
      hasContextSnapshot: false,
      inActiveConversation: true,
      onOpenModelSheet: _noop,
      onOpenApprovalSheet: _noop,
      onOpenContextSheet: _noop,
      onApplySkill: _noop,
    );

    await tester.pumpWidget(
      buildWorkspaceShadApp(
        themeMode: ThemeMode.light,
        appBuilder: (_) => MaterialApp(
          theme: base.copyWith(platform: TargetPlatform.android),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScaleFactor)),
            child: child!,
          ),
          home: Scaffold(
            body: AgentMobileScope(
              isMobileOverride: true,
              isCompanion: false,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: AgentComposerCard(
                  inputController: input,
                  focusNode: focusNode,
                  quickMenu: quickMenu,
                  uploads: uploads,
                  selectedDocuments: const <String, String>{},
                  selectedCaptures: const <String, String>{},
                  selectedSkills: const <String, String>{},
                  documentId: null,
                  captureId: null,
                  attachedExcerpt: null,
                  workflow: null,
                  hasPendingSteer: false,
                  hasSendableContentWithoutText: false,
                  canAttachContext: true,
                  canRemoveContext: true,
                  acceptsPageReference: (_) => false,
                  onDropPageReference: (_) {},
                  onDropFiles: (_) {},
                  busy: false,
                  preparingSend: false,
                  selectingFiles: false,
                  hasUnresolvedSubmission: false,
                  canSend: true,
                  sendLabel: '发送',
                  onSend: _noop,
                  activeRunningTask: false,
                  onStopRunningTask: null,
                  stopLabel: '停止',
                  onRemoveWorkflow: _noop,
                  onRemoveExcerpt: _noop,
                  onRemoveDocument: (_) {},
                  onRemoveCapture: (_) {},
                  onRemoveSkill: (_) {},
                  onPickFiles: _noop,
                  onPasteImage: _noop,
                  onOrganizeCapture: null,
                  onPickContext: (_) {},
                  onSelectQuickItem: (_) {},
                  modelControl: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    child: const Text('GPT-6.2 Sol · 高'),
                  ),
                  mobileConfig: mobileConfig,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'FoldableWide (840x590, textScaler 1.0) aligns +, model pill, TextField, hint, and send cleanly',
    (tester) async {
      await pumpComposer(tester, viewportSize: const Size(840, 590));

      final row = find.byKey(const ValueKey('agent-mobile-composer-row'));
      final plus = find.byKey(const ValueKey('agent-mobile-composer-plus'));
      final modelPill = find.byKey(
        const ValueKey('agent-foldable-inline-model-pill'),
      );
      final textField = find.byType(TextField);
      final hint = find.text('向 Agent 提问…');
      final send = find.byKey(const ValueKey('agent-mobile-composer-send'));

      expect(row, findsOneWidget);
      expect(plus, findsOneWidget);
      expect(modelPill, findsOneWidget);
      expect(textField, findsOneWidget);
      expect(hint, findsOneWidget);
      expect(send, findsOneWidget);

      // Row uses the 40dp control band plus 8dp top & bottom padding = 56dp.
      expect(tester.getSize(row).height, closeTo(56.0, 1.0));

      final plusCenterY = tester.getCenter(plus).dy;
      expect(tester.getCenter(modelPill).dy, closeTo(plusCenterY, 1.0));
      expect(tester.getCenter(textField).dy, closeTo(plusCenterY, 1.0));
      expect(tester.getCenter(hint).dy, closeTo(plusCenterY, 1.0));
      expect(tester.getCenter(send).dy, closeTo(plusCenterY, 1.0));
    },
  );

  testWidgets(
    'Compact mobile (390x844, textScaler 1.0) aligns +, TextField, hint, and send vertically',
    (tester) async {
      await pumpComposer(tester, viewportSize: const Size(390, 844));

      final row = find.byKey(const ValueKey('agent-mobile-composer-row'));
      final plus = find.byKey(const ValueKey('agent-mobile-composer-plus'));
      final modelPill = find.byKey(
        const ValueKey('agent-foldable-inline-model-pill'),
      );
      final textField = find.byType(TextField);
      final hint = find.text('向 Agent 提问…');
      final send = find.byKey(const ValueKey('agent-mobile-composer-send'));

      expect(plus, findsOneWidget);
      expect(modelPill, findsNothing);
      expect(textField, findsOneWidget);
      expect(hint, findsOneWidget);
      expect(send, findsOneWidget);

      expect(tester.getSize(row).height, closeTo(56.0, 1.0));

      final plusCenterY = tester.getCenter(plus).dy;
      expect(tester.getCenter(textField).dy, closeTo(plusCenterY, 1.0));
      expect(tester.getCenter(hint).dy, closeTo(plusCenterY, 1.0));
      expect(tester.getCenter(send).dy, closeTo(plusCenterY, 1.0));
    },
  );

  testWidgets(
    'FoldableWide keeps vertical alignment under 0.85x and 1.15x text scaling',
    (tester) async {
      for (final scale in <double>[0.85, 1.15]) {
        await pumpComposer(
          tester,
          viewportSize: const Size(840, 590),
          textScaleFactor: scale,
        );

        final plus = find.byKey(const ValueKey('agent-mobile-composer-plus'));
        final modelPill = find.byKey(
          const ValueKey('agent-foldable-inline-model-pill'),
        );
        final textField = find.byType(TextField);
        final hint = find.text('向 Agent 提问…');
        final send = find.byKey(const ValueKey('agent-mobile-composer-send'));

        final plusCenterY = tester.getCenter(plus).dy;
        expect(tester.getCenter(modelPill).dy, closeTo(plusCenterY, 1.0));
        expect(tester.getCenter(textField).dy, closeTo(plusCenterY, 1.0));
        expect(tester.getCenter(hint).dy, closeTo(plusCenterY, 1.0));
        expect(tester.getCenter(send).dy, closeTo(plusCenterY, 1.0));
      }
    },
  );

  testWidgets(
    'AgentMobileComposerRow centers an unpadded bare TextField on its own geometry',
    (tester) async {
      final base = workspaceTheme(Brightness.light);
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        buildWorkspaceShadApp(
          themeMode: ThemeMode.light,
          appBuilder: (_) => MaterialApp(
            theme: base,
            home: Scaffold(
              body: AgentMobileComposerRow(
                value: TextEditingValue.empty,
                textField: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 5,
                  style: const TextStyle(fontSize: 12, height: 1.2),
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                    hintText: '裸输入框提示',
                  ),
                ),
                hasSendableContentWithoutText: false,
                canSend: false,
                sendLabel: '发送',
                onSend: _noop,
                activeRunningTask: false,
                onStopRunningTask: null,
                stopLabel: '停止',
                busy: false,
                preparingSend: false,
                compacting: false,
                onOpenSheet: _noop,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final plus = find.byKey(const ValueKey('agent-mobile-composer-plus'));
      final textField = find.byType(TextField);
      final hint = find.text('裸输入框提示');
      final send = find.byKey(const ValueKey('agent-mobile-composer-send'));

      final plusCenterY = tester.getCenter(plus).dy;
      expect(tester.getSize(textField).height, lessThan(25.0));
      expect(tester.getCenter(textField).dy, closeTo(plusCenterY, 0.5));
      expect(tester.getCenter(hint).dy, closeTo(plusCenterY, 0.5));
      expect(tester.getCenter(send).dy, closeTo(plusCenterY, 0.5));
    },
  );

  testWidgets(
    'Multiline text expands TextField while keeping +, model pill, and send bottom-anchored and aligned',
    (tester) async {
      await pumpComposer(
        tester,
        viewportSize: const Size(840, 590),
        initialText: '第一行\n第二行\n第三行',
      );

      final plus = find.byKey(const ValueKey('agent-mobile-composer-plus'));
      final modelPill = find.byKey(
        const ValueKey('agent-foldable-inline-model-pill'),
      );
      final textField = find.byType(TextField);
      final send = find.byKey(const ValueKey('agent-mobile-composer-send'));

      expect(tester.getSize(textField).height, greaterThan(60.0));

      final plusCenterY = tester.getCenter(plus).dy;
      expect(tester.getCenter(modelPill).dy, closeTo(plusCenterY, 1.0));
      expect(tester.getCenter(send).dy, closeTo(plusCenterY, 1.0));
      expect(
        tester.getBottomLeft(textField).dy,
        closeTo(tester.getBottomLeft(plus).dy, 0.5),
      );
    },
  );
}

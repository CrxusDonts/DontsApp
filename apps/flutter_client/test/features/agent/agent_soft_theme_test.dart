import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/features/agent/agent_context_picker.dart';
import 'package:dontsapp_client/features/agent/agent_soft_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _PickerApi extends ApiClient {
  _PickerApi() : super(origin: Uri.parse('http://localhost'));
  final replies = <String, Completer<Object?>>{};

  @override
  Future<Object?> get(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) {
    final key = query?['q'] as String? ?? '';
    return (replies[key] = Completer<Object?>()).future;
  }
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Agent Soft scopes its $brightness palette and fonts', (
      tester,
    ) async {
      final appTheme = workspaceTheme(brightness)
          .copyWith(platform: TargetPlatform.macOS);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme,
          home: const Scaffold(
            body: Column(
              children: [
                Text('工作区'),
                AgentSoftTheme(child: Text('助手')),
              ],
            ),
          ),
        ),
      );
      final outside = tester.element(find.text('工作区'));
      final inside = tester.element(find.text('助手'));
      expect(outside.kb, appTheme.extension<KbTokens>());
      expect(outside.kb.fontUi, KbTokens.defaultFontUi);
      expect(Theme.of(inside).platform, TargetPlatform.macOS);
      expect(inside.kb.fontUi, outside.kb.fontUi);
      expect(inside.kb.fontMono, 'Agent JetBrains Mono');
      expect(inside.kb.radiusPanel, 20);
      expect(inside.kb.radiusHeroPanel, outside.kb.radiusHeroPanel);
      expect(inside.kb.blurGlass, outside.kb.blurGlass);
      expect(inside.kb.shadowGlass, outside.kb.shadowGlass);
      expect(inside.kb.glow, outside.kb.glow);
      expect(inside.kb.amber, outside.kb.amber);
      expect(inside.kb.surface, outside.kb.surface);
      expect(inside.kb.canvas, outside.kb.canvas);
      expect(inside.kb.ink, outside.kb.ink);
      expect(inside.kb.hairline, outside.kb.hairline);
      expect(inside.kb.agentPanel().color, outside.kb.glass);
      expect(
        inside.kb.agentPanel(floating: true).color,
        outside.kb.readingSurfaceSolid,
      );
      expect(Theme.of(inside).colorScheme, Theme.of(outside).colorScheme);
    });
  }

  testWidgets(
    'reference picker ignores stale responses and selects a page with the keyboard',
    (tester) async {
      final api = _PickerApi();
      Map<String, dynamic>? chosen;
      await tester.pumpWidget(
        MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: Scaffold(
            body: AgentSoftTheme(
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    chosen = await showAgentContextPicker(
                      context,
                      api: api,
                      type: 'document',
                    );
                  },
                  child: const Text('引用'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('引用'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final input = find.byType(TextField);
      expect(tester.element(input).kb.fontMono, 'Agent JetBrains Mono');
      await tester.enterText(input, '草稿');
      api.replies['']!.complete([
        {'id': 'obsolete', 'title': '上一轮结果'},
      ]);
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.text('上一轮结果'), findsNothing);
      await tester.pump(const Duration(milliseconds: 250));
      api.replies['草稿']!.complete([
        {'id': 'first', 'title': '第一篇草稿'},
        {'id': 'second', 'title': '第二篇草稿'},
      ]);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(chosen?['id'], 'second');
      expect(input, findsNothing);
    },
  );
}

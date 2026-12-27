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
      expect(outside.da, appTheme.extension<DaTokens>());
      expect(outside.da.fontUi, DaTokens.defaultFontUi);
      expect(Theme.of(inside).platform, TargetPlatform.macOS);
      expect(inside.da.fontUi, outside.da.fontUi);
      expect(inside.da.fontMono, 'Agent JetBrains Mono');
      expect(inside.da.radiusPanel, outside.da.radiusPanel);
      expect(inside.da.radiusHeroPanel, outside.da.radiusHeroPanel);
      expect(inside.da.radiusControl, outside.da.radiusControl);
      expect(inside.da.shadowGlass, outside.da.shadowGlass);
      expect(inside.da.glow, outside.da.glow);
      expect(inside.da.amber, outside.da.amber);
      expect(inside.da.surface, outside.da.surface);
      expect(inside.da.canvas, outside.da.canvas);
      expect(inside.da.ink, outside.da.ink);
      expect(inside.da.hairline, outside.da.hairline);
      expect(inside.da.agentPanel().color, outside.da.glass);
      expect(
        inside.da.agentPanel(floating: true).color,
        outside.da.glassChrome,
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
      expect(tester.element(input).da.fontMono, 'Agent JetBrains Mono');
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

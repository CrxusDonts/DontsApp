import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/documents/workspace_home_quick_actions.dart';
import 'package:dontsapp_client/ui/core/da_press_feedback.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {bool reduced = false}) => MaterialApp(
  theme: workspaceTheme(Brightness.light),
  home: Scaffold(
    body: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: Center(child: child),
      ),
    ),
  ),
);

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Finder _ring(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate(
    (w) =>
        w is DecoratedBox &&
        w.position == DecorationPosition.foreground &&
        w.decoration is BoxDecoration &&
        (w.decoration as BoxDecoration).border != null,
  ),
);

void main() {
  for (final compact in [false, true]) {
    testWidgets('quick actions use one Tab stop each, compact=$compact', (
      tester,
    ) async {
      final actions = <String>[];
      await tester.pumpWidget(
        _app(
          SizedBox(
            width: compact ? 360 : 780,
            child: WorkspaceHomeQuickActions(
              compact: compact,
              onCreate: () => actions.add('new'),
              onQuickCapture: () => actions.add('note'),
              onImportMarkdown: () => actions.add('markdown'),
              onImportHtml: () => actions.add('html'),
              onAskAgent: () => actions.add('agent'),
            ),
          ),
          reduced: compact,
        ),
      );
      final initial = tester.getRect(find.text('新建页面'));
      await _press(tester, LogicalKeyboardKey.tab);
      expect(_ring('新建页面'), findsOneWidget);
      expect(tester.getRect(find.text('新建页面')), initial);
      await _press(tester, LogicalKeyboardKey.enter);
      await _press(tester, LogicalKeyboardKey.tab);
      expect(_ring('新建页面'), findsNothing);
      expect(_ring('随手记'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.space);
      await _press(tester, LogicalKeyboardKey.tab);
      expect(_ring('导入'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(find.text('导入 Markdown'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(_ring('导入'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.tab);
      expect(_ring('问 Agent'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.numpadEnter);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await _press(tester, LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(_ring('导入'), findsOneWidget);
      expect(actions, ['new', 'note', 'agent']);
    });
  }

  testWidgets(
    'skip disabled rows and leave nested actions and shortcuts to their owner',
    (tester) async {
      const radius = BorderRadius.all(Radius.circular(10));
      final log = <String>[];
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              DaPressFeedback(
                enabled: false,
                focusRadius: radius,
                onTap: () => log.add('disabled'),
                child: const Text('停用'),
              ),
              DaPressFeedback(
                focusRadius: radius,
                onTap: () => log.add('parent'),
                child: Row(
                  children: [
                    const Text('卡片'),
                    DaPressFeedback(
                      focusRadius: radius,
                      onTap: () => log.add('child'),
                      child: const Text('详情'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      await _press(tester, LogicalKeyboardKey.tab);
      expect(_ring('卡片'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await _press(tester, LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      expect(log, isEmpty);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await _press(tester, LogicalKeyboardKey.tab);
      expect(_ring('卡片'), findsNothing);
      expect(_ring('详情'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(log, ['parent', 'child']);
    },
  );
}

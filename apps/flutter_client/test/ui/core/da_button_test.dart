import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

void main() {
  testWidgets('a missing action dims, leaves the tab order and re-enables', (
    tester,
  ) async {
    final first = FocusNode();
    final second = FocusNode();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    var count = 0;
    Future<void> show(bool ready) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ensureDaShadTheme(
                context,
                child: Row(
                  children: [
                    daButton(
                      variant: ShadButtonVariant.outline,
                      focusNode: first,
                      onPressed: ready ? () => count++ : null,
                      child: const Text('测试连接'),
                    ),
                    daButton(
                      focusNode: second,
                      onPressed: () {},
                      child: const Text('返回'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(false);
    final button = find.widgetWithText(ShadButton, '测试连接');
    expect(tester.widget<ShadButton>(button).enabled, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(first.hasFocus, isFalse);
    expect(second.hasFocus, isTrue);
    await tester.tapAt(tester.getCenter(button));
    await tester.pumpAndSettle();
    expect(count, 0);
    await show(true);
    expect(tester.widget<ShadButton>(button).enabled, isTrue);
    first.requestFocus();
    await tester.pumpAndSettle();
    expect(first.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(count, 1);
  });

  testWidgets(
    'desktop forms keep the active ring in view without pinning wheel scroll',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(940, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final middle = FocusNode();
      final next = FocusNode();
      addTearDown(middle.dispose);
      addTearDown(next.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ensureDaShadTheme(
                context,
                child: DaFormScrollView(
                  fadeEdges: true,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const SizedBox(height: 520),
                      daButton(
                        focusNode: middle,
                        onPressed: () {},
                        child: const Text('测试连接'),
                      ),
                      const SizedBox(height: 120),
                      daButton(
                        focusNode: next,
                        onPressed: () {},
                        child: const Text('保存'),
                      ),
                      const SizedBox(height: 440),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      middle.requestFocus();
      await tester.pumpAndSettle();
      await tester.binding.setSurfaceSize(const Size(820, 430));
      await tester.pumpAndSettle();
      final current = find.widgetWithText(ShadButton, '测试连接');
      expect(middle.hasFocus, isTrue);
      expect(tester.getBottomLeft(current).dy, closeTo(398, 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final save = find.widgetWithText(ShadButton, '保存');
      expect(next.hasFocus, isTrue);
      expect(tester.getBottomLeft(save).dy, closeTo(398, 1));
      final scroll = Scrollable.of(tester.element(save)).position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(scroll.pixels, scroll.maxScrollExtent);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(middle.hasFocus, isTrue);
      expect(tester.getTopLeft(current).dy, closeTo(32, 1));
    },
  );
}

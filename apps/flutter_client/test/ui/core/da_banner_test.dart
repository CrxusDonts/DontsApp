import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

void main() {
  testWidgets('notices and labels use the same semantic foreground and tint', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      final da = DaTokens.forBrightness(brightness);
      const label = '保存尚未确认';
      await tester.pumpWidget(
        MaterialApp(
          theme: workspaceTheme(brightness),
          home: const Scaffold(
            body: Column(
              children: [
                DaBanner.notice(message: label, tone: DaStatusTone.warning),
                DaStatusPill(label: label, tone: DaStatusTone.warning),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final labels = tester.widgetList<Text>(find.text(label));
      expect(labels.map((text) => text.style?.color), [da.warning, da.warning]);
      final icon = tester.widget<Icon>(find.byIcon(LucideIcons.triangleAlert));
      expect(icon.color, da.warning);
      expect(
        find.byWidgetPredicate((widget) {
          if (widget is! Container) return false;
          return switch (widget.decoration) {
            BoxDecoration(:final color) => color == da.warningTint,
            _ => false,
          };
        }),
        findsNWidgets(2),
      );
      for (final tone in DaStatusTone.values) {
        final (:bg, :fg) = tone.colors(da);
        final a = bg.computeLuminance() + 0.05;
        final b = fg.computeLuminance() + 0.05;
        expect(
          a > b ? a / b : b / a,
          greaterThanOrEqualTo(4.5),
          reason: tone.name,
        );
      }
    }
  });

  testWidgets('inline errors can be measured by an alert dialog', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AlertDialog(
            title: Text('删除失败'),
            content: DaBanner.notice(message: '删除尚未确认，请稍后重试。'),
            actions: [Text('返回')],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('删除尚未确认，请稍后重试。').hitTestable(), findsOneWidget);
  });

  testWidgets('narrow notice keeps retry and dismiss separately reachable', (
    tester,
  ) async {
    var dismissed = 0;
    var retried = 0;
    const error = '暂时无法读取已删除的页面，请重试。';
    for (final width in [540.0, 275.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: width,
              child: DaBanner.notice(
                message: error,
                trailing: TextButton(
                  onPressed: () => retried++,
                  child: const Text('重新读取并核对'),
                ),
                onDismiss: () => dismissed++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final action = find.text('重新读取并核对');
      final text = tester.getRect(find.text(error));
      final button = tester.getRect(action);
      if (width < 420) {
        expect(button.top, greaterThan(text.bottom));
      } else {
        expect(button.left, greaterThan(text.right));
      }
      await tester.tap(action);
      await tester.tap(find.byTooltip('关闭提示'));
      expect(tester.takeException(), isNull);
    }
    expect(dismissed, 2);
    expect(retried, 2);
  });
}

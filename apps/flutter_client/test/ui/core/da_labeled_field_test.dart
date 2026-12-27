import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'labels stay above empty, focused and filled fields at large sizes',
    (tester) async {
      for (final mode in Brightness.values) {
        for (final expand in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: workspaceTheme(mode),
              home: Scaffold(
                body: Center(
                  child: MediaQuery(
                    data: const MediaQueryData(
                      textScaler: TextScaler.linear(1.6),
                    ),
                    child: SizedBox(
                      width: 242,
                      height: 254,
                      child: DaLabeledField(
                        key: ValueKey((mode, expand)),
                        label: '模型服务的显示名称',
                        expand: expand,
                        child: TextField(
                          expands: expand,
                          maxLines: expand ? null : 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final field = find.byType(TextField);
          final label = find.text('模型服务的显示名称');
          final before = tester.getRect(label);
          final input = tester.getRect(field);
          expect(before.bottom, lessThan(input.top));
          expect(before.left, input.left);
          await tester.tap(field);
          await tester.pumpAndSettle();
          await tester.enterText(field, '隔离验证模型');
          await tester.pumpAndSettle();
          expect(tester.getRect(label), before);
          expect(tester.getRect(field), input);
          expect(find.bySemanticsLabel('模型服务的显示名称'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}

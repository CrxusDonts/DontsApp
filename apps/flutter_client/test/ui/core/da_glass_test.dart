import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'DaReadingSheet paints rim behind clipped child without foregroundPainter',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: const Scaffold(
            body: SizedBox(
              width: 400,
              height: 300,
              child: DaReadingSheet(
                child: SizedBox.expand(key: ValueKey('embedded-host')),
              ),
            ),
          ),
        ),
      );

      final sheetFinder = find.byType(DaReadingSheet);
      final backgrounds = tester.widgetList<DecoratedBox>(
        find.descendant(of: sheetFinder, matching: find.byType(DecoratedBox)),
      );
      expect(
        backgrounds.where(
          (box) => box.position == DecorationPosition.foreground,
        ),
        isEmpty,
      );
      expect(
        backgrounds
            .map((box) => box.decoration)
            .whereType<BoxDecoration>()
            .any((decoration) => decoration.border != null),
        isTrue,
      );
      expect(
        tester
            .widgetList<CustomPaint>(
              find.descendant(
                of: sheetFinder,
                matching: find.byType(CustomPaint),
              ),
            )
            .where((paint) => paint.foregroundPainter != null),
        isEmpty,
        reason: 'Painting over a platform view prevents WKWebView from receiving clicks.',
      );
      expect(
        find.descendant(of: sheetFinder, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('embedded-host')), findsOneWidget);
    },
  );
}

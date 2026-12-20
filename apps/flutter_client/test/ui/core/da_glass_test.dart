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
                solid: true,
                child: SizedBox.expand(key: ValueKey('embedded-host')),
              ),
            ),
          ),
        ),
      );

      final sheetFinder = find.byType(DaReadingSheet);
      final paints = tester
          .widgetList<CustomPaint>(
            find.descendant(of: sheetFinder, matching: find.byType(CustomPaint)),
          )
          .toList();
      expect(paints, hasLength(1));
      expect(paints.single.painter, isNotNull);
      expect(
        paints.single.foregroundPainter,
        isNull,
        reason:
            'A foregroundPainter over PlatformView triggers macOS FlutterMutatorView hit-test blocking.',
      );
      expect(
        find.descendant(of: sheetFinder, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('embedded-host')), findsOneWidget);
    },
  );
}

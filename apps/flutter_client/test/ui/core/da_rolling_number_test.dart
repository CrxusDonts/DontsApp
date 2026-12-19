import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap(Widget child, {bool reduced = false}) {
    return MaterialApp(
      theme: workspaceTheme(Brightness.light),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Scaffold(
          body: Align(alignment: Alignment.topLeft, child: child),
        ),
      ),
    );
  }

  testWidgets(
    'DaRollingNumber transitions smoothly across digit count change 9 -> 10 -> 9 and settles cleanly',
    (tester) async {
      var value = '9';
      late StateSetter setHostState;
      const style = TextStyle(fontSize: 32, fontWeight: FontWeight.w500);

      await tester.pumpWidget(
        wrap(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return DaRollingNumber(
                key: const ValueKey('rolling'),
                value: value,
                style: style,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final finder = find.byKey(const ValueKey('rolling'));
      final singleDigitWidth = tester.getSize(finder).width;
      expect(find.text('9'), findsOneWidget);

      setHostState(() => value = '10');
      await tester.pump();
      // Frame 0 width starts near single digit rather than snapping immediately.
      expect(tester.getSize(finder).width, closeTo(singleDigitWidth, 1.0));
      expect(find.byType(ClipRect), findsWidgets);

      await tester.pump(const Duration(milliseconds: 140));
      final midWidth = tester.getSize(finder).width;
      expect(midWidth, greaterThan(singleDigitWidth));

      await tester.pumpAndSettle();
      final twoDigitWidth = tester.getSize(finder).width;
      expect(twoDigitWidth, greaterThan(midWidth));
      expect(find.text('10'), findsOneWidget);
      expect(find.byType(ClipRect), findsNothing);

      // Collapsing 10 -> 9 smoothly narrows width and settles cleanly.
      setHostState(() => value = '9');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      expect(tester.getSize(finder).width, lessThan(twoDigitWidth));
      expect(tester.getSize(finder).width, greaterThan(singleDigitWidth));

      await tester.pumpAndSettle();
      expect(tester.getSize(finder).width, closeTo(singleDigitWidth, 0.5));
      expect(find.text('9'), findsOneWidget);
    },
  );

  testWidgets('DaRollingNumber and DaFigure jump immediately under reduced motion', (
    tester,
  ) async {
    var count = '9';
    late StateSetter setHostState;

    await tester.pumpWidget(
      wrap(
        reduced: true,
        StatefulBuilder(
          builder: (context, setState) {
            setHostState = setState;
            return DaFigure(size: DaFigureSize.hero, value: count, unit: '天');
          },
        ),
      ),
    );
    await tester.pump();

    setHostState(() => count = '12');
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.textContaining('12', findRichText: true), findsOneWidget);
  });
}

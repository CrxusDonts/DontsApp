import 'package:dontsapp_client/ui/core/ui_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap(Widget child, {bool reduced = false}) {
    return MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 240, child: child),
        ),
      ),
    );
  }

  testWidgets(
    'DaReflowColumn FLIP-animates reordered keyed children and converges cleanly',
    (tester) async {
      var order = <String>['a', 'b', 'c'];
      late StateSetter setHostState;

      await tester.pumpWidget(
        wrap(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return DaReflowColumn(
                spacing: 8,
                children: <Widget>[
                  for (final id in order)
                    SizedBox(key: ValueKey<String>(id), height: 32, child: Text(id)),
                ],
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final startA = tester.getTopLeft(find.text('a')).dy;
      final startC = tester.getTopLeft(find.text('c')).dy;
      expect(startC, greaterThan(startA));

      setHostState(() => order = <String>['c', 'b', 'a']);
      await tester.pump();
      // On frame 0, visual position preserves the previous frame's offset.
      expect(tester.getTopLeft(find.text('a')).dy, closeTo(startA, 0.5));
      expect(tester.getTopLeft(find.text('c')).dy, closeTo(startC, 0.5));

      await tester.pump(const Duration(milliseconds: 120));
      final midA = tester.getTopLeft(find.text('a')).dy;
      final midC = tester.getTopLeft(find.text('c')).dy;
      expect(midA, greaterThan(startA));
      expect(midA, lessThan(startC));
      expect(midC, lessThan(startC));
      expect(midC, greaterThan(startA));

      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('a')).dy, closeTo(startC, 0.5));
      expect(tester.getTopLeft(find.text('c')).dy, closeTo(startA, 0.5));
    },
  );

  testWidgets(
    'DaReflowGrid animates masonry reflows on item removal and settles with zero tickers under reduced motion',
    (tester) async {
      var items = <(String, double)>[
        ('k1', 40),
        ('k2', 80),
        ('k3', 50),
        ('k4', 60),
      ];
      late StateSetter setHostState;

      Widget buildGrid({bool reduced = false}) => wrap(
        reduced: reduced,
        StatefulBuilder(
          builder: (context, setState) {
            setHostState = setState;
            return DaReflowGrid(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              masonry: true,
              children: <Widget>[
                for (final (id, h) in items)
                  SizedBox(key: ValueKey<String>(id), height: h, child: Text(id)),
              ],
            );
          },
        ),
      );

      await tester.pumpWidget(buildGrid());
      await tester.pumpAndSettle();

      final startK4 = tester.getTopLeft(find.text('k4'));
      // Remove k2 so k4 shifts into the freed spot.
      setHostState(() => items = <(String, double)>[('k1', 40), ('k3', 50), ('k4', 60)]);
      await tester.pump();
      expect(tester.getTopLeft(find.text('k4')), startK4);

      await tester.pump(const Duration(milliseconds: 120));
      final midK4 = tester.getTopLeft(find.text('k4'));
      expect(midK4, isNot(equals(startK4)));

      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Reduced motion jumps immediately without scheduling ticks.
      await tester.pumpWidget(buildGrid(reduced: true));
      setHostState(() => items = <(String, double)>[('k4', 60), ('k1', 40)]);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );
}

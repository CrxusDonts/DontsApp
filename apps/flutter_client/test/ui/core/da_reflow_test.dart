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

  testWidgets('grid follows the new column widths on the first resize frame', (
    tester,
  ) async {
    Widget buildGrid(double width, int columns) => wrap(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: DaReflowGrid(
            crossAxisCount: columns,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            masonry: true,
            children: [
              for (final id in ['a', 'b', 'c'])
                SizedBox(key: ValueKey(id), height: 36, child: Text(id)),
            ],
          ),
        ),
      ),
    );
    for (final (width, columns) in [
      (240.0, 3),
      (182.0, 1),
      (205.0, 2),
      (240.0, 2),
      (240.0, 3),
    ]) {
      await tester.pumpWidget(buildGrid(width, columns));
      final grid = tester.getRect(find.byType(DaReflowGrid));
      final cells = [
        for (final key in ['a', 'b', 'c'])
          tester.getRect(find.byKey(ValueKey(key))),
      ];
      for (final (index, cell) in cells.indexed) {
        expect(cell.left, greaterThanOrEqualTo(grid.left));
        expect(cell.right, lessThanOrEqualTo(grid.right + 0.01));
        expect(cell.bottom, lessThanOrEqualTo(grid.bottom));
        for (final previous in cells.take(index)) {
          expect(cell.overlaps(previous), isFalse);
        }
      }
      expect(tester.binding.hasScheduledFrame, isFalse);
    }
  });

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
                    SizedBox(
                      key: ValueKey<String>(id),
                      height: 32,
                      child: Text(id),
                    ),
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
                  SizedBox(
                    key: ValueKey<String>(id),
                    height: h,
                    child: Text(id),
                  ),
              ],
            );
          },
        ),
      );

      await tester.pumpWidget(buildGrid());
      await tester.pumpAndSettle();

      final startK4 = tester.getTopLeft(find.text('k4'));
      // Remove k2 so k4 shifts into the freed spot.
      setHostState(
        () => items = <(String, double)>[('k1', 40), ('k3', 50), ('k4', 60)],
      );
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

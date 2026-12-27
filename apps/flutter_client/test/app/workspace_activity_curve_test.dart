import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/documents/workspace_activity_curve.dart';
import 'package:dontsapp_client/features/documents/workspace_activity_data.dart';
import 'package:dontsapp_client/features/documents/workspace_activity_heatmap.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'WorkspaceActivityCurve scrubs horizontally with pointer drag and animates now-marker',
    (tester) async {
      final days = List<DateTime>.generate(7, (i) => DateTime(2026, 12, 1 + i));
      const scores = [1, 4, 2, 7, 3, 5, 6];
      var selected = 6;

      Widget wrap(int active, void Function(int) onSelect) => MaterialApp(
        theme: workspaceTheme(Brightness.light),
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: Builder(
              builder: (context) => WorkspaceActivityCurve(
                tokens: context.da,
                compact: false,
                days: days,
                scores: scores,
                selectedIndex: active,
                onSelectIndex: onSelect,
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(wrap(selected, (next) => selected = next));
      // Mid-flight during springFluid draw-in: ticker is still active before settling.
      await tester.pump(const Duration(milliseconds: 60));
      // A resting chart must let the desktop render loop go idle.
      await tester.pump(const Duration(seconds: 4));
      expect(tester.binding.transientCallbackCount, 0);

      final box = find.byType(WorkspaceActivityCurve);
      final rect = tester.getRect(box);
      final gesture = await tester.startGesture(
        Offset(rect.right - 8, rect.center.dy),
      );
      await tester.pump();
      await gesture.moveTo(Offset(rect.left + 8, rect.center.dy));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(selected, 0);

      // Updating selectedIndex drives springSnappy now-marker glide cleanly.
      await tester.pumpWidget(wrap(3, (next) => selected = next));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'WorkspaceActivityHeatmap uses DaDisclosureChevron for day details toggle',
    (tester) async {
      final days = List<DateTime>.generate(7, (i) => DateTime(2026, 12, 1 + i));
      final sampleCounts = WorkspaceActivityCounts.fromJson({
        'editedPages': 1,
        'newCaptures': 1,
        'activeConversations': 0,
      });
      var expanded = false;

      Widget buildCard(bool isExpanded) => MaterialApp(
        theme: workspaceTheme(Brightness.light),
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: WorkspaceActivityHeatmap(
              compact: false,
              currentYear: 2026,
              days: days,
              selected: days.last,
              countsOn: (_) => sampleCounts,
              expanded: isExpanded,
              onToggleDetails: () => expanded = !expanded,
              onSelect: (_) {},
              onPrevious: null,
              onNext: null,
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildCard(false));
      await tester.pumpAndSettle();

      final chevron = tester.widget<DaDisclosureChevron>(
        find.byType(DaDisclosureChevron),
      );
      expect(chevron.expanded, isFalse);

      await tester.pumpWidget(buildCard(true));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DaDisclosureChevron>(find.byType(DaDisclosureChevron))
            .expanded,
        isTrue,
      );
    },
  );
}

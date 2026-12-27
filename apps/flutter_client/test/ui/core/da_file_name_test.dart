import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/agent/agent_workspace_inspection.dart';
import 'package:dontsapp_client/features/captures/capture_widgets.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child, {double scale = 1}) => MaterialApp(
  theme: workspaceTheme(Brightness.light),
  home: Scaffold(
    body: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: Center(child: child),
      ),
    ),
  ),
);

void main() {
  const name = '运河沿岸的旧书店与阅读空间走访材料-第十二次修订🌱.html';
  testWidgets(
    'long attachments and tags keep the remove control inside a narrow capture',
    (tester) async {
      var deleted = false;
      for (final scale in [1.0, 1.7]) {
        await tester.pumpWidget(
          _wrap(
            SizedBox(
              width: 212,
              child: Wrap(
                children: [
                  CaptureTagChip(
                    label: name,
                    isFile: true,
                    prefix: '',
                    deleteTooltip: '删除附件',
                    onDelete: () => deleted = true,
                  ),
                  CaptureTagChip(label: '走访' * 35, onDelete: () {}),
                ],
              ),
            ),
            scale: scale,
          ),
        );
        expect(find.text('.html'), findsOneWidget);
        expect(find.bySemanticsLabel(name), findsOneWidget);
        expect(
          tester.getRect(find.text('.html')).right,
          lessThan(tester.getRect(find.byTooltip('删除附件')).left),
        );
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.byTooltip('删除附件'));
      expect(deleted, isTrue);
    },
  );

  testWidgets('the source version stays next to its extension', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const SizedBox(
          width: 172,
          child: DaFileName(
            name,
            suffix: ' · v3',
            style: TextStyle(fontSize: 12),
          ),
        ),
      ),
    );
    expect(find.text('.html · v3'), findsOneWidget);
    expect(find.bySemanticsLabel('$name · v3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('short names, dotfiles and tiny slots do not split or overflow', (
    tester,
  ) async {
    for (final entry in ['notes.md', '.env', 'a.', 'draft', name]) {
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: entry == name ? 20 : 120,
            child: DaFileName(entry, style: const TextStyle(fontSize: 13)),
          ),
        ),
      );
      expect(find.text(entry), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'the active output stays visible and keyboard activation selects another file',
    (tester) async {
      var selected = 4;
      var width = 560.0;
      late StateSetter change;
      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (context, update) {
              change = update;
              return SizedBox(
                width: width,
                child: DaHorizontalStrip(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < 5; i++)
                          AgentWorkspaceItemPill(
                            key: ValueKey(i),
                            icon: Icons.article,
                            isFile: true,
                            label: '工作区产物的多种格式与预览文件-$i.xlsx',
                            badge: 'v2',
                            selected: selected == i,
                            onTap: () => update(() => selected = i),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final strip = find.byType(DaHorizontalStrip);
      void check(int index) {
        final active = tester.getRect(find.byKey(ValueKey(index)));
        final bounds = tester.getRect(strip);
        expect(active.left, greaterThanOrEqualTo(bounds.left - 1));
        expect(active.right, lessThanOrEqualTo(bounds.right + 1));
      }

      check(4);
      change(() => width = 252);
      await tester.pumpAndSettle();
      check(4);
      change(() => selected = 2);
      await tester.pumpAndSettle();
      check(2);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(selected, 0);
      check(0);
      expect(tester.takeException(), isNull);
    },
  );
}

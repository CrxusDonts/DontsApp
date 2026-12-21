// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/documents/document_outline.dart';
import 'package:dontsapp_client/features/documents/document_outline_panel.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

void main() {
  test('extracts nested headings, keeps block ids and ignores empty or invalid headings', () {
    final entries = deriveDocumentOutline({
      'type': 'doc',
      'content': [
        {
          'type': 'heading',
          'attrs': {'blockId': 'one', 'level': 1},
          'content': [
            {'type': 'text', 'text': ' 第一章 '},
          ],
        },
        {
          'type': 'blockquote',
          'content': [
            {
              'type': 'heading',
              'attrs': {'blockId': 'two', 'level': 3},
              'content': [
                {'type': 'text', 'text': '小节'},
              ],
            },
          ],
        },
        {
          'type': 'heading',
          'attrs': {'blockId': '', 'level': 2},
          'content': [
            {'type': 'text', 'text': '无效'},
          ],
        },
        {
          'type': 'heading',
          'attrs': {'blockId': 'empty', 'level': 2},
        },
      ],
    });
    expect(entries.map((e) => (e.blockId, e.title, e.level)), [
      ('one', '第一章', 1),
      ('two', '小节', 3),
    ]);
  });

  testWidgets(
    'DocumentOutlinePanel renders Native transparent chrome with 0.5px hairline',
    (tester) async {
      String? jumped;
      await tester.pumpWidget(
        MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: Scaffold(
            body: SizedBox(
              width: 280,
              height: 600,
              child: DocumentOutlinePanel(
                content: const {
                  'type': 'doc',
                  'content': [
                    {
                      'type': 'heading',
                      'attrs': {'blockId': 'h1', 'level': 1},
                      'content': [
                        {'type': 'text', 'text': '轻透暖纸标题'},
                      ],
                    },
                  ],
                },
                onOpen: (id) => jumped = id,
                onClose: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final header = tester.widget<Container>(
        find.byWidgetPredicate((widget) {
          if (widget is! Container) return false;
          final d = widget.decoration;
          return d is BoxDecoration &&
              d.border is Border &&
              (d.border! as Border).bottom.color == DaTokens.light.hairline &&
              (d.border! as Border).bottom.width == 0.5;
        }),
      );
      expect(header, isNotNull);
      expect(find.text('1'), findsOneWidget);
      await tester.tap(find.text('轻透暖纸标题'));
      expect(jumped, 'h1');
    },
  );

  testWidgets(
    'DocumentOutlinePanel glides active indicator across headings on tap and external activeBlockId sync',
    (tester) async {
      String? jumped;
      String? activeBlockId = 'h1';
      const doc = <String, dynamic>{
        'type': 'doc',
        'content': [
          {
            'type': 'heading',
            'attrs': {'blockId': 'h1', 'level': 1},
            'content': [
              {'type': 'text', 'text': '第一节'},
            ],
          },
          {
            'type': 'heading',
            'attrs': {'blockId': 'h2', 'level': 2},
            'content': [
              {'type': 'text', 'text': '第二节'},
            ],
          },
          {
            'type': 'heading',
            'attrs': {'blockId': 'h3', 'level': 2},
            'content': [
              {'type': 'text', 'text': '第三节'},
            ],
          },
        ],
      };

      Widget buildPanel() => MaterialApp(
        theme: workspaceTheme(Brightness.light),
        home: Scaffold(
          body: SizedBox(
            width: 280,
            height: 600,
            child: DocumentOutlinePanel(
              content: doc,
              activeBlockId: activeBlockId,
              onOpen: (id) => jumped = id,
              onClose: () {},
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildPanel());
      await tester.pumpAndSettle();

      final pill = find.byKey(const ValueKey('document-outline-active-pill'));
      final firstTop = tester.getRect(find.text('第一节')).top;
      final thirdTop = tester.getRect(find.text('第三节')).top;
      expect(tester.getRect(pill).top, lessThan(firstTop));

      // External scroll-sync update moves the sliding indicator smoothly.
      activeBlockId = 'h3';
      await tester.pumpWidget(buildPanel());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final midTop = tester.getRect(pill).top;
      expect(midTop, greaterThan(firstTop - 16));
      expect(midTop, lessThan(thirdTop));

      await tester.pumpAndSettle();
      expect(tester.getRect(pill).top, lessThanOrEqualTo(thirdTop));
      expect(tester.getRect(pill).bottom, greaterThanOrEqualTo(thirdTop));

      await tester.tap(find.text('第二节'));
      await tester.pumpAndSettle();
      expect(jumped, 'h2');
    },
  );

  testWidgets(
    'DocumentOutlinePanel scrolls both down and up to keep activeBlockId visible and clears selection on null',
    (tester) async {
      String? activeBlockId = 'h0';
      final longDoc = <String, dynamic>{
        'type': 'doc',
        'content': [
          for (var i = 0; i < 24; i++)
            {
              'type': 'heading',
              'attrs': {'blockId': 'h$i', 'level': i == 0 ? 1 : 2},
              'content': [
                {'type': 'text', 'text': '第 $i 节标题'},
              ],
            },
        ],
      };

      Widget buildPanel() => MaterialApp(
        theme: workspaceTheme(Brightness.light),
        home: Scaffold(
          body: SizedBox(
            width: 280,
            height: 260,
            child: DocumentOutlinePanel(
              content: longDoc,
              activeBlockId: activeBlockId,
              onOpen: (_) {},
              onClose: () {},
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildPanel());
      await tester.pumpAndSettle();

      final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(scroll.position.pixels, 0.0);

      // Jump to bottom heading: panel scrolls down smoothly.
      activeBlockId = 'h23';
      await tester.pumpWidget(buildPanel());
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, greaterThan(100.0));

      // Jump back to top heading: panel must also scroll UP (not stuck via keepVisibleAtEnd).
      activeBlockId = 'h0';
      await tester.pumpWidget(buildPanel());
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, closeTo(0.0, 2.0));

      // Resetting activeBlockId to null (e.g. switching documents) clears active pill cleanly.
      activeBlockId = null;
      await tester.pumpWidget(buildPanel());
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const ValueKey('document-outline-active-pill'))),
        Size.zero,
      );
    },
  );
}

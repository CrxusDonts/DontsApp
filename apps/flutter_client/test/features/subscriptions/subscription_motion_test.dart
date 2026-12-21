import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_article_blocks.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_models.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_sources.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrapSubscriptionApp(Widget child, {bool disableAnimations = false}) {
  return buildWorkspaceShadApp(
    themeMode: ThemeMode.light,
    appBuilder: (_) => MaterialApp(
      theme: workspaceTheme(Brightness.light),
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: disableAnimations),
        child: inner!,
      ),
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  testWidgets(
    'SubscriptionArticleTransition turns with DaMotion.springSnappy and settles cleanly on rapid switches',
    (tester) async {
      var id = 'art-1';
      var index = 0;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _wrapSubscriptionApp(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return SubscriptionArticleTransition(
                id: id,
                index: index,
                child: Text('文章:$id'),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Rapid consecutive turns should restart cleanly rather than dropping.
      setHostState(() {
        id = 'art-2';
        index = 1;
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final transitionFinder = find.byType(SubscriptionArticleTransition);
      expect(
        find.descendant(
          of: transitionFinder,
          matching: find.byType(FadeTransition),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: transitionFinder,
          matching: find.byType(SlideTransition),
        ),
        findsOneWidget,
      );

      setHostState(() {
        id = 'art-3';
        index = 2;
      });
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('文章:art-3'), findsOneWidget);
      expect(
        find.descendant(
          of: transitionFinder,
          matching: find.byType(SlideTransition),
        ),
        findsNothing,
      );
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets(
    'SubscriptionArticleTransition jumps immediately under reduced motion',
    (tester) async {
      var id = 'art-1';
      var index = 0;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _wrapSubscriptionApp(
          disableAnimations: true,
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return SubscriptionArticleTransition(
                id: id,
                index: index,
                child: Text('文章:$id'),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      setHostState(() {
        id = 'art-2';
        index = 1;
      });
      await tester.pump();
      expect(find.text('文章:art-2'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SubscriptionArticleTransition),
          matching: find.byType(SlideTransition),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'SubscriptionSources glides vertical pill across scopes and fades out when selected group collapses',
    (tester) async {
      final overview = SubscriptionOverview.fromJson(const {
        'groups': [
          {'id': 'g1', 'name': '技术精选', 'sortOrder': 0},
        ],
        'sources': [
          {
            'id': 's1',
            'groupId': 'g1',
            'title': '工程周报',
            'feedUrl': 'https://example.test/feed1.xml',
            'active': true,
            'refreshing': false,
            'unreadCount': 3,
          },
          {
            'id': 's2',
            'groupId': null,
            'title': '设计观察',
            'feedUrl': 'https://example.test/feed2.xml',
            'active': true,
            'refreshing': false,
            'unreadCount': 1,
          },
        ],
      });
      SubscriptionScope selected = allSubscriptionSources;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _wrapSubscriptionApp(
          SizedBox(
            width: 248,
            child: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return SubscriptionSources(
                  overview: overview,
                  selected: selected,
                  onSelect: (next) => setState(() => selected = next),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pill = find.byKey(const ValueKey('subscription-sources-pill'));
      final allTop = tester.getRect(find.text('全部来源')).top;
      final designTop = tester.getRect(find.text('设计观察')).top;
      expect(tester.getRect(pill).top, lessThan(allTop));

      // Selecting ungrouped source glides pill smoothly downward.
      setHostState(
        () => selected = (groupId: null, sourceId: 's2', archived: false),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final midTop = tester.getRect(pill).top;
      expect(midTop, greaterThan(allTop - 16));
      expect(midTop, lessThan(designTop));

      await tester.pumpAndSettle();
      expect(tester.getRect(pill).top, lessThanOrEqualTo(designTop));
      expect(tester.getRect(pill).bottom, greaterThanOrEqualTo(designTop));

      // Selecting grouped source then collapsing its group fades pill to zero.
      setHostState(
        () => selected = (groupId: null, sourceId: 's1', archived: false),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(pill).height, greaterThan(20));

      await tester.tap(find.byTooltip('收起技术精选'));
      await tester.pumpAndSettle();
      expect(tester.getSize(pill), Size.zero);
    },
  );
}

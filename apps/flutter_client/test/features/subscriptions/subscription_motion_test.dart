import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/subscriptions/subscription_article_blocks.dart';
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
}

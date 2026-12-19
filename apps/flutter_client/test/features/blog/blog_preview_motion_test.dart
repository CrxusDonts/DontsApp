import 'dart:async';
import 'dart:io';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/blog/blog_preview.dart';
import 'package:dontsapp_client/features/blog/blog_preview_dialog.dart';
import 'package:dontsapp_client/features/blog/blog_publication.dart';
import 'package:dontsapp_client/features/blog/blog_screen_chrome.dart';
import 'package:dontsapp_client/features/blog/blog_screen_dialogs.dart';
import 'package:dontsapp_client/features/blog/blog_tag_posts_panel.dart';
import 'package:dontsapp_client/platform/platform_view_helper.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

Widget _wrapBlogTestApp(Widget child) {
  return buildWorkspaceShadApp(
    themeMode: ThemeMode.light,
    appBuilder: (_) => MaterialApp(
      theme: workspaceTheme(Brightness.light),
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  testWidgets(
    'showBlogPublicationPreviewDialog passes containsPlatformView: true and leaves BlogPreviewDialog + embedded WebView with zero FadeTransition/ScaleTransition/Transform wrappers',
    (tester) async {
      DaMotion.disableContinuousAnimations = true;
      addTearDown(() => DaMotion.disableContinuousAnimations = false);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final completer = Completer<BlogPublicationPreview>();

      await tester.pumpWidget(
        _wrapBlogTestApp(
          Builder(
            builder: (context) => TextButton(
              onPressed: () {
                unawaited(
                  showBlogPublicationPreviewDialog(
                    context,
                    isSite: false,
                    load: (_) => completer.future,
                  ),
                );
              },
              child: const Text('打开发布预览'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开发布预览'));
      await tester.pump();

      // Even while loading, the dialog route must NOT wrap DaAsyncView in
      // FadeTransition, ScaleTransition, or Transform.
      final asyncViewFinder = find.byType(DaAsyncView<BlogPublicationPreview>);
      expect(asyncViewFinder, findsOneWidget);
      expect(
        find.ancestor(
          of: asyncViewFinder,
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: asyncViewFinder,
          matching: find.byType(ScaleTransition),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(of: asyncViewFinder, matching: find.byType(Transform)),
        findsNothing,
      );

      completer.complete((
        id: 'preview-1',
        isSite: false,
        rendered: const PreparedBlogPreview(
          html: '<p>预览正文</p>',
          content: {'kind': 'post', 'title': '测试文章'},
          media: [],
        ),
        warnings: '',
      ));
      await tester.pumpAndSettle();

      final dialogFinder = find.byType(BlogPreviewDialog);
      expect(dialogFinder, findsOneWidget);
      final shadDialogFinder = find.descendant(
        of: dialogFinder,
        matching: find.byType(ShadDialog),
      );
      expect(shadDialogFinder, findsOneWidget);

      for (final forbidden in <Type>[
        FadeTransition,
        ScaleTransition,
        Transform,
        Opacity,
        AnimatedOpacity,
        BackdropFilter,
      ]) {
        expect(
          find.ancestor(of: dialogFinder, matching: find.byType(forbidden)),
          findsNothing,
          reason: 'BlogPreviewDialog must have zero $forbidden ancestors',
        );
        expect(
          find.ancestor(of: shadDialogFinder, matching: find.byType(forbidden)),
          findsNothing,
          reason:
              'BlogPreviewDialog ShadDialog must have zero $forbidden ancestors',
        );
      }

      if (supportsEmbeddedWebViews) {
        final webViewFinder = Platform.isMacOS
            ? find.byType(AppKitView)
            : find.byType(PlatformViewLink);
        expect(webViewFinder, findsOneWidget);
        for (final forbidden in <Type>[
          FadeTransition,
          ScaleTransition,
          Opacity,
          AnimatedOpacity,
          BackdropFilter,
        ]) {
          expect(
            find.ancestor(of: webViewFinder, matching: find.byType(forbidden)),
            findsNothing,
            reason:
                'buildEmbeddedWebView in BlogPreviewDialog must have zero $forbidden ancestors',
          );
        }
      }

      // Close dialog so BlogPreviewDialog's 15s load timeout timer is disposed.
      Navigator.of(tester.element(dialogFinder)).pop();
      await tester.pumpAndSettle();
      expect(dialogFinder, findsNothing);
    },
  );

  testWidgets(
    'confirmBlogTagBatchDialog migrates to showDaDialog with DaMotion.springSnappy transition',
    (tester) async {
      await tester.pumpWidget(
        _wrapBlogTestApp(
          Builder(
            builder: (context) => TextButton(
              onPressed: () {
                unawaited(
                  confirmBlogTagBatchDialog(
                    context,
                    postCount: 3,
                    destructive: false,
                  ),
                );
              },
              child: const Text('批量修改标签'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('批量修改标签'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));

      final titleFinder = find.text('确认修改标签？');
      expect(titleFinder, findsOneWidget);
      expect(
        find.ancestor(of: titleFinder, matching: find.byType(FadeTransition)),
        findsOneWidget,
      );
      expect(
        find.ancestor(of: titleFinder, matching: find.byType(Transform)),
        findsWidgets,
      );

      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(titleFinder, findsNothing);
    },
  );

  testWidgets('BlogScreenTabs slides indicator along DaSlidingTrack', (
    tester,
  ) async {
    var activeTab = 0;
    late StateSetter setHostState;

    await tester.pumpWidget(
      _wrapBlogTestApp(
        StatefulBuilder(
          builder: (context, setState) {
            setHostState = setState;
            return SizedBox(
              width: 720,
              child: BlogScreenTabs(
                activeTab: activeTab,
                onSelectTab: (next) => setState(() => activeTab = next),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final indicator = find.byKey(const ValueKey('blog-tab-indicator'));
    final firstTabRect = tester.getRect(
      find.byKey(const ValueKey('blog-tab-site')),
    );
    final thirdTabRect = tester.getRect(
      find.byKey(const ValueKey('blog-tab-tags')),
    );
    expect(tester.getRect(indicator).left, closeTo(firstTabRect.left, 0.5));

    setHostState(() => activeTab = 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final midLeft = tester.getRect(indicator).left;
    expect(midLeft, greaterThan(firstTabRect.left));
    expect(midLeft, lessThan(thirdTabRect.left));

    await tester.pumpAndSettle();
    expect(tester.getRect(indicator).left, closeTo(thirdTabRect.left, 0.5));
  });
}

import 'package:dontsapp_client/app/workspace_floating_sidebar_shell.dart';
import 'package:dontsapp_client/app/workspace_shell.dart';
import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/data/api_client.dart';
import 'package:dontsapp_client/features/documents/document_touch_tree_list.dart';
import 'package:dontsapp_client/features/documents/document_tree_controller.dart';
import 'package:dontsapp_client/features/documents/foldable_documents_split_pane.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final release in ['dismiss', 'return', 'cancel']) {
    testWidgets('sheet continues at finger position on $release', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(424, 622);
      addTearDown(tester.view.reset);
      var open = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: StatefulBuilder(
            builder: (context, setState) => WorkspaceContextPanelHost(
              open: open,
              content: const Text('canvas'),
              panel: open ? const Text('panel') : null,
              onDismiss: () => setState(() => open = false),
            ),
          ),
        ),
      );
      final sheet = find.byKey(const ValueKey('context-panel-bottom-sheet'));
      final grabber = find.byKey(const ValueKey('context-panel-sheet-grabber'));
      final barrier = find.byKey(const ValueKey('context-panel-scrim'));
      double top() => tester.getTopLeft(sheet).dy;
      double alpha() => tester.widget<ModalBarrier>(barrier).color!.a;
      final start = top();
      final initialAlpha = alpha();
      final drag = await tester.startGesture(tester.getCenter(grabber));
      await drag.moveBy(const Offset(0, 24));
      await tester.pump();
      final offset = release == 'return' ? 64.0 : 172.0;
      await drag.moveBy(Offset(0, offset - 24));
      await tester.pump();
      final dragged = top();
      final draggedAlpha = alpha();
      expect(dragged, closeTo(start + offset, 0.1));
      expect(draggedAlpha, lessThan(initialAlpha));
      if (release == 'cancel') {
        await drag.cancel();
      } else {
        await drag.up();
      }
      await tester.pump();
      expect(top(), closeTo(dragged, 0.1));
      expect(alpha(), closeTo(draggedAlpha, 0.001));
      await tester.pump(const Duration(milliseconds: 16));
      if (release == 'dismiss') {
        expect(top(), greaterThan(dragged));
        expect(alpha(), lessThan(draggedAlpha));
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
      } else {
        expect(top(), inExclusiveRange(start, dragged));
        expect(alpha(), inExclusiveRange(draggedAlpha, initialAlpha));
        await tester.pumpAndSettle();
        expect(top(), closeTo(start, 0.1));
      }
    });
  }

  testWidgets('drawer resumes the same slide after a left swipe', (
    tester,
  ) async {
    var open = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: workspaceTheme(Brightness.light),
        home: StatefulBuilder(
          builder: (context, setState) => WorkspaceMobileSidebarDrawerOverlay(
            open: open,
            drawerWidth: 320,
            content: const Text('canvas'),
            sidebar: const Text('sidebar'),
            onClose: () => setState(() => open = false),
          ),
        ),
      ),
    );
    final drawer = find.byKey(const ValueKey('mobile-sidebar-drawer'));
    double left() => tester.getTopLeft(drawer).dx;
    final drag = await tester.startGesture(tester.getCenter(drawer));
    await drag.moveBy(const Offset(-24, 0));
    await drag.moveBy(const Offset(-105, 0));
    await tester.pump();
    final dragged = left();
    expect(dragged, lessThan(-95));
    await drag.up();
    await tester.pump();
    expect(left(), closeTo(dragged, 0.1));
    await tester.pump(const Duration(milliseconds: 16));
    expect(left(), lessThan(dragged));
    await tester.pumpAndSettle();
    expect(drawer, findsNothing);
  });

  testWidgets(
    'panel reversal takes remaining time and reduced motion settles once',
    (tester) async {
      var value = 0.0;
      var hides = 0;
      Widget frame(bool open, {bool reduced = false}) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: DaPanelTransition(
          open: open,
          onHidden: () => hides++,
          builder: (_, progress, _) {
            value = progress;
            return const SizedBox.shrink();
          },
        ),
      );
      await tester.pumpWidget(frame(false));
      await tester.pumpWidget(frame(true));
      await tester.pump(const Duration(milliseconds: 20));
      final partial = value;
      expect(partial, inExclusiveRange(0, 0.5));
      await tester.pumpWidget(frame(false));
      expect(value, partial);
      await tester.pump(const Duration(milliseconds: 24));
      expect(value, lessThan(partial));
      await tester.pumpAndSettle();
      expect(value, 0);
      expect(hides, 1);
      await tester.pumpWidget(frame(true));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpWidget(frame(false));
      await tester.pumpWidget(frame(false, reduced: true));
      expect(value, 0);
      expect(hides, 2);
      await tester.pumpWidget(frame(true, reduced: true));
      expect(value, 1);
      await tester.pumpWidget(frame(false, reduced: true));
      expect(value, 0);
      await tester.pumpAndSettle();
      expect(hides, 3);
    },
  );

  testWidgets(
    'FoldableDocumentsSplitPane collapses left pane while keeping rightPane unwrapped from opacity/scale/transform/clip',
    (tester) async {
      final api = ApiClient(origin: Uri.parse('https://test.invalid'));
      final tree = DocumentTreeController(
        api: api,
        authenticatedScope: () => 'account',
        onError: (_) {},
        onMoveUnavailable: () {},
      );
      final navigation = DocumentNavigationController(
        api: api,
        authenticatedScope: () => 'account',
      );
      addTearDown(tree.dispose);
      addTearDown(navigation.dispose);

      const rightMarker = Key('unwrapped-editor-host-marker');
      Widget buildPane(bool collapsed) => buildWorkspaceShadApp(
        themeMode: ThemeMode.light,
        appBuilder: (_) => MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: Scaffold(
            body: SizedBox(
              width: 840,
              height: 590,
              child: FoldableDocumentsSplitPane(
                tree: tree,
                navigation: navigation,
                selectedDocumentId: 'doc-1',
                creating: false,
                collapsed: collapsed,
                focusMode: false,
                onOpenDocument: (_) async {},
                onCreate: (_) async {},
                onMove: (_) async {},
                onCopyLink: (_) async {},
                onShare: (_) async {},
                onTrashDocument: (_) async {},
                rightPane: const SizedBox.expand(
                  key: rightMarker,
                  child: ColoredBox(color: Colors.transparent),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildPane(false));
      await tester.pumpAndSettle();
      expect(find.byKey(rightMarker), findsOneWidget);

      await tester.pumpWidget(buildPane(true));
      await tester.pump(const Duration(milliseconds: 60));

      final ancestors = tester.widgetList<Widget>(
        find.ancestor(
          of: find.byKey(rightMarker),
          matching: find.byType(Widget),
        ),
      );
      expect(
        ancestors.where(
          (w) =>
              w is Opacity ||
              w is FadeTransition ||
              w is ScaleTransition ||
              w is Transform ||
              w is ClipRect,
        ),
        isEmpty,
        reason: 'Right editor pane must never sit inside Opacity/Fade/Scale/Transform/ClipRect',
      );

      await tester.pumpAndSettle();
      expect(find.byKey(rightMarker), findsOneWidget);
    },
  );
}

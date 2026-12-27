import 'package:flutter/gestures.dart';
// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:dontsapp_client/app/workspace_foldable_rail.dart';
import 'package:dontsapp_client/app/workspace_navigation.dart';
import 'package:dontsapp_client/app/workspace_shell_controls.dart';
import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/documents/document_ui_helpers.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

void _noop() {}

Widget _wrapTheme(Brightness brightness, Widget child) {
  final theme = workspaceTheme(brightness);
  return buildWorkspaceShadApp(
    themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
    appBuilder: (_) => MaterialApp(
      theme: theme,
      darkTheme: theme,
      themeMode: brightness == Brightness.dark
          ? ThemeMode.dark
          : ThemeMode.light,
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

// The keyboard outline is foreground-only. Keep the animated background
// count and sample every painted fill independently of keyboard focus.
Finder _backgroundBoxes(Finder root) => find.descendant(
  of: root,
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is DecoratedBox &&
        widget.position == DecorationPosition.background,
  ),
);

Color _compositePaintedBackgrounds(
  WidgetTester tester,
  Finder root,
  Color surface,
) {
  var acc = surface;
  final boxes = find.descendant(of: root, matching: find.byType(DecoratedBox));
  for (final element in boxes.evaluate()) {
    final widget = element.widget as DecoratedBox;
    final decoration = widget.decoration;
    if (decoration is BoxDecoration && decoration.color != null) {
      acc = Color.alphaBlend(decoration.color!, acc);
    }
  }
  return acc;
}

int _channel255(double normalized) => (normalized * 255.0).round();

Future<void> _sampleCurveAndVerify(
  WidgetTester tester,
  void Function(int elapsedMs) onSample,
) async {
  // DaMotion.snappyCurve = DaSpringCurve(springSnappy) passes midpoint (~0.5)
  // near 15-30ms rather than 70ms, so sample 15, 25, 40, and 70 ms.
  var elapsed = 0;
  for (final step in <int>[15, 10, 15, 30]) {
    await tester.pump(Duration(milliseconds: step));
    elapsed += step;
    onSample(elapsed);
  }
}

void main() {
  testWidgets(
    'WorkspaceNavItem uses single DaAnimatedSurface and deselects without flash across curve',
    (tester) async {
      final item = find.byKey(const ValueKey('nav-captures'));
      await tester.pumpWidget(
        _wrapTheme(
          Brightness.light,
          SizedBox(
            width: 220,
            child: WorkspaceNavItem(
              key: const ValueKey('nav-captures'),
              label: '收集箱',
              icon: LucideIcons.inbox,
              selected: true,
              onTap: _noop,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: item, matching: find.byType(DaAnimatedSurface)),
        findsOneWidget,
      );
      expect(_backgroundBoxes(item), findsOneWidget);

      await tester.pumpWidget(
        _wrapTheme(
          Brightness.light,
          SizedBox(
            width: 220,
            child: WorkspaceNavItem(
              key: const ValueKey('nav-captures'),
              label: '收集箱',
              icon: LucideIcons.inbox,
              selected: false,
              onTap: _noop,
            ),
          ),
        ),
      );

      await _sampleCurveAndVerify(tester, (elapsedMs) {
        final composited = _compositePaintedBackgrounds(
          tester,
          item,
          const Color(0xFFF7F7F6),
        );
        expect(
          _channel255(composited.r),
          greaterThanOrEqualTo(232),
          reason: 'Dark flash detected at ${elapsedMs}ms',
        );
        expect(_channel255(composited.g), greaterThanOrEqualTo(232));
        expect(_channel255(composited.b), greaterThanOrEqualTo(232));
      });
    },
  );

  testWidgets(
    'Light WorkspaceNavItem hover -> select transitions smoothly across 15-70ms samples',
    (tester) async {
      final item = find.byKey(const ValueKey('nav-agent'));
      await tester.pumpWidget(
        _wrapTheme(
          Brightness.light,
          SizedBox(
            width: 220,
            child: WorkspaceNavItem(
              key: const ValueKey('nav-agent'),
              label: 'Agent',
              icon: LucideIcons.sparkles,
              selected: false,
              onTap: _noop,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(tester.getCenter(item));
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        _wrapTheme(
          Brightness.light,
          SizedBox(
            width: 220,
            child: WorkspaceNavItem(
              key: const ValueKey('nav-agent'),
              label: 'Agent',
              icon: LucideIcons.sparkles,
              selected: true,
              onTap: _noop,
            ),
          ),
        ),
      );

      await _sampleCurveAndVerify(tester, (elapsedMs) {
        final composited = _compositePaintedBackgrounds(
          tester,
          item,
          const Color(0xFFF7F7F6),
        );
        expect(
          _channel255(composited.r),
          greaterThanOrEqualTo(232),
          reason: 'Dark flash detected at ${elapsedMs}ms',
        );
        expect(_channel255(composited.g), greaterThanOrEqualTo(232));
        expect(_channel255(composited.b), greaterThanOrEqualTo(232));
      });
    },
  );

  testWidgets(
    'Dark WorkspaceNavItem hover -> select avoids bright flash across 15-70ms samples',
    (tester) async {
      final item = find.byKey(const ValueKey('nav-agent'));
      await tester.pumpWidget(
        _wrapTheme(
          Brightness.dark,
          SizedBox(
            width: 220,
            child: WorkspaceNavItem(
              key: const ValueKey('nav-agent'),
              label: 'Agent',
              icon: LucideIcons.sparkles,
              selected: false,
              onTap: _noop,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(tester.getCenter(item));
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        _wrapTheme(
          Brightness.dark,
          SizedBox(
            width: 220,
            child: WorkspaceNavItem(
              key: const ValueKey('nav-agent'),
              label: 'Agent',
              icon: LucideIcons.sparkles,
              selected: true,
              onTap: _noop,
            ),
          ),
        ),
      );

      await _sampleCurveAndVerify(tester, (elapsedMs) {
        final composited = _compositePaintedBackgrounds(
          tester,
          item,
          const Color(0xFF1C232D),
        );
        expect(
          _channel255(composited.r),
          lessThanOrEqualTo(59),
          reason: 'Bright flash detected at ${elapsedMs}ms',
        );
        expect(_channel255(composited.g), lessThanOrEqualTo(70));
        expect(_channel255(composited.b), lessThanOrEqualTo(85));
      });
    },
  );

  testWidgets(
    'WorkspaceFoldableRail tab switch (/agent <-> /captures) uses single DaAnimatedSurface and avoids flash across curve',
    (tester) async {
      Widget buildRail(String currentPath) => _wrapTheme(
        Brightness.light,
        SizedBox(
          height: 560,
          child: WorkspaceFoldableRail(
            currentPath: currentPath,
            onNavigate: (_) {},
            onPrimaryAction: _noop,
            onSearch: _noop,
            onOpenAccountSheet: _noop,
          ),
        ),
      );

      final agentTile = find.byKey(const ValueKey('foldable-rail-agent'));
      final capturesTile = find.byKey(const ValueKey('foldable-rail-captures'));

      await tester.pumpWidget(buildRail('/agent'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: agentTile,
          matching: find.byType(DaAnimatedSurface),
        ),
        findsOneWidget,
      );
      expect(_backgroundBoxes(agentTile), findsOneWidget);

      await tester.pumpWidget(buildRail('/captures'));
      await _sampleCurveAndVerify(tester, (elapsedMs) {
        final agentOut = _compositePaintedBackgrounds(
          tester,
          agentTile,
          const Color(0xFFF7F7F6),
        );
        final capturesIn = _compositePaintedBackgrounds(
          tester,
          capturesTile,
          const Color(0xFFF7F7F6),
        );
        expect(
          _channel255(agentOut.r),
          greaterThanOrEqualTo(232),
          reason: 'agentOut dark flash at ${elapsedMs}ms',
        );
        expect(
          _channel255(capturesIn.r),
          greaterThanOrEqualTo(232),
          reason: 'capturesIn dark flash at ${elapsedMs}ms',
        );
      });

      await tester.pumpAndSettle();
      await tester.pumpWidget(buildRail('/agent'));
      await _sampleCurveAndVerify(tester, (elapsedMs) {
        final agentIn = _compositePaintedBackgrounds(
          tester,
          agentTile,
          const Color(0xFFF7F7F6),
        );
        final capturesOut = _compositePaintedBackgrounds(
          tester,
          capturesTile,
          const Color(0xFFF7F7F6),
        );
        expect(
          _channel255(agentIn.r),
          greaterThanOrEqualTo(232),
          reason: 'agentIn dark flash at ${elapsedMs}ms',
        );
        expect(
          _channel255(capturesOut.r),
          greaterThanOrEqualTo(232),
          reason: 'capturesOut dark flash at ${elapsedMs}ms',
        );
      });
    },
  );

  testWidgets(
    'WorkspaceIconButton uses single DaAnimatedSurface and deselects without flash across curve',
    (tester) async {
      final btn = find.byKey(const ValueKey('icon-btn'));
      await tester.pumpWidget(
        _wrapTheme(
          Brightness.light,
          WorkspaceIconButton(
            key: const ValueKey('icon-btn'),
            tooltip: '工具',
            icon: LucideIcons.sparkles,
            selected: true,
            onPressed: _noop,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: btn, matching: find.byType(DaAnimatedSurface)),
        findsOneWidget,
      );

      await tester.pumpWidget(
        _wrapTheme(
          Brightness.light,
          WorkspaceIconButton(
            key: const ValueKey('icon-btn'),
            tooltip: '工具',
            icon: LucideIcons.sparkles,
            selected: false,
            onPressed: _noop,
          ),
        ),
      );
      await _sampleCurveAndVerify(tester, (elapsedMs) {
        final composited = _compositePaintedBackgrounds(
          tester,
          btn,
          const Color(0xFFF7F7F6),
        );
        expect(
          _channel255(composited.r),
          greaterThanOrEqualTo(232),
          reason: 'Dark flash at ${elapsedMs}ms',
        );
      });
    },
  );

  testWidgets(
    'Migrated non-sidebar surface (DocumentIconButton) avoids flash across curve',
    (tester) async {
      final docBtn = find.byKey(const ValueKey('doc-icon-btn'));
      await tester.pumpWidget(
        _wrapTheme(
          Brightness.light,
          DocumentIconButton(
            key: const ValueKey('doc-icon-btn'),
            tooltip: '历史',
            icon: LucideIcons.history,
            active: true,
            onPressed: _noop,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        _wrapTheme(
          Brightness.light,
          DocumentIconButton(
            key: const ValueKey('doc-icon-btn'),
            tooltip: '历史',
            icon: LucideIcons.history,
            active: false,
            onPressed: _noop,
          ),
        ),
      );

      await _sampleCurveAndVerify(tester, (elapsedMs) {
        final composited = _compositePaintedBackgrounds(
          tester,
          docBtn,
          const Color(0xFFF7F7F6),
        );
        expect(
          _channel255(composited.r),
          greaterThanOrEqualTo(232),
          reason: 'DocumentIconButton dark flash at ${elapsedMs}ms',
        );
      });
    },
  );

  testWidgets(
    'WorkspaceFoldableRail uses vertical DaSlidingTrack(springSnappy) across destination changes',
    (tester) async {
      var currentPath = '/agent';
      Widget buildRail(String path) => _wrapTheme(
        Brightness.light,
        SizedBox(
          height: 600,
          child: WorkspaceFoldableRail(
            currentPath: path,
            onNavigate: (next) => currentPath = next,
            onPrimaryAction: _noop,
            onSearch: _noop,
            onOpenAccountSheet: _noop,
          ),
        ),
      );

      await tester.pumpWidget(buildRail(currentPath));
      await tester.pumpAndSettle();

      final track = tester.widget<DaSlidingTrack>(find.byType(DaSlidingTrack));
      expect(track.axis, Axis.vertical);
      expect(track.selectedIndex, 0);

      await tester.tap(find.byKey(const ValueKey('foldable-rail-documents')));
      await tester.pumpWidget(buildRail(currentPath));
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DaSlidingTrack>(find.byType(DaSlidingTrack))
            .selectedIndex,
        2,
      );
    },
  );

  testWidgets(
    'WorkspaceSidebarHeader glides vertical pill across primary destinations and fades cleanly on deselection',
    (tester) async {
      var currentPath = '/documents';
      var homeSelected = true;

      Widget buildHeader({bool disableAnimations = false}) => MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: _wrapTheme(
          Brightness.light,
          SizedBox(
            width: 248,
            child: WorkspaceSidebarHeader(
              path: currentPath,
              homeSelected: homeSelected,
              captureCount: 15,
              onToggle: _noop,
              onSearch: _noop,
              onNavigate: (next) => currentPath = next,
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildHeader());
      await tester.pumpAndSettle();

      final pill = find.byKey(const ValueKey('sidebar-primary-nav-pill'));
      final homeTop = tester
          .getRect(find.byKey(const ValueKey('nav-documents')))
          .top;
      final agentTop = tester
          .getRect(find.byKey(const ValueKey('nav-agent')))
          .top;
      expect(tester.getRect(pill).top, closeTo(homeTop, 0.5));

      currentPath = '/agent';
      homeSelected = false;
      await tester.pumpWidget(buildHeader());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final midTop = tester.getRect(pill).top;
      expect(midTop, greaterThan(homeTop));
      expect(midTop, lessThan(agentTop));

      await tester.pumpAndSettle();
      expect(tester.getRect(pill).top, closeTo(agentTop, 0.5));

      // Leaving primary nav (e.g., to /blog) fades out and settles to empty rect.
      currentPath = '/blog';
      await tester.pumpWidget(buildHeader());
      await tester.pumpAndSettle();
      expect(tester.getSize(pill), Size.zero);

      // Under reduced motion, re-selecting snaps immediately without animation lag.
      currentPath = '/subscriptions';
      await tester.pumpWidget(buildHeader(disableAnimations: true));
      await tester.pump();
      final subTop = tester
          .getRect(find.byKey(const ValueKey('nav-subscriptions')))
          .top;
      expect(tester.getRect(pill).top, closeTo(subTop, 0.5));
    },
  );

  testWidgets(
    'WorkspaceSidebarFooter glides vertical pill between blog and settings and clears when inactive',
    (tester) async {
      var currentPath = '/blog';

      Widget buildFooter() => _wrapTheme(
        Brightness.light,
        SizedBox(
          width: 248,
          child: WorkspaceSidebarFooter(
            path: currentPath,
            username: 'Donts',
            onNavigate: (next) => currentPath = next,
            onQuickCapture: _noop,
            onAccountAction: (_) {},
          ),
        ),
      );

      await tester.pumpWidget(buildFooter());
      await tester.pumpAndSettle();

      final pill = find.byKey(const ValueKey('sidebar-footer-nav-pill'));
      final blogTop = tester
          .getRect(find.byKey(const ValueKey('nav-blog')))
          .top;
      final settingsTop = tester
          .getRect(find.byKey(const ValueKey('nav-settings')))
          .top;
      expect(tester.getRect(pill).top, closeTo(blogTop, 0.5));

      currentPath = '/settings';
      await tester.pumpWidget(buildFooter());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final midTop = tester.getRect(pill).top;
      expect(midTop, greaterThan(blogTop));
      expect(midTop, lessThan(settingsTop));

      await tester.pumpAndSettle();
      expect(tester.getRect(pill).top, closeTo(settingsTop, 0.5));

      currentPath = '/documents';
      await tester.pumpWidget(buildFooter());
      await tester.pumpAndSettle();
      expect(tester.getSize(pill), Size.zero);
    },
  );

  testWidgets(
    'WorkspaceSidebarFooter animates theme icon changes with rotation/scale and respects reduced motion',
    (tester) async {
      var pref = 'light';
      Widget buildFooter({bool disableAnimations = false}) => MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: _wrapTheme(
          Brightness.light,
          SizedBox(
            width: 248,
            child: WorkspaceSidebarFooter(
              path: '/documents',
              username: 'Donts',
              themePreference: pref,
              onToggleTheme: () {},
              onNavigate: (_) {},
              onQuickCapture: _noop,
              onAccountAction: (_) {},
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildFooter());
      await tester.pumpAndSettle();

      final themeBtn = find.byKey(
        const ValueKey('sidebar-theme-toggle-button'),
      );
      expect(
        find.descendant(of: themeBtn, matching: find.byType(AnimatedSwitcher)),
        findsOneWidget,
      );

      pref = 'dark';
      await tester.pumpWidget(buildFooter());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(
        find.descendant(
          of: themeBtn,
          matching: find.byType(RotationTransition),
        ),
        findsWidgets,
      );
      await tester.pumpAndSettle();

      pref = 'system';
      await tester.pumpWidget(buildFooter(disableAnimations: true));
      await tester.pump();
      expect(
        find.descendant(
          of: themeBtn,
          matching: find.byType(RotationTransition),
        ),
        findsNothing,
      );
    },
  );
}

import 'package:dontsapp_client/app/workspace_navigation.dart';
import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/platform/window_chrome.dart';
import 'package:dontsapp_client/ui/core/da_responsive.dart'
    show WorkspaceDeviceScope;
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

Widget _motionTestApp(Widget home, {bool disableAnimations = false}) {
  return buildWorkspaceShadApp(
    themeMode: ThemeMode.light,
    appBuilder: (_) => MaterialApp(
      theme: workspaceTheme(Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: disableAnimations),
        child: ShadToaster(child: child!),
      ),
      home: Scaffold(body: Center(child: home)),
    ),
  );
}

class _StatefulCounter extends StatefulWidget {
  const _StatefulCounter({super.key, required this.label});

  final String label;

  @override
  State<_StatefulCounter> createState() => _StatefulCounterState();
}

class _StatefulCounterState extends State<_StatefulCounter> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('${widget.label}:$_count'),
        TextButton(
          onPressed: () => setState(() => _count++),
          child: Text('inc-${widget.label}'),
        ),
      ],
    );
  }
}

void main() {
  testWidgets(
    'segmented keyboard selection skips disabled options and preserves nullable choices',
    (tester) async {
      String? selected;
      final changes = <String?>[];
      await tester.pumpWidget(
        _motionTestApp(
          WorkspaceDeviceScope(
            isMobile: true,
            child: StatefulBuilder(
              builder: (context, update) => DaSegmentedControl<String?>(
                value: selected,
                options: const [
                  DaSegmentedOption(value: null, label: '自动'),
                  DaSegmentedOption(
                    value: 'missing',
                    label: '不可用',
                    enabled: false,
                  ),
                  DaSegmentedOption(value: 'high', label: '高'),
                ],
                onChanged: (next) => update(() {
                  selected = next;
                  changes.add(next);
                }),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final radios = find.byType(RawRadio<int>);
      expect(tester.getSize(radios.first).height, greaterThanOrEqualTo(44));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(
        tester.widget<RawRadio<int>>(radios.first).focusNode.hasFocus,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(
        tester.widget<RawRadio<int>>(radios.last).focusNode.hasFocus,
        isTrue,
      );
      expect(changes, ['high']);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(changes, ['high', null]);
    },
  );

  testWidgets(
    'DaSegmentedControl sliding capsule thumb glides across variable-width labels and settles',
    (tester) async {
      var selected = '7d';
      late StateSetter setHostState;

      await tester.pumpWidget(
        _motionTestApp(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return DaSegmentedControl<String>(
                value: selected,
                options: const [
                  DaSegmentedOption(
                    key: ValueKey('seg-7d'),
                    value: '7d',
                    label: '7 天',
                  ),
                  DaSegmentedOption(
                    key: ValueKey('seg-30d'),
                    value: '30d',
                    label: '最近三十天活动',
                  ),
                  DaSegmentedOption(
                    key: ValueKey('seg-all'),
                    value: 'all',
                    label: '全部',
                  ),
                ],
                onChanged: (next) => setState(() => selected = next),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final thumbFinder = find.byKey(const ValueKey('da-segmented-thumb'));
      final startRect = tester.getRect(thumbFinder);
      final firstItemRect = tester.getRect(
        find.byKey(const ValueKey('seg-7d')),
      );
      final secondItemRect = tester.getRect(
        find.byKey(const ValueKey('seg-30d')),
      );
      expect(startRect.left, closeTo(firstItemRect.left, 0.5));
      expect(startRect.width, closeTo(firstItemRect.width, 0.5));

      setHostState(() => selected = '30d');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));

      final midRect = tester.getRect(thumbFinder);
      expect(midRect.left, greaterThan(startRect.left));
      expect(midRect.left, lessThan(secondItemRect.left));

      await tester.pumpAndSettle();
      final endRect = tester.getRect(thumbFinder);
      expect(endRect.left, closeTo(secondItemRect.left, 0.5));
      expect(endRect.width, closeTo(secondItemRect.width, 0.5));
    },
  );

  testWidgets('DaSegmentedControl jumps immediately under disableAnimations', (
    tester,
  ) async {
    var selected = 'a';
    late StateSetter setHostState;

    await tester.pumpWidget(
      _motionTestApp(
        disableAnimations: true,
        StatefulBuilder(
          builder: (context, setState) {
            setHostState = setState;
            return DaSegmentedControl<String>(
              value: selected,
              options: const [
                DaSegmentedOption(
                  key: ValueKey('seg-a'),
                  value: 'a',
                  label: '瀑布流',
                ),
                DaSegmentedOption(
                  key: ValueKey('seg-b'),
                  value: 'b',
                  label: '时间流视图',
                ),
              ],
              onChanged: (next) => setState(() => selected = next),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final targetRect = tester.getRect(find.byKey(const ValueKey('seg-b')));
    setHostState(() => selected = 'b');
    await tester.pump();

    final immediateRect = tester.getRect(
      find.byKey(const ValueKey('da-segmented-thumb')),
    );
    expect(immediateRect.left, closeTo(targetRect.left, 0.5));
    expect(immediateRect.width, closeTo(targetRect.width, 0.5));
  });

  testWidgets(
    'DaViewTransition animates when enabled and omits FadeTransition/Transform when disabled',
    (tester) async {
      var destination = 'home';
      var enabled = true;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _motionTestApp(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return DaViewTransition(
                destination: destination,
                enabled: enabled,
                child: const _StatefulCounter(
                  key: ValueKey('view-child'),
                  label: 'v',
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('inc-v'));
      await tester.pump();
      expect(find.text('v:1'), findsOneWidget);

      setHostState(() => destination = 'all');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      final transitionFinder = find.byType(DaViewTransition);
      expect(
        find.descendant(
          of: transitionFinder,
          matching: find.byType(FadeTransition),
        ),
        findsOneWidget,
      );

      await tester.pumpAndSettle();
      // Settled view unwraps FadeTransition and preserves child state.
      expect(
        find.descendant(
          of: transitionFinder,
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      expect(find.text('v:1'), findsOneWidget);

      // Disabling transition bypasses FadeTransition/Transform even on switch.
      setHostState(() {
        enabled = false;
        destination = 'doc-1';
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(
        find.descendant(
          of: transitionFinder,
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: transitionFinder, matching: find.byType(Transform)),
        findsNothing,
      );
      expect(find.text('v:1'), findsOneWidget);
    },
  );

  testWidgets(
    'DaAnimatedIndexedStack preserves child State and skips animation on unanimatedIndices',
    (tester) async {
      var index = 0;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _motionTestApp(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return DaAnimatedIndexedStack(
                index: index,
                unanimatedIndices: const <int>{1},
                children: const [
                  _StatefulCounter(key: ValueKey('tab-0'), label: 't0'),
                  _StatefulCounter(key: ValueKey('tab-1'), label: 't1'),
                  _StatefulCounter(key: ValueKey('tab-2'), label: 't2'),
                ],
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('inc-t0'));
      await tester.pump();
      expect(find.text('t0:1'), findsOneWidget);

      final stackFinder = find.byType(DaAnimatedIndexedStack);
      // Unanimated slot 1 must NEVER be wrapped in FadeTransition or Transform
      // inside DaAnimatedIndexedStack.
      setHostState(() => index = 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final tab1Element = tester.element(find.byKey(const ValueKey('tab-1')));
      final stackElement = tester.element(stackFinder);
      final tab1Ancestors = <Type>[];
      tab1Element.visitAncestorElements((ancestor) {
        if (ancestor == stackElement) return false;
        tab1Ancestors.add(ancestor.widget.runtimeType);
        return true;
      });
      expect(tab1Ancestors, isNot(contains(FadeTransition)));
      expect(tab1Ancestors, isNot(contains(Transform)));
      await tester.tap(find.text('inc-t1'));
      await tester.pumpAndSettle();
      expect(find.text('t1:1'), findsOneWidget);

      // Ordinary slots fade in place.
      setHostState(() => index = 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final tab2Element = tester.element(find.byKey(const ValueKey('tab-2')));
      final tab2Ancestors = <Type>[];
      tab2Element.visitAncestorElements((ancestor) {
        if (ancestor == stackElement) return false;
        tab2Ancestors.add(ancestor.widget.runtimeType);
        return true;
      });
      expect(tab2Ancestors, contains(FadeTransition));
      expect(tab2Ancestors, isNot(contains(Transform)));
      await tester.pumpAndSettle();

      // Returning to tab 0 preserves its incremented counter state.
      setHostState(() => index = 0);
      await tester.pumpAndSettle();
      expect(find.text('t0:1'), findsOneWidget);
    },
  );

  testWidgets(
    'DaAnimatedIndexedStack with sizeToActive sizes strictly to active tab',
    (tester) async {
      var index = 0;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _motionTestApp(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return DaAnimatedIndexedStack(
                key: const ValueKey('sized-stack'),
                index: index,
                sizeToActive: true,
                children: const [
                  SizedBox(width: 200, height: 60),
                  SizedBox(width: 200, height: 220),
                ],
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getSize(find.byKey(const ValueKey('sized-stack'))).height,
        closeTo(60, 0.5),
      );

      setHostState(() => index = 1);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const ValueKey('sized-stack'))).height,
        closeTo(220, 0.5),
      );
    },
  );

  testWidgets(
    'DaAnimatedDisclosure expands, collapses, unmounts child on settle, and respects disableAnimations',
    (tester) async {
      var expanded = false;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _motionTestApp(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return SizedBox(
                width: 240,
                child: DaAnimatedDisclosure(
                  key: const ValueKey('disclosure'),
                  expanded: expanded,
                  child: expanded
                      ? const SizedBox(
                          key: ValueKey('disclosure-body'),
                          height: 100,
                          child: Text('展开详情内容'),
                        )
                      : null,
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('disclosure-body')), findsNothing);
      expect(
        tester.getSize(find.byKey(const ValueKey('disclosure'))).height,
        0.0,
      );

      setHostState(() => expanded = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      final midHeight = tester
          .getSize(find.byKey(const ValueKey('disclosure')))
          .height;
      expect(midHeight, greaterThan(0));
      expect(midHeight, lessThan(100));

      await tester.pumpAndSettle();
      expect(find.text('展开详情内容'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('disclosure'))).height,
        closeTo(100, 0.5),
      );

      setHostState(() => expanded = false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      final closingHeight = tester
          .getSize(find.byKey(const ValueKey('disclosure')))
          .height;
      expect(closingHeight, greaterThan(0));
      expect(closingHeight, lessThan(100));

      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('disclosure-body')), findsNothing);
      expect(
        tester.getSize(find.byKey(const ValueKey('disclosure'))).height,
        0.0,
      );
    },
  );

  testWidgets(
    'DaAnimatedDisclosure jumps immediately under disableAnimations',
    (tester) async {
      var expanded = false;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _motionTestApp(
          disableAnimations: true,
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return SizedBox(
                width: 240,
                child: DaAnimatedDisclosure(
                  key: const ValueKey('disclosure-reduced'),
                  expanded: expanded,
                  child: expanded
                      ? const SizedBox(height: 80, child: Text('立即展开'))
                      : null,
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.getSize(find.byKey(const ValueKey('disclosure-reduced'))).height,
        0.0,
      );

      setHostState(() => expanded = true);
      await tester.pump();
      expect(
        tester.getSize(find.byKey(const ValueKey('disclosure-reduced'))).height,
        closeTo(80, 0.5),
      );

      setHostState(() => expanded = false);
      await tester.pump();
      expect(find.text('立即展开'), findsNothing);
      expect(
        tester.getSize(find.byKey(const ValueKey('disclosure-reduced'))).height,
        0.0,
      );
    },
  );

  testWidgets(
    'WorkspaceMobileBottomNav sliding pill indicator glides smoothly across tabs',
    (tester) async {
      var currentPath = '/documents';
      late StateSetter setHostState;

      await tester.pumpWidget(
        _motionTestApp(
          SizedBox(
            width: 390,
            child: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return WorkspaceMobileBottomNav(
                  currentPath: currentPath,
                  onSelect: (route) => setState(() => currentPath = route),
                  onSearch: () {},
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pillFinder = find.byKey(const ValueKey('mobile-nav-active-pill'));
      final homeTabRect = tester.getRect(
        find.byKey(const ValueKey('mobile-nav-documents')),
      );
      expect(
        find.byKey(const ValueKey('mobile-nav-subscriptions')),
        findsOneWidget,
      );
      final agentTabRect = tester.getRect(
        find.byKey(const ValueKey('mobile-nav-agent')),
      );
      expect(tester.getRect(pillFinder).left, closeTo(homeTabRect.left, 0.5));

      setHostState(() => currentPath = '/agent');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));

      final midLeft = tester.getRect(pillFinder).left;
      expect(midLeft, greaterThan(homeTabRect.left));
      expect(midLeft, lessThan(agentTabRect.left));

      await tester.pumpAndSettle();
      expect(tester.getRect(pillFinder).left, closeTo(agentTabRect.left, 0.5));
    },
  );

  testWidgets('dialog settles in place when motion is reduced mid-entrance', (
    tester,
  ) async {
    final home = Builder(
      builder: (context) => TextButton(
        onPressed: () => showDaDialog<void>(
          context: context,
          builder: (_) => const Dialog(child: Text('内容')),
        ),
        child: const Text('打开'),
      ),
    );
    final content = find.text('内容');
    final fade = find.ancestor(
      of: content,
      matching: find.byType(FadeTransition),
    );
    double opacity() => tester.widget<FadeTransition>(fade).opacity.value;
    await tester.pumpWidget(_motionTestApp(home));
    await tester.tap(find.text('打开'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 35));
    final element = tester.element(content);
    expect(opacity(), inExclusiveRange(0, 1));
    await tester.pumpWidget(_motionTestApp(home, disableAnimations: true));
    expect(opacity(), 1);
    await tester.pumpWidget(_motionTestApp(home));
    expect(opacity(), 1);
    expect(tester.element(content), same(element));
    Navigator.of(element).pop();
    await tester.pumpAndSettle();
    expect(content, findsNothing);
  });

  testWidgets(
    'showDaDialog animates pure-Flutter dialogs, bypasses platform views, and settles cleanly',
    (tester) async {
      await tester.pumpWidget(
        _motionTestApp(
          Builder(
            builder: (context) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: () => showDaDialog<void>(
                    context: context,
                    builder: (_) => const Dialog(
                      key: ValueKey('pure-dialog'),
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('普通弹窗'),
                      ),
                    ),
                  ),
                  child: const Text('打开普通弹窗'),
                ),
                TextButton(
                  onPressed: () => showDaDialog<void>(
                    context: context,
                    containsPlatformView: true,
                    builder: (_) => const Dialog(
                      key: ValueKey('platform-dialog'),
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('视图弹窗'),
                      ),
                    ),
                  ),
                  child: const Text('打开视图弹窗'),
                ),
                TextButton(
                  onPressed: () => showDaToast(context, '已保存更改'),
                  child: const Text('显示提示'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Pure-Flutter dialog animates via FadeTransition and settles cleanly.
      await tester.tap(find.text('打开普通弹窗'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('pure-dialog')),
          matching: find.byType(FadeTransition),
        ),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(find.text('普通弹窗'), findsOneWidget);

      Navigator.of(tester.element(find.text('普通弹窗'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('普通弹窗'), findsNothing);

      // Platform-view dialog bypasses FadeTransition, ScaleTransition, and Transform completely.
      await tester.tap(find.text('打开视图弹窗'));
      await tester.pump();
      expect(find.text('视图弹窗'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('platform-dialog')),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('platform-dialog')),
          matching: find.byType(ScaleTransition),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('platform-dialog')),
          matching: find.byType(Transform),
        ),
        findsNothing,
      );
      Navigator.of(tester.element(find.text('视图弹窗'))).pop();
      await tester.pumpAndSettle();

      // Toast animates in and settles cleanly under pumpAndSettle().
      await tester.tap(find.text('显示提示'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('已保存更改'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 4));
    },
  );

  testWidgets('Feedback keeps desktop actions and mobile navigation clear', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    for (final mobile in [false, true]) {
      final size = mobile ? const Size(390, 844) : const Size(820, 540);
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        _motionTestApp(
          WorkspaceDeviceScope(
            isMobile: mobile,
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDaToast(context, '已附带文章'),
                child: const Text('添加'),
              ),
            ),
          ),
          disableAnimations: true,
        ),
      );
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();
      final toast = find.byType(ShadToast);
      final box = tester.getRect(toast);
      expect(tester.widget<ShadToast>(toast).animateIn, isEmpty);
      expect(tester.widget<ShadToast>(toast).animateOut, isEmpty);
      expect(box.center.dx, closeTo(size.width / 2, 1));
      if (mobile) {
        expect(
          box.bottom,
          lessThanOrEqualTo(size.height - kWorkspaceMobileBottomNavClearance),
        );
        expect(box.top, greaterThan(size.height / 2));
      } else {
        expect(box.top, greaterThan(kMacTitlebarHeight));
        expect(box.bottom, lessThan(size.height / 2));
      }
      await tester.pumpAndSettle(const Duration(seconds: 4));
    }
  });

  testWidgets(
    'DaSlidingTrack(axis: Axis.vertical) glides vertically and follows dragOffset',
    (tester) async {
      var selected = 0;
      var dragOffset = 0.0;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _motionTestApp(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return DaSlidingTrack(
                axis: Axis.vertical,
                selectedIndex: selected,
                dragOffset: dragOffset,
                spacing: 8,
                thumb: const SizedBox(key: ValueKey('v-thumb')),
                children: const <Widget>[
                  SizedBox(key: ValueKey('v-0'), width: 48, height: 40),
                  SizedBox(key: ValueKey('v-1'), width: 48, height: 40),
                  SizedBox(key: ValueKey('v-2'), width: 48, height: 40),
                ],
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final thumb = find.byKey(const ValueKey('v-thumb'));
      final top0 = tester.getRect(find.byKey(const ValueKey('v-0'))).top;
      final top2 = tester.getRect(find.byKey(const ValueKey('v-2'))).top;
      expect(tester.getRect(thumb).top, closeTo(top0, 0.5));

      setHostState(() => selected = 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final midTop = tester.getRect(thumb).top;
      expect(midTop, greaterThan(top0));
      expect(midTop, lessThan(top2));

      await tester.pumpAndSettle();
      expect(tester.getRect(thumb).top, closeTo(top2, 0.5));

      setHostState(() => dragOffset = -12.0);
      await tester.pump();
      expect(tester.getRect(thumb).top, closeTo(top2 - 12.0, 0.5));
    },
  );

  testWidgets(
    'DaPanelDragHandle injects release velocity into DaPanelTransition spring settle',
    (tester) async {
      var open = true;
      var hiddenCount = 0;
      double latestProgress = 1.0;

      await tester.pumpWidget(
        _motionTestApp(
          StatefulBuilder(
            builder: (context, setState) {
              return DaPanelTransition(
                open: open,
                onHidden: () => hiddenCount++,
                builder: (context, progress, child) {
                  latestProgress = progress;
                  if (progress <= 0.001) return const SizedBox.shrink();
                  return Transform.translate(
                    offset: Offset(0, (1 - progress) * 200),
                    child: child,
                  );
                },
                child: DaPanelDragHandle(
                  key: const ValueKey('panel-drag-handle'),
                  extent: 200,
                  onDismiss: () => setState(() => open = false),
                  child: const SizedBox(
                    width: 240,
                    height: 200,
                    child: Text('可拖拽面板'),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(latestProgress, 1.0);

      await tester.fling(
        find.byKey(const ValueKey('panel-drag-handle')),
        const Offset(0, 60),
        1200,
      );
      await tester.pump();
      expect(open, isFalse);
      final afterFling = latestProgress;
      await tester.pump(const Duration(milliseconds: 32));
      expect(latestProgress, lessThan(afterFling));
      await tester.pumpAndSettle();
      expect(latestProgress, 0.0);
      expect(hiddenCount, 1);
      expect(find.text('可拖拽面板'), findsNothing);
    },
  );

  testWidgets(
    'DaDisclosureChevron rotates with springSnappy and DaBreathingDot stops tickers when disabled',
    (tester) async {
      var expanded = false;
      late StateSetter setHostState;
      DaMotion.disableContinuousAnimations = true;
      addTearDown(() => DaMotion.disableContinuousAnimations = false);

      await tester.pumpWidget(
        _motionTestApp(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  DaDisclosureChevron(expanded: expanded),
                  const DaBreathingDot(
                    color: Color(0xFFD69A2D),
                    breathing: true,
                  ),
                ],
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      setHostState(() => expanded = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final rotation = tester.widget<AnimatedRotation>(
        find.byType(AnimatedRotation),
      );
      expect(rotation.turns, 0.25);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets(
    'DaSlidingTrack handles dynamic children shrinking mid-exit without overflow or throwing',
    (tester) async {
      var selectedIndex = 3;
      var itemCount = 4;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _motionTestApp(
          SizedBox(
            width: 220,
            child: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return DaSlidingTrack(
                  axis: Axis.vertical,
                  spacing: 4,
                  selectedIndex: selectedIndex,
                  thumb: const DecoratedBox(
                    key: ValueKey('shrink-exit-pill'),
                    decoration: BoxDecoration(color: Color(0xFFEAEAE6)),
                  ),
                  children: [
                    for (var i = 0; i < itemCount; i++)
                      SizedBox(height: 32, child: Text('项目 $i')),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pill = find.byKey(const ValueKey('shrink-exit-pill'));
      expect(tester.getSize(pill).height, closeTo(32, 0.5));

      // Begin exit fade from index 3 -> -1.
      setHostState(() => selectedIndex = -1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));

      // Shrink list length to 2 while exit animation is mid-flight.
      setHostState(() => itemCount = 2);
      await tester.pumpAndSettle();
      expect(tester.getSize(pill), Size.zero);
      expect(tester.takeException(), isNull);
    },
  );
}

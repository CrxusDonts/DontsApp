import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/agent/agent_conversation_list_items.dart';
import 'package:dontsapp_client/features/agent/agent_thread_widgets.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {ValueNotifier<bool>? reduced}) =>
    buildWorkspaceShadApp(
      themeMode: ThemeMode.light,
      appBuilder: (_) => MaterialApp(
        theme: workspaceTheme(Brightness.light),
        builder: (context, inner) => reduced == null
            ? inner!
            : ValueListenableBuilder(
                valueListenable: reduced,
                builder: (ctx, v, _) => MediaQuery(
                  data: MediaQuery.of(ctx).copyWith(disableAnimations: v),
                  child: inner!,
                ),
              ),
        home: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  testWidgets('icon menu respects edges and skips disabled items by keyboard', (
    tester,
  ) async {
    final controller = MenuController();
    var command = '';
    await tester.pumpWidget(
      _app(
        Align(
          alignment: Alignment.topRight,
          child: DaIconMenu(
            controller: controller,
            icon: Icons.more_horiz,
            tooltip: '文章操作',
            items: [
              DaMenuItem(
                icon: Icons.history,
                label: '历史',
                autofocus: true,
                onPressed: () => command = '历史',
              ),
              const DaMenuItem(
                icon: Icons.search,
                label: '查找',
                onPressed: null,
              ),
              DaMenuItem(
                icon: Icons.link,
                label: '链接',
                onPressed: () => command = '链接',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('文章操作'));
    await tester.pumpAndSettle();
    expect(controller.isOpen, isTrue);
    final menu = find
        .ancestor(
          of: find.text('链接'),
          matching: find.byWidgetPredicate(
            (widget) => widget is Material && widget.shape != null,
          ),
        )
        .last;
    expect(
      tester.getRect(menu).right,
      lessThanOrEqualTo(tester.getRect(find.byType(Scaffold)).right - 8),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(controller.isOpen, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller.isOpen, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller.isOpen, isFalse);
    expect(command, '链接');
  });

  testWidgets('conversation menu becomes visible on keyboard focus', (
    tester,
  ) async {
    var selections = 0;
    await tester.pumpWidget(
      _app(
        SizedBox(
          width: 300,
          child: AgentConversationTile(
            touch: false,
            conversation: const {'id': 'x', 'title': '对话'},
            selected: false,
            onSelect: () => selections++,
            onDelete: () {},
            onLocateAttention: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('agent-conversation-menu-x'));
    final fade = find
        .ancestor(of: menu, matching: find.byType(AnimatedOpacity))
        .first;
    expect(tester.widget<AnimatedOpacity>(fade).opacity, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(fade).opacity, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(selections, 1);
    expect(find.text('删除对话'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(fade).opacity, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(selections, 1);
    expect(find.text('删除对话'), findsOneWidget);
  });
  testWidgets('an exiting jump button passes taps to the conversation', (
    tester,
  ) async {
    int jump = 0, message = 0;
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      _app(
        Stack(
          alignment: Alignment.center,
          children: [
            GestureDetector(
              onTap: () => message++,
              behavior: HitTestBehavior.opaque,
              child: const SizedBox.square(dimension: 260),
            ),
            ValueListenableBuilder(
              valueListenable: shown,
              builder: (_, v, _) => AgentThreadJumpToLatestSwitcher(
                visible: v,
                onPressed: () => jump++,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    shown.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 106));
    await tester.tapAt(
      tester.getCenter(find.byType(AgentThreadJumpToLatestPill)),
    );
    await tester.pumpAndSettle();
    expect(jump, 0);
    expect(message, 1);
  });
  testWidgets(
    'short presses provide feedback before tap wins and cancel on scroll',
    (tester) async {
      var taps = 0;
      final box = find.byKey(const ValueKey('press'));
      await tester.pumpWidget(
        _app(
          DaPressFeedback(
            onTap: () => taps++,
            onLongPress: () {},
            child: const SizedBox.square(
              key: ValueKey('press'),
              dimension: 100,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(tester.getCenter(box));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getRect(box).width, lessThan(100));
      expect(taps, 0);
      await gesture.moveBy(const Offset(0, 50));
      await tester.pumpAndSettle();
      expect(tester.getRect(box).width, 100);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(taps, 0);
      await tester.tapAt(tester.getCenter(box));
      await tester.pumpAndSettle();
      expect(taps, 1);
    },
  );
  testWidgets('an open sheet follows the active appearance without reopening', (
    tester,
  ) async {
    final brightness = ValueNotifier(Brightness.dark);
    addTearDown(brightness.dispose);
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: brightness,
        builder: (_, value, child) => MaterialApp(
          theme: workspaceTheme(value),
          themeMode: ThemeMode.light,
          home: child,
        ),
        child: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showDaBottomSheet<void>(
                context: ctx,
                builder: (_) => const Text('sheet'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final element = tester.element(sheet);
    for (final value in [Brightness.dark, Brightness.light, Brightness.dark]) {
      brightness.value = value;
      await tester.pumpAndSettle();
      expect(tester.element(sheet), same(element));
      final surface = tester.widget<BottomSheet>(sheet);
      expect(surface.backgroundColor, element.da.readingSurfaceSolid);
      expect(element.da.brightness, value);
    }
  });

  testWidgets(
    'changing motion during sheet entry settles both entry and subsequent exit',
    (tester) async {
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showDaBottomSheet<void>(
                context: ctx,
                builder: (_) => const SizedBox(
                  height: 350,
                  child: Center(child: Text('surface')),
                ),
              ),
              child: const Text('open'),
            ),
          ),
          reduced: reduced,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      final surface = find.text('surface');
      final before = tester.getCenter(surface).dy;
      reduced.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final after = tester.getCenter(surface).dy;
      expect(after, lessThan(before));
      await tester.pumpAndSettle();
      expect(tester.getCenter(surface).dy, after);
      Navigator.of(tester.element(surface)).pop();
      await tester.pump();
      await tester.pump();
      expect(surface, findsNothing);
    },
  );
}

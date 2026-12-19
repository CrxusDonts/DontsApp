import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/features/agent/agent_delegated_task_row.dart';
import 'package:dontsapp_client/features/agent/agent_markdown_view.dart';
import 'package:dontsapp_client/features/agent/agent_thread_widgets.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

Widget _wrapAgentMotionApp(Widget child, {bool disableAnimations = false}) {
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
    'AgentThreadJumpToLatestSwitcher animates visibility with DaMotion.springSnappy and settles',
    (tester) async {
      var visible = false;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _wrapAgentMotionApp(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return AgentThreadJumpToLatestSwitcher(
                visible: visible,
                onPressed: () {},
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('agent-jump-to-latest')), findsNothing);

      setHostState(() => visible = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(
        find.byKey(const ValueKey('agent-jump-to-latest')),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('agent-jump-to-latest')),
          matching: find.byType(ScaleTransition),
        ),
        findsOneWidget,
      );
      await tester.pumpAndSettle();

      setHostState(() => visible = false);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('agent-jump-to-latest')), findsNothing);
    },
  );

  testWidgets(
    'AgentDelegatedTaskRow completion pop uses DaMotion.springBouncy and settles cleanly',
    (tester) async {
      DaMotion.disableContinuousAnimations = true;
      addTearDown(() => DaMotion.disableContinuousAnimations = false);

      var status = 'running';
      late StateSetter setHostState;

      await tester.pumpWidget(
        _wrapAgentMotionApp(
          StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return SizedBox(
                width: 480,
                child: AgentDelegatedTaskRow(
                  key: const ValueKey('delegated-row'),
                  task: <String, dynamic>{
                    'id': 'sub-1',
                    'role': '整理收集',
                    'status': status,
                  },
                  selected: false,
                  lane: 0,
                  last: true,
                  cancelling: false,
                  cancelError: false,
                  compact: false,
                  narrow: false,
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      setHostState(() => status = 'succeeded');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(find.byType(ScaleTransition), findsWidgets);

      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  testWidgets(
    'AgentMarkdownView reads DaMotion.fadeOverlayOf(context) for streaming block fade-in',
    (tester) async {
      await tester.pumpWidget(
        _wrapAgentMotionApp(
          const AgentMarkdownView(data: '流式回答内容', isStreaming: true),
        ),
      );
      await tester.pump();
      final normalMarkdown = tester.widget<GptMarkdown>(
        find.byType(GptMarkdown),
      );
      expect(normalMarkdown.blockAnimationDuration, DaMotion.fadeOverlay);

      await tester.pumpWidget(
        _wrapAgentMotionApp(
          disableAnimations: true,
          const AgentMarkdownView(data: '流式回答内容', isStreaming: true),
        ),
      );
      await tester.pump();
      final reducedMarkdown = tester.widget<GptMarkdown>(
        find.byType(GptMarkdown),
      );
      expect(reducedMarkdown.blockAnimationDuration, Duration.zero);
    },
  );
}

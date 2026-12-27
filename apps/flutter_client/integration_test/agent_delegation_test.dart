import 'dart:convert';
import 'dart:io';

import 'package:dontsapp_client/app/donts_app.dart';
import 'package:dontsapp_client/data/session.dart';
import 'package:dontsapp_client/features/agent/agent_delegated_tasks.dart';
import 'package:dontsapp_client/features/agent/agent_protocol.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/memory_session_store.dart';

import 'support/agent_history.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  FlutterSecureStorage.setMockInitialValues({});
  const configPath = String.fromEnvironment('DONTS_TEST_CONFIG');
  const agent = '/api/v1/agent';

  testWidgets(
    'delegated tasks update live and restore in the original macOS conversation',
    (tester) async {
      late final SessionController session;
      late final Uri modelOrigin;
      late final String goal, instruction;
      late final List<Map<String, dynamic>> expected;

      await tester.runAsync(() async {
        final fixture = agentMap(
          jsonDecode(await File(configPath).readAsString()),
        );
        final origin = Uri.parse(fixture['origin'] as String);
        expect(origin.scheme, 'http');
        expect(origin.host, '127.0.0.1');
        modelOrigin = Uri.parse(fixture['modelOrigin'] as String);
        expect(modelOrigin.scheme, 'http');
        expect(modelOrigin.host, '127.0.0.1');
        final delegation = agentMap(fixture['delegation']);
        goal = delegation['goal'] as String;
        instruction = delegation['instruction'] as String;
        expected = agentList(delegation['tasks']);
        expect(expected, hasLength(2));
        session = SessionController(
          origin: origin,
          store: MemorySessionStore(),
        );
        await session.signIn(
          fixture['email'] as String,
          fixture['password'] as String,
        );
        expect(session.account, isNotNull, reason: session.error);
      });

      Future<void> wait(Finder finder, {int count = 1}) async {
        final deadline = DateTime.now().add(const Duration(seconds: 18));
        while (finder.evaluate().length != count &&
            DateTime.now().isBefore(deadline)) {
          await tester.pump(const Duration(milliseconds: 80));
        }
        expect(finder, findsNWidgets(count));
      }

      Future<void> tap(Finder finder) async {
        await wait(finder);
        await tester.pump(const Duration(milliseconds: 300));
        await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
        await tester.pump();
        await wait(finder.hitTestable());
        await tester.tap(finder);
        await tester.pump();
      }

      final card = find.byType(AgentDelegatedTasks);
      Finder inCard(String value) =>
          find.descendant(of: card, matching: find.text(value));
      final composer = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            (widget.decoration?.hintText?.startsWith('向 Agent 提问') ?? false),
        description: 'Agent composer',
      );
      await tester.pumpWidget(DontsApp(session: session));
      await tap(
        find.byKey(
          ValueKey(Platform.isAndroid ? 'mobile-nav-agent' : 'nav-agent'),
        ),
      );
      await wait(composer);
      await tester.enterText(composer, goal);
      await tap(enabledAgentSend);
      for (final child in expected) {
        await wait(inCard(child['role'] as String));
        expect(inCard(child['summary'] as String), findsNothing);
      }
      await wait(
        find.descendant(
          of: card,
          matching: find.bySemanticsLabel(RegExp('运行中')),
        ),
        count: 2,
      );

      late final String conversationId;
      late final List<String> initialIds;
      Future<Map<String, dynamic>> parent() async {
        final snapshot = agentMap(
          await session.api.get(
            '$agent/conversations/$conversationId/snapshot',
          ),
        );
        return agentList(snapshot['tasks']).single;
      }

      await tester.runAsync(() async {
        final conversation = agentList(
          await session.api.get('$agent/conversations'),
        ).single;
        conversationId = conversation['id'] as String;
        final children = agentList((await parent())['delegatedTasks']);
        initialIds = children.map((child) => child['id'] as String).toList();
        expect(initialIds.toSet(), hasLength(2));
        expect(
          children.map((child) => child['goal']),
          expected.map((child) => child['goal']),
        );
        expect(children.map((child) => child['status']), [
          'running',
          'running',
        ]);
      });

      // The parent can return before the delegated readers finish.
      await tap(
        find.byKey(ValueKey('agent-delegated-steer-${initialIds.first}')),
      );
      final input = find.byKey(const ValueKey('agent-child-instruction'));
      await wait(input);
      await tester.enterText(input, instruction);
      await tester.pump();
      await tap(find.text('发送指令'));
      await wait(input, count: 0);
      await tester.runAsync(() async {
        final client = HttpClient();
        try {
          final request = await client.getUrl(
            modelOrigin.replace(path: '/__test/delegation-release'),
          );
          final response = await request.close();
          await response.drain<void>();
          expect(response.statusCode, HttpStatus.noContent);
        } finally {
          client.close(force: true);
        }
      });

      Future<void> expectCompletedRows() async {
        await wait(
          find.descendant(
            of: card,
            matching: find.textContaining('2 个子智能体已完成', findRichText: true),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        if (inCard(expected.first['role'] as String).evaluate().isEmpty) {
          await tap(find.byKey(const ValueKey('agent-delegated-toggle')));
        }
        for (final (index, child) in expected.indexed) {
          final row = find.byKey(ValueKey(initialIds[index]));
          await wait(inCard(child['role'] as String));
          await tap(
            find.byKey(ValueKey('agent-lane-summary-${initialIds[index]}')),
          );
          final goal = find.descendant(
            of: row,
            matching: find.text(child['goal'] as String),
          );
          final summary = find.descendant(
            of: row,
            matching: find.text(child['summary'] as String),
          );
          await wait(goal);
          await wait(summary);
          await tester.pumpAndSettle();
          await Scrollable.ensureVisible(
            tester.element(summary),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await wait(summary.hitTestable());
        }
      }

      await expectCompletedRows();

      // Tap first delegated task card -> opens workspace subagents tab on demand,
      // switches to the second sibling chip, then closes the pane.
      final secondChildId = initialIds.last;
      await tap(inCard(expected.first['role'] as String));
      final workspacePane = find.byKey(const ValueKey('agent-workspace-pane'));
      await wait(workspacePane);
      final goalBlock = find.descendant(
        of: workspacePane,
        matching: find.byKey(const ValueKey('agent-subagent-goal-block')),
      );
      Finder selectedGoal(Map<String, dynamic> child) => find.descendant(
        of: goalBlock,
        matching: find.text(child['goal'] as String),
      );
      await wait(selectedGoal(expected.first));
      await tap(find.byKey(ValueKey('agent-subagent-chip-$secondChildId')));
      await wait(selectedGoal(expected.last));
      expect(selectedGoal(expected.first), findsNothing);
      await tap(find.byTooltip('关闭预览'));
      await wait(workspacePane, count: 0);

      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 12));
        Map<String, dynamic> task;
        do {
          task = await parent();
          if (task['status'] == 'completed') break;
          await Future<void>.delayed(const Duration(milliseconds: 80));
        } while (DateTime.now().isBefore(deadline));
        expect(task['status'], 'completed');
        final children = agentList(task['delegatedTasks']);
        expect(children.map((child) => child['id']), initialIds);
        expect(
          children.map((child) => child['summary']),
          expected.map((child) => child['summary']),
        );
      });

      await tap(newAgentConversation);
      await wait(card, count: 0);

      await tap(agentHistoryEntry(conversationId));
      await expectCompletedRows();
    },
  );
}

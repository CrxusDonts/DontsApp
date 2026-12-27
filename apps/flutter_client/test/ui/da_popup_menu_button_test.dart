import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// Shares Flutter Material primitives with app shell.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _ShellHarness extends StatefulWidget {
  const _ShellHarness();

  @override
  State<_ShellHarness> createState() => _ShellHarnessState();
}

class _ShellHarnessState extends State<_ShellHarness> {
  String _conversation = 'conv-1';

  void switchConversation(String next) {
    setState(() => _conversation = next);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: workspaceTheme(Brightness.light),
      home: Scaffold(
        body: Row(
          children: <Widget>[
            SizedBox(
              width: 180,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextButton(
                    key: const ValueKey('sidebar-conv-2'),
                    onPressed: () => switchConversation('conv-2'),
                    child: const Text('切换到对话 2'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Navigator(
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (innerContext) => _ConversationPane(
                    key: ValueKey(_conversation),
                    conversationId: _conversation,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConversationPane extends StatelessWidget {
  const _ConversationPane({super.key, required this.conversationId});

  final String conversationId;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('当前：$conversationId', key: const ValueKey('active-conv-label')),
        DaPopupMenuButton<String>(
          key: const ValueKey('fork-menu-trigger'),
          tooltip: '消息操作',
          itemBuilder: (menuContext) => <PopupMenuEntry<String>>[
            daPopupMenuItem<String>(
              menuContext,
              value: conversationId,
              icon: Icons.call_split,
              label: '从这里另开对话',
            ),
          ],
          child: const SizedBox(
            width: 32,
            height: 32,
            child: Icon(Icons.more_horiz),
          ),
        ),
      ],
    );
  }
}

void main() {
  testWidgets(
    'root barrier intercepts outer sidebar tap and closes menu without switching',
    (tester) async {
      await tester.pumpWidget(const _ShellHarness());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('fork-menu-trigger')));
      await tester.pumpAndSettle();
      expect(find.text('从这里另开对话'), findsOneWidget);

      // Target the barrier at the coordinates of the row beneath it.
      final underMenu = tester.getCenter(
        find.byKey(const ValueKey('sidebar-conv-2')),
      );
      await tester.tapAt(underMenu);
      await tester.pumpAndSettle();

      expect(find.text('从这里另开对话'), findsNothing);
      expect(find.text('当前：conv-1'), findsOneWidget);
    },
  );

  testWidgets(
    'programmatic conversation switch closes open DaPopupMenuButton cleanly',
    (tester) async {
      await tester.pumpWidget(const _ShellHarness());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('fork-menu-trigger')));
      await tester.pumpAndSettle();
      expect(find.text('从这里另开对话'), findsOneWidget);

      tester
          .state<_ShellHarnessState>(find.byType(_ShellHarness))
          .switchConversation('conv-2');
      await tester.pumpAndSettle();

      expect(find.text('当前：conv-2'), findsOneWidget);
      expect(find.text('从这里另开对话'), findsNothing);
    },
  );

  testWidgets(
    'selecting DaPopupMenuButton item runs callback once and keeps opened DaDialog alive',
    (tester) async {
      final selected = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: workspaceTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => DaPopupMenuButton<String>(
                key: const ValueKey('dialog-menu-trigger'),
                onSelected: (value) {
                  selected.add(value);
                  showDaDialog<void>(
                    context: context,
                    builder: (_) => const Material(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('另开对话确认框'),
                      ),
                    ),
                  );
                },
                itemBuilder: (menuContext) => <PopupMenuEntry<String>>[
                  daPopupMenuItem<String>(
                    menuContext,
                    value: 'anchor-1',
                    label: '从这里另开对话',
                  ),
                ],
                child: const Text('操作'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('dialog-menu-trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从这里另开对话'));
      await tester.pumpAndSettle();

      expect(selected, <String>['anchor-1']);
      expect(find.text('另开对话确认框'), findsOneWidget);
    },
  );
}

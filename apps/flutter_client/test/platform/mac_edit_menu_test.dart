import 'dart:async';

import 'package:dontsapp_client/platform/mac_edit_menu.dart';
import 'package:dontsapp_client/ui/core/da_paste_target.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('test/mac-edit');
  late TextEditingController controller;
  late List<String> commands;
  late bool webView;
  late int pastes;

  setUp(() {
    webView = false;
    commands = [];
    pastes = 0;
    controller = TextEditingController(text: '保留原文');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'performEdit');
          commands.add(call.arguments as String);
          return webView;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    controller.dispose();
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              DaPasteTarget(
                onPaste: () => pastes++,
                child: TextField(controller: controller),
              ),
              const TextField(),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
  }

  testWidgets('Edit uses the focused field and its custom paste action', (
    tester,
  ) async {
    await open(tester);
    await MacEditCommand.selectAll.invoke(channel: channel);
    expect(controller.selection.textInside(controller.text), '保留原文');
    await MacEditCommand.paste.invoke(channel: channel);
    await tester.pump();
    expect(pastes, 1);
    expect(commands, ['selectAll', 'paste']);
    expect(controller.text, '保留原文');
  });

  testWidgets('native WebKit commands never reach another field', (
    tester,
  ) async {
    await open(tester);
    webView = true;
    final original = controller.value;
    for (final command in MacEditCommand.values) {
      await command.invoke(channel: channel);
    }
    await tester.pump();
    expect(commands, ['undo', 'redo', 'cut', 'copy', 'paste', 'selectAll']);
    expect(pastes, 0);
    expect(controller.value, original);
  });

  testWidgets('a delayed responder check cannot paste after focus moves', (
    tester,
  ) async {
    await open(tester);
    final response = Completer<bool>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) => response.future);
    final pending = MacEditCommand.paste.invoke(channel: channel);
    await tester.tap(find.byType(TextField).last);
    await tester.pump();
    response.complete(false);
    await pending;
    expect(pastes, 0);
    expect(controller.text, '保留原文');
  });
}

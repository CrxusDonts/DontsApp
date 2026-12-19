import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';
// Shares Flutter Material primitives with app shell.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrapCodeBlock({
  required Widget child,
  Brightness brightness = Brightness.light,
}) {
  return MaterialApp(
    theme: workspaceTheme(brightness),
    home: Builder(
      builder: (context) => ensureDaShadTheme(
        context,
        child: Scaffold(
          body: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    ),
  );
}

void main() {
  test('daNormalizeSyntaxLanguageAlias and daHighlightCode cover aliases and limits', () async {
    expect(daNormalizeSyntaxLanguageAlias('TS'), 'typescript');
    expect(daNormalizeSyntaxLanguageAlias('zsh'), 'bash');
    expect(daNormalizeSyntaxLanguageAlias('docker'), 'dockerfile');

    final py = await daHighlightCode('def run():\n  return 42\n', language: 'python');
    expect(py.label, 'python');
    expect(py.tokens, isNotNull);
    expect(py.tokens!.tokenCount, greaterThan(0));

    final plain = await daHighlightCode('hello world', language: 'text');
    expect(plain.label, 'text');
    expect(plain.tokens, isNull);

    final oversized = await daHighlightCode('a' * (kDaSyntaxMaxSourceLength + 1), language: 'dart');
    expect(oversized.tokens, isNull);
  });

  testWidgets('DaCodeBlock highlights code and handles toast, inline, and custom copy', (
    tester,
  ) async {
    final clipboardCopies = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboardCopies.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    String? customCopied;
    await tester.pumpWidget(
      _wrapCodeBlock(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const DaCodeBlock(
              language: 'dart',
              code: 'const answer = 42;',
              selectable: true,
              copyFeedback: DaCodeBlockCopyFeedback.inline,
            ),
            const DaCodeBlock(
              language: '',
              code: 'plain body',
              wrapped: true,
              copyFeedback: DaCodeBlockCopyFeedback.toast,
            ),
            DaCodeBlock(
              language: 'json',
              code: '{"ok":true}',
              onCopy: (code) => customCopied = code,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('dart'), findsOneWidget);
    expect(find.text('text'), findsOneWidget);
    expect(find.text('json'), findsOneWidget);

    final da = DaTokens.forBrightness(Brightness.light);
    final selectable = tester.widget<SelectableText>(find.byType(SelectableText));
    final colors = selectable.textSpan?.children
        ?.whereType<TextSpan>()
        .map((s) => s.style?.color)
        .whereType<Color>()
        .toSet();
    expect(colors, contains(da.codeKeyword));
    expect(colors, contains(da.codeNumber));

    // Inline feedback flips button label to 已复制.
    await tester.tap(find.text('复制').first);
    await tester.pump();
    expect(find.text('已复制'), findsOneWidget);
    expect(clipboardCopies, ['const answer = 42;']);

    // Toast feedback shows 已复制代码.
    await tester.tap(find.text('复制').first);
    await tester.pumpAndSettle();
    expect(find.text('已复制代码'), findsOneWidget);
    expect(clipboardCopies.last, 'plain body');

    // Custom copy callback skips built-in clipboard write.
    await tester.tap(find.text('复制').last);
    await tester.pump();
    expect(customCopied, '{"ok":true}');

    // Flush the 2s inline copied timer cleanly.
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });
}

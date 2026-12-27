import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/platform/html_runtime_preview.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

// Use the host's existing height callback to observe the isolated frame. The
// first script, CSS and later media events must agree. A reload resets changes.
const _article = '''
<style>
  html, body { margin: 0; padding: 0 }
  #preview { height: 100px }
  @media (prefers-color-scheme: light) {
    #preview[data-state="light-0"] { height: 168px }
    #preview[data-state="light-2"] { height: 264px }
  }
  @media (prefers-color-scheme: dark) {
    #preview[data-state="dark-1"] { height: 216px }
  }
</style>
<article id="preview">跟随阅读外观的预览</article>
<script>
  const preview = document.getElementById('preview');
  const theme = matchMedia('(prefers-color-scheme: dark)');
  let changes = 0;
  function render() {
    preview.dataset.state = (theme.matches ? 'dark-' : 'light-') + changes;
  }
  theme.addEventListener('change', () => { changes++; render(); });
  render();
</script>
''';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('HTML preview changes appearance without resetting its state', (
    tester,
  ) async {
    final brightness = ValueNotifier(Brightness.light);
    addTearDown(brightness.dispose);
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: brightness,
        builder: (context, value, _) => MaterialApp(
          theme: workspaceTheme(value),
          themeAnimationDuration: Duration.zero,
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: HtmlRuntimePreview(html: _article, autoHeight: true),
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> expectHeight(double expected) async {
      final preview = find.byType(HtmlRuntimePreview);
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
        if ((tester.getSize(preview).height - expected).abs() <= 2) return;
      }
      expect(tester.getSize(preview).height, closeTo(expected, 2));
    }

    await expectHeight(168);
    brightness.value = Brightness.dark;
    await expectHeight(216);
    brightness.value = Brightness.light;
    await expectHeight(264);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}

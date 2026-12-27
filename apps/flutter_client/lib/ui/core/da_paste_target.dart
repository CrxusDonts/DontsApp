import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A field or drop zone that accepts more than plain text. Hardware shortcuts
/// and the macOS Edit menu both dispatch the same PasteTextIntent.
class DaPasteTarget extends StatelessWidget {
  const DaPasteTarget({super.key, required this.onPaste, required this.child});

  final VoidCallback onPaste;
  final Widget child;

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: const {
      SingleActivator(
        LogicalKeyboardKey.keyV,
        meta: true,
        includeRepeats: false,
      ): PasteTextIntent(
        SelectionChangedCause.keyboard,
      ),
      SingleActivator(
        LogicalKeyboardKey.keyV,
        control: true,
        includeRepeats: false,
      ): PasteTextIntent(
        SelectionChangedCause.keyboard,
      ),
    },
    child: Actions(
      actions: {
        PasteTextIntent: CallbackAction<PasteTextIntent>(
          onInvoke: (_) {
            onPaste();
            return null;
          },
        ),
      },
      child: child,
    ),
  );
}

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Check live controller values at dismissal, including fields that do not
/// rebuild the form. Successful submissions still pop with their own result.
class DaDraftGuard extends StatefulWidget {
  const DaDraftGuard({
    super.key,
    required this.busy,
    required this.changed,
    this.isComposing,
    required this.confirmDiscard,
    required this.child,
  });

  final bool busy;
  final bool Function() changed;
  final bool Function()? isComposing;
  final Future<bool?> Function(BuildContext context) confirmDiscard;
  final Widget child;

  @override
  State<DaDraftGuard> createState() => _DaDraftGuardState();
}

class _DaDraftGuardState extends State<DaDraftGuard> {
  bool _confirming = false;

  Future<void> _dismiss(bool didPop, Object? result) async {
    if (didPop || widget.busy || _confirming) return;
    _confirming = true;
    try {
      if (widget.changed() && await widget.confirmDiscard(context) != true) {
        return;
      }
      if (mounted && !widget.busy && ModalRoute.isCurrentOf(context) == true) {
        Navigator.of(context).pop();
      }
    } finally {
      _confirming = false;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: _dismiss,
    child: FocusScope(
      autofocus: true,
      onKeyEvent: (_, event) {
        const escape = SingleActivator(
          LogicalKeyboardKey.escape,
          includeRepeats: false,
        );
        if (!escape.accepts(event, HardwareKeyboard.instance)) {
          return KeyEventResult.ignored;
        }
        final input = FocusManager.instance.primaryFocus?.context
            ?.findAncestorStateOfType<EditableTextState>();
        final composing = input?.widget.controller.value.composing;
        if (widget.isComposing?.call() == true ||
            (composing != null &&
                composing.isValid &&
                !composing.isCollapsed)) {
          return KeyEventResult.ignored;
        }
        if (!widget.busy &&
            !_confirming &&
            ModalRoute.isCurrentOf(context) == true) {
          Navigator.of(context).maybePop();
        }
        return KeyEventResult.handled;
      },
      child: widget.child,
    ),
  );
}

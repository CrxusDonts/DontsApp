import 'package:flutter/widgets.dart';

import 'da_tokens.dart';

/// Keep the app's custom artwork while Flutter owns focus, selection and semantics.
class DaRadioChoice<T> extends StatefulWidget {
  const DaRadioChoice({
    super.key,
    required this.value,
    required this.builder,
    this.enabled = true,
    this.radius,
  });

  final T value;
  final bool enabled;
  final BorderRadiusGeometry? radius;
  final Widget Function(BuildContext context, bool hovered) builder;

  @override
  State<DaRadioChoice<T>> createState() => _DaRadioChoiceState<T>();
}

class _DaRadioChoiceState<T> extends State<DaRadioChoice<T>> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return RawRadio<T>(
      value: widget.value,
      groupRegistry: RadioGroup.maybeOf<T>(context),
      enabled: widget.enabled,
      focusNode: _focus,
      autofocus: false,
      toggleable: false,
      mouseCursor: WidgetStatePropertyAll(
        widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      ),
      builder: (context, radio) {
        final states = radio.states;
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: widget.radius ?? da.borderRadiusControl,
            border: states.contains(WidgetState.focused)
                ? Border.all(color: da.accentFg, width: 2)
                : null,
          ),
          child: widget.builder(context, states.contains(WidgetState.hovered)),
        );
      },
    );
  }
}

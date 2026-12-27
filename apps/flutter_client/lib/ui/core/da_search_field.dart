// Shares the platform text editor, keyboard actions and selection menu.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show LucideIcons;

import 'da_icon_button.dart';
import 'da_motion.dart';
import 'da_responsive.dart';
import 'da_tokens.dart';

/// Inline search for sidebars and list filters. A clear button has the same
/// footprint as the leading icon, so typing never moves the results below.
class DaSearchField extends StatefulWidget {
  const DaSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onClear,
    this.clearLabel = '清空搜索',
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.leadingAction,
    this.errorText,
    this.touch = false,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String hint;
  final String clearLabel;
  final VoidCallback onClear;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final ({String label, VoidCallback onPressed})? leadingAction;
  final String? Function(String)? errorText;
  final bool touch;
  final bool autofocus;

  @override
  State<DaSearchField> createState() => _DaSearchFieldState();
}

class _DaSearchFieldState extends State<DaSearchField> {
  final _localFocus = FocusNode();
  FocusNode get _focus => widget.focusNode ?? _localFocus;

  @override
  void dispose() {
    _localFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final size = widget.touch ? 44.0 : daControlExtent(context, 32);
    final bounds = BoxConstraints.tightFor(width: size, height: size);
    final icon = switch (widget.leadingAction) {
      null => Icon(LucideIcons.search, size: 14, color: da.ink2),
      final action => DaIconButton(
        icon: LucideIcons.search,
        tooltip: action.label,
        onPressed: action.onPressed,
        size: size,
        iconSize: 14,
      ),
    };
    return Material(
      type: MaterialType.transparency,
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: widget.controller,
        builder: (context, value, _) {
          final composing =
              value.isComposingRangeValid && !value.composing.isCollapsed;
          final error = composing ? null : widget.errorText?.call(value.text);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListenableBuilder(
                listenable: _focus,
                builder: (context, child) => DaAnimatedSurface(
                  padding: const EdgeInsets.all(1),
                  duration: DaMotion.fadeFastOf(context),
                  curve: DaMotion.tactileCurve,
                  decoration: da.searchDecoration(focused: _focus.hasFocus),
                  child: child,
                ),
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  autofocus: widget.autofocus,
                  autocorrect: false,
                  textAlignVertical: TextAlignVertical.center,
                  textInputAction: TextInputAction.search,
                  onChanged: widget.onChanged,
                  onSubmitted: widget.onSubmitted,
                  style: da.uiTextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: da.ink,
                  ),
                  decoration: InputDecoration(
                    hintText: widget.hint,
                    hintStyle: da.uiTextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: da.ink2,
                    ),
                    isDense: true,
                    filled: false,
                    contentPadding: const EdgeInsetsDirectional.only(
                      top: 5,
                      bottom: 5,
                      end: 6,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    prefixIcon: icon,
                    prefixIconConstraints: bounds,
                    suffixIconConstraints: bounds,
                    suffixIcon: value.text.isEmpty || composing
                        ? null
                        : DaIconButton(
                            icon: LucideIcons.x,
                            tooltip: widget.clearLabel,
                            iconSize: 14,
                            size: size,
                            onPressed: () {
                              widget.onClear();
                              if (mounted) _focus.requestFocus();
                            },
                          ),
                  ),
                ),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: da.uiTextStyle(fontSize: 12, color: da.danger),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

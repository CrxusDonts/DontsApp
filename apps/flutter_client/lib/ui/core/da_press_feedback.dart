import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'da_motion_tokens.dart';
import 'da_spring.dart';
import 'da_tokens.dart';

/// Tactile press-feedback proportions unified across capsules and list rows.
enum DaPressVariant {
  /// Pill/capsule buttons and icon controls (`scale: 0.97`, `opacity: 0.72`).
  capsule,

  /// Full-width list rows and cards (`scale: 0.985`, `opacity: 0.78`).
  row,
}

/// Unified Native press & hover interaction wrapper using [DaMotion.springTactile]
/// (`scale`) and [DaMotion.fadeFast] (`opacity`).
///
/// Degrades cleanly to zero tickers when [DaMotion.isReduced] is active or
/// [enabled] is `false`.
class DaPressFeedback extends StatefulWidget {
  const DaPressFeedback({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.focusRadius,
    this.focusNode,
    this.focusColor,
    this.variant = DaPressVariant.capsule,
    this.enabled = true,
    this.cursor,
    this.onHoverChanged,
    this.onPressedChanged,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Supply the surface radius for keyboard activation. Leave this null if a
  /// parent or child already owns traversal (for example a roving tree row).
  final BorderRadius? focusRadius;
  final FocusNode? focusNode;
  final Color? focusColor;
  final DaPressVariant variant;
  final bool enabled;
  final MouseCursor? cursor;
  final ValueChanged<bool>? onHoverChanged;
  final ValueChanged<bool>? onPressedChanged;
  final HitTestBehavior behavior;

  @override
  State<DaPressFeedback> createState() => _DaPressFeedbackState();
}

class _DaPressFeedbackState extends State<DaPressFeedback> {
  bool _pressed = false;
  int? _pointer;
  Offset? _start;

  void _release(int pointer) {
    if (_pointer != pointer) return;
    _pointer = null;
    _start = null;
    _setPressed(false);
  }

  bool get _interactive =>
      widget.enabled && (widget.onTap != null || widget.onLongPress != null);

  void _setPressed(bool next) {
    if (_pressed == next) return;
    setState(() => _pressed = next);
    widget.onPressedChanged?.call(next);
  }

  @override
  void didUpdateWidget(DaPressFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_interactive && _pressed) {
      _pointer = null;
      _setPressed(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _interactive;
    final reduced = DaMotion.isReduced(context);
    final (pressedScale, pressedOpacity) = switch (widget.variant) {
      DaPressVariant.capsule => (0.97, 0.72),
      DaPressVariant.row => (0.985, 0.78),
    };
    final engaged = active && _pressed && !reduced;

    Widget content = widget.child;
    if (!reduced && active) {
      content = AnimatedScale(
        scale: engaged ? pressedScale : 1.0,
        duration: DaMotion.tactileDuration,
        curve: const DaSpringCurve(DaMotion.springTactile),
        child: AnimatedOpacity(
          opacity: engaged ? pressedOpacity : 1.0,
          duration: DaMotion.fadeFastOf(context),
          curve: const DaSpringCurve(DaMotion.springTactile),
          child: content,
        ),
      );
    }

    if (widget.focusRadius case final radius?
        when active && widget.onTap != null) {
      content = DaControlFocus(
        radius: radius,
        onActivate: widget.onTap,
        focusNode: widget.focusNode,
        color: widget.focusColor,
        child: content,
      );
    }

    if (!active && widget.cursor == null && widget.onHoverChanged == null) {
      return content;
    }

    return MouseRegion(
      cursor:
          widget.cursor ??
          (active ? SystemMouseCursors.click : MouseCursor.defer),
      onEnter: (_) => widget.onHoverChanged?.call(true),
      onExit: (_) {
        widget.onHoverChanged?.call(false);
        _setPressed(false);
      },
      child: active
          ? Listener(
              // Start visual feedback before the tap vs. scroll arena resolves.
              // Only GestureDetector can commit a pointer action.
              onPointerDown: (e) {
                if (_pointer != null || e.buttons != kPrimaryButton) return;
                _pointer = e.pointer;
                _start = e.position;
                _setPressed(true);
              },
              onPointerMove: (e) {
                if (_start != null &&
                    (e.position - _start!).distance > kTouchSlop) {
                  _release(e.pointer);
                }
              },
              onPointerUp: (e) => _release(e.pointer),
              onPointerCancel: (e) => _release(e.pointer),
              child: GestureDetector(
                behavior: widget.behavior,
                onTapCancel: () => _setPressed(false),
                onTap: widget.onTap,
                onLongPress: widget.onLongPress,
                child: content,
              ),
            )
          : content,
    );
  }
}

/// An inset focus ring never changes layout. For a trigger with its own
/// keyboard handler, observe descendant focus without adding another stop.
class DaControlFocus extends StatelessWidget {
  const DaControlFocus({
    super.key,
    required this.radius,
    required this.child,
    this.onActivate,
    this.focusNode,
    this.color,
  });

  final BorderRadius radius;
  final Widget child;
  final VoidCallback? onActivate;
  final FocusNode? focusNode;
  final Color? color;

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (!node.hasPrimaryFocus ||
        onActivate == null ||
        event is! KeyDownEvent ||
        keyboard.isMetaPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey != LogicalKeyboardKey.space &&
        event.logicalKey != LogicalKeyboardKey.enter &&
        event.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    onActivate!();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focusNode,
    canRequestFocus: onActivate != null,
    onKeyEvent: _handleKey,
    child: Builder(
      builder: (context) {
        final node = Focus.of(context);
        final focused = onActivate == null
            ? node.hasFocus
            : node.hasPrimaryFocus;
        return DaFocusRing(
          radius: radius,
          focused: focused,
          color: color,
          child: child,
        );
      },
    ),
  );
}

/// Paint over the surface so showing focus never moves or rebuilds its content.
class DaFocusRing extends StatelessWidget {
  const DaFocusRing({
    super.key,
    required this.radius,
    required this.focused,
    required this.child,
    this.color,
  });

  final BorderRadius radius;
  final bool focused;
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      borderRadius: radius,
      border: focused
          ? Border.all(color: color ?? context.da.accentFg, width: 1.5)
          : null,
    ),
    child: child,
  );
}

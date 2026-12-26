import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;
import 'package:flutter/widgets.dart';

import 'da_motion_tokens.dart';
import 'da_spring.dart';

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
              // Only GestureDetector can actually commit the action.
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

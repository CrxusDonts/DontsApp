import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'da_motion_tokens.dart';
import 'da_spring.dart';

/// Vertical rolling-digit counter aligned with Web's `@number-flow/react`.
///
/// When [value] changes and [animate] is `true` (and [DaMotion.isReduced] is
/// `false`), changed digits roll vertically along [DaMotion.springFluid] while
/// added/removed leading slots smoothly expand or collapse width. Once settled,
/// renders a single [Text] node with zero active tickers.
class DaRollingNumber extends StatefulWidget {
  const DaRollingNumber({
    super.key,
    required this.value,
    required this.style,
    this.animate = true,
    this.textAlign = TextAlign.start,
    this.textScaler,
  });

  final String value;
  final TextStyle style;
  final bool animate;
  final TextAlign textAlign;
  final TextScaler? textScaler;

  @override
  State<DaRollingNumber> createState() => _DaRollingNumberState();
}

class _DaRollingNumberState extends State<DaRollingNumber>
    with SingleTickerProviderStateMixin {
  late final DaSpringController _spring = DaSpringController(
    vsync: this,
    value: 1.0,
    lowerBound: 0.0,
    upperBound: 1.0,
  )..addStatusListener(_handleStatus);

  String? _previousValue;
  double _direction = 1.0;

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        !_spring.isAnimating &&
        _previousValue != null &&
        mounted) {
      setState(() => _previousValue = null);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (DaMotion.isReduced(context) && _previousValue != null) {
      _spring.jumpTo(1.0);
      _previousValue = null;
    }
  }

  @override
  void didUpdateWidget(DaRollingNumber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) return;
    if (!widget.animate || DaMotion.isReduced(context)) {
      _spring.jumpTo(1.0);
      _previousValue = null;
      return;
    }
    _previousValue = oldWidget.value;
    _direction = _resolveDirection(oldWidget.value, widget.value);
    _spring.jumpTo(0.0);
    _spring.animateToSpring(1.0, spring: DaMotion.springFluid);
  }

  double _resolveDirection(String from, String to) {
    final a = double.tryParse(from.replaceAll(',', '').trim());
    final b = double.tryParse(to.replaceAll(',', '').trim());
    if (a != null && b != null) {
      return b >= a ? 1.0 : -1.0;
    }
    return to.compareTo(from) >= 0 ? 1.0 : -1.0;
  }

  bool _isDigit(String ch) =>
      ch.length == 1 && ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57;

  @override
  void dispose() {
    _spring.removeStatusListener(_handleStatus);
    _spring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scaler = widget.textScaler ?? TextScaler.noScaling;
    final prev = _previousValue;
    if (prev == null ||
        !widget.animate ||
        DaMotion.isReduced(context) ||
        !_spring.isAnimating) {
      return Text(
        widget.value,
        style: widget.style,
        textAlign: widget.textAlign,
        textScaler: scaler,
      );
    }

    final oldChars = prev.split('');
    final newChars = widget.value.split('');
    final slotCount = math.max(oldChars.length, newChars.length);

    return AnimatedBuilder(
      animation: _spring,
      builder: (context, _) {
        final t = _spring.value.clamp(0.0, 1.0);
        final slots = <Widget>[];
        for (var i = 0; i < slotCount; i++) {
          final rightIndex = slotCount - 1 - i;
          final oldChar = rightIndex < oldChars.length
              ? oldChars[oldChars.length - 1 - rightIndex]
              : null;
          final newChar = rightIndex < newChars.length
              ? newChars[newChars.length - 1 - rightIndex]
              : null;
          slots.add(
            _buildSlot(
              oldChar: oldChar,
              newChar: newChar,
              t: t,
              scaler: scaler,
            ),
          );
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: slots,
        );
      },
    );
  }

  Widget _buildSlot({
    required String? oldChar,
    required String? newChar,
    required double t,
    required TextScaler scaler,
  }) {
    if (oldChar == null && newChar != null) {
      return ClipRect(
        child: Align(
          widthFactor: t,
          alignment: AlignmentDirectional.centerStart,
          child: Opacity(
            opacity: t,
            child: FractionalTranslation(
              translation: Offset(0, _direction * (1.0 - t) * 0.45),
              child: Text(newChar, style: widget.style, textScaler: scaler),
            ),
          ),
        ),
      );
    }

    if (oldChar != null && newChar == null) {
      final inv = 1.0 - t;
      return ClipRect(
        child: Align(
          widthFactor: inv,
          alignment: AlignmentDirectional.centerStart,
          child: Opacity(
            opacity: inv,
            child: FractionalTranslation(
              translation: Offset(0, -_direction * t * 0.45),
              child: Text(oldChar, style: widget.style, textScaler: scaler),
            ),
          ),
        ),
      );
    }

    final a = oldChar ?? '';
    final b = newChar ?? '';
    if (a == b) {
      return Text(b, style: widget.style, textScaler: scaler);
    }

    final slideY = _isDigit(a) && _isDigit(b) ? 1.0 : 0.45;
    return ClipRect(
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          // Invisible incoming character establishes exact width and baseline.
          Opacity(
            opacity: 0.0,
            child: Text(b, style: widget.style, textScaler: scaler),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Opacity(
                  opacity: (1.0 - t).clamp(0.0, 1.0),
                  child: FractionalTranslation(
                    translation: Offset(0, -_direction * t * slideY),
                    child: Text(a, style: widget.style, textScaler: scaler),
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Opacity(
                  opacity: t,
                  child: FractionalTranslation(
                    translation: Offset(0, _direction * (1.0 - t) * slideY),
                    child: Text(b, style: widget.style, textScaler: scaler),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

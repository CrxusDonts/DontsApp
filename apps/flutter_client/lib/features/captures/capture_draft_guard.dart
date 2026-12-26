// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../ui/core/ui_core.dart';
import 'capture_dialogs.dart';

/// Check live controller values at dismissal, including fields that do not
/// rebuild the form. Successful submissions still pop with their own result.
class CaptureDraftGuard extends StatefulWidget {
  const CaptureDraftGuard({
    super.key,
    required this.busy,
    required this.changed,
    required this.child,
  });

  final bool busy;
  final bool Function() changed;
  final Widget child;

  @override
  State<CaptureDraftGuard> createState() => _CaptureDraftGuardState();
}

class _CaptureDraftGuardState extends State<CaptureDraftGuard> {
  bool _confirming = false;

  Future<void> _dismiss(bool didPop, Object? result) async {
    if (didPop || widget.busy || _confirming) return;
    _confirming = true;
    try {
      if (widget.changed() && !await showCaptureDiscardDialog(context)) return;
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
    child: widget.child,
  );
}

/// Keep Flutter's native sheet position and scrim in sync with the finger.
/// The default drag pops without consulting PopScope, so the header owns the
/// gesture and requests a guarded dismissal instead.
class CaptureSheetGrabber extends StatefulWidget {
  const CaptureSheetGrabber({super.key, required this.header});
  final Widget header;

  @override
  State<CaptureSheetGrabber> createState() => _CaptureSheetGrabberState();
}

class _CaptureSheetGrabberState extends State<CaptureSheetGrabber> {
  double _distance = 0;
  double _height = 1;
  BottomSheet? _sheet;

  void _start(DragStartDetails details) {
    final sheet = context.findAncestorWidgetOfExactType<BottomSheet>();
    final element = context.findAncestorStateOfType<State<BottomSheet>>();
    final height = element?.context.size?.height;
    if (sheet == null ||
        height == null ||
        height <= 1 ||
        sheet.animationController?.isCompleted != true) {
      return;
    }
    _sheet = sheet;
    _height = height;
    _distance = 0;
    sheet.onDragStart?.call(details);
  }

  void _move(DragUpdateDetails details) {
    if (_sheet == null) return;
    _distance = (_distance + details.delta.dy).clamp(0.0, _height - 1);
    _sheet!.animationController!.value = 1 - _distance / _height;
  }

  Future<void> _finish(DragEndDetails? details) async {
    final sheet = _sheet;
    _sheet = null;
    if (sheet == null || ModalRoute.isCurrentOf(context) != true) return;
    final dismiss =
        details != null &&
        (_distance > 64 || (details.primaryVelocity ?? 0) > 500);
    final controller = sheet.animationController!;
    sheet.onDragEnd?.call(details ?? DragEndDetails(), isClosing: false);
    final guard = context.findAncestorWidgetOfExactType<CaptureDraftGuard>();
    if (dismiss && guard != null && !guard.busy && !guard.changed()) {
      await Navigator.of(context).maybePop();
      return;
    }
    await controller.forward();
    if (dismiss && mounted && ModalRoute.isCurrentOf(context) == true) {
      await Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onVerticalDragStart: _start,
    onVerticalDragUpdate: _move,
    onVerticalDragEnd: _finish,
    onVerticalDragCancel: () => _finish(null),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [const DaSheetGrabber(), widget.header],
    ),
  );
}

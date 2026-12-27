// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../ui/core/ui_core.dart';
import 'capture_dialogs.dart';

class CaptureDraftGuard extends DaDraftGuard {
  const CaptureDraftGuard({
    super.key,
    required super.busy,
    required super.changed,
    required super.isComposing,
    required super.child,
  }) : super(confirmDiscard: showCaptureDiscardDialog);
}

/// Reserve the save actions above the keyboard and scroll only the form.
/// With an unusually short viewport even the header and actions must scroll.
class CaptureSheetLayout extends StatelessWidget {
  const CaptureSheetLayout({
    super.key,
    required this.header,
    required this.body,
    this.footer,
  });

  final Widget header;
  final Widget body;
  final Widget? footer;

  static double availableHeight(BuildContext context) =>
      (MediaQuery.sizeOf(context).height -
              MediaQuery.viewInsetsOf(context).bottom)
          .clamp(0.0, double.infinity);

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: availableHeight(context) * 0.9),
        child: LayoutBuilder(
          builder: (context, bounds) {
            final pinActions = bounds.maxHeight >= 196;
            final content = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (ModalRoute.of(context) is ModalBottomSheetRoute)
                  CaptureSheetGrabber(header: header)
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: header,
                  ),
                if (pinActions)
                  Flexible(child: SingleChildScrollView(child: body))
                else
                  body,
                ?footer,
              ],
            );
            return pinActions ? content : SingleChildScrollView(child: content);
          },
        ),
      ),
    ),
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

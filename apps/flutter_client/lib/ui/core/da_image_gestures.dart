// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Preserve the tapped image coordinate when zooming into a fitted raster.
class DaImageGestures extends StatefulWidget {
  const DaImageGestures({
    super.key,
    required this.controller,
    required this.child,
    this.fit = 1,
  });
  final TransformationController controller;
  final double fit;
  final Widget child;
  @override
  State<DaImageGestures> createState() => _DaImageGesturesState();
}

class _DaImageGesturesState extends State<DaImageGestures> {
  Offset _point = Offset.zero;
  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onDoubleTapDown: (details) => _point = details.localPosition,
    onDoubleTap: () {
      final controller = widget.controller;
      final fit = widget.fit;
      final current = fit * controller.value.getMaxScaleOnAxis();
      if (current > 0.95 && current > fit * 1.15) {
        controller.value = Matrix4.identity();
        return;
      }
      final target = fit < .65 ? 1.0 : (fit * 2).clamp(1.75, 2.2);
      final scale = target / fit;
      final origin = controller.toScene(_point);
      controller.value = Matrix4.identity()
        ..translateByDouble(
          _point.dx - origin.dx * scale,
          _point.dy - origin.dy * scale,
          0,
          1,
        )
        ..scaleByDouble(scale, scale, scale, 1);
    },
    child: widget.child,
  );
}

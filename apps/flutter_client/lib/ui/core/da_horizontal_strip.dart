import 'package:flutter/widgets.dart';

/// Fade only edges with more content. Keep the ends clear at rest so that
/// short lists and the final item never look disabled.
class DaHorizontalStrip extends StatefulWidget {
  const DaHorizontalStrip({super.key, required this.child});
  final Widget child;

  @override
  State<DaHorizontalStrip> createState() => _DaHorizontalStripState();
}

class _DaHorizontalStripState extends State<DaHorizontalStrip> {
  (bool, bool) edges = (false, false);

  bool _update(ScrollMetrics metrics) {
    if (metrics.axis != Axis.horizontal) return false;
    final before = metrics.extentBefore > 0;
    final after = metrics.extentAfter > 0;
    final next = metrics.axisDirection == AxisDirection.left
        ? (after, before)
        : (before, after);
    if (next != edges) setState(() => edges = next);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    const solid = Color(0xffffffff);
    const clear = Color(0x00ffffff);
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (event) => _update(event.metrics),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (event) => _update(event.metrics),
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) {
            final fade = (30 / rect.width).clamp(0.0, 0.5);
            return LinearGradient(
              stops: [0, fade, 1 - fade, 1],
              colors: [
                edges.$1 ? clear : solid,
                solid,
                solid,
                edges.$2 ? clear : solid,
              ],
            ).createShader(rect);
          },
          child: widget.child,
        ),
      ),
    );
  }
}

import 'package:flutter/widgets.dart';

import 'da_scroll_edges.dart';

/// Fade only edges with more content. Keep the ends clear at rest so that
/// short lists and the final item never look disabled.
class DaHorizontalStrip extends StatelessWidget {
  const DaHorizontalStrip({super.key, required this.child});
  final Widget child;

  /// The visible slot is often narrower than the window (resizable panes,
  /// changing action buttons). Selected items can recheck their visibility.
  static double? widthOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_StripViewport>()?.width;

  @override
  Widget build(BuildContext context) {
    return DaScrollFade(
      axis: Axis.horizontal,
      child: LayoutBuilder(
        builder: (context, constraints) =>
            _StripViewport(width: constraints.maxWidth, child: child),
      ),
    );
  }
}

class _StripViewport extends InheritedWidget {
  const _StripViewport({required this.width, required super.child});

  final double width;

  @override
  bool updateShouldNotify(_StripViewport oldWidget) => width != oldWidget.width;
}

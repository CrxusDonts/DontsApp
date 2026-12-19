import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Proportional column sizing that fills wide table containers cleanly while
/// preserving comfortable column widths for horizontal scrolling on narrow views.
class DaProportionalTableColumnWidth extends TableColumnWidth {
  const DaProportionalTableColumnWidth({
    this.minColumnWidth = 48.0,
    this.minReadableWidth = 136.0,
    this.maxHeaderNoWrapWidth = 160.0,
  });

  final double minColumnWidth;
  final double minReadableWidth;
  final double maxHeaderNoWrapWidth;

  ({double min, double max}) _measure(Iterable<RenderBox> cells) {
    var naturalMin = 0.0;
    var naturalMax = 0.0;
    var headerMax = 0.0;
    var hasCells = false;

    for (final cell in cells) {
      final rawMin = cell.getMinIntrinsicWidth(double.infinity);
      final rawMax = cell.getMaxIntrinsicWidth(double.infinity);
      final safeMin = rawMin.isFinite && rawMin > 0 ? rawMin : 0.0;
      final safeMax = rawMax.isFinite && rawMax > 0 ? rawMax : 0.0;
      if (!hasCells) {
        headerMax = safeMax;
        hasCells = true;
      }
      naturalMin = math.max(naturalMin, safeMin);
      naturalMax = math.max(naturalMax, safeMax);
    }

    if (!hasCells) {
      return (min: minColumnWidth, max: minColumnWidth);
    }

    final maxW = math.max(naturalMax, math.max(naturalMin, minColumnWidth));
    final comfortableMin = math.max(
      naturalMin,
      math.max(
        math.min(headerMax, maxHeaderNoWrapWidth),
        math.min(naturalMax, minReadableWidth),
      ),
    );
    final minW = math.min(maxW, math.max(comfortableMin, minColumnWidth));
    return (min: minW, max: maxW);
  }

  @override
  double minIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) =>
      _measure(cells).min;

  @override
  double maxIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) =>
      _measure(cells).max;

  @override
  double? flex(Iterable<RenderBox> cells) => math.max(_measure(cells).max, 1.0);
}

/// Constrains a child table inside an unbounded horizontal scroll viewport to
/// at least [minWidth], growing to the table's minimum intrinsic width when wider.
class DaResponsiveTableBox extends SingleChildRenderObjectWidget {
  const DaResponsiveTableBox({
    super.key,
    required this.minWidth,
    required Widget super.child,
  });

  final double minWidth;

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _RenderResponsiveTableBox(minWidth);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderProxyBox renderObject,
  ) {
    if (renderObject is _RenderResponsiveTableBox) {
      renderObject.minWidth = minWidth;
    }
  }
}

class _RenderResponsiveTableBox extends RenderProxyBox {
  _RenderResponsiveTableBox(this._minWidth);

  double _minWidth;

  double get minWidth => _minWidth;

  set minWidth(double value) {
    if (_minWidth == value) return;
    _minWidth = value;
    markNeedsLayout();
  }

  BoxConstraints _resolvedConstraints(BoxConstraints constraints) {
    final target = child;
    if (target == null || !_minWidth.isFinite || _minWidth <= 0) {
      return constraints;
    }
    final rawMin = target.getMinIntrinsicWidth(double.infinity);
    final minIntrinsic = rawMin.isFinite && rawMin > 0 ? rawMin : 0.0;
    final targetWidth = math.max(_minWidth, minIntrinsic);
    return BoxConstraints(
      minWidth: targetWidth,
      maxWidth: targetWidth,
      minHeight: constraints.minHeight,
      maxHeight: constraints.maxHeight,
    ).enforce(constraints);
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    final childWidth = super.computeMinIntrinsicWidth(height);
    if (!_minWidth.isFinite || _minWidth <= 0) return childWidth;
    return math.max(_minWidth, childWidth);
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    final childWidth = super.computeMaxIntrinsicWidth(height);
    if (!_minWidth.isFinite || _minWidth <= 0) return childWidth;
    return math.max(_minWidth, childWidth);
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    final effectiveWidth = width.isFinite && _minWidth.isFinite && _minWidth > 0
        ? math.max(width, _minWidth)
        : width;
    return super.computeMinIntrinsicHeight(effectiveWidth);
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    final effectiveWidth = width.isFinite && _minWidth.isFinite && _minWidth > 0
        ? math.max(width, _minWidth)
        : width;
    return super.computeMaxIntrinsicHeight(effectiveWidth);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final target = child;
    if (target == null) return constraints.smallest;
    return target.getDryLayout(_resolvedConstraints(constraints));
  }

  @override
  void performLayout() {
    final target = child;
    if (target == null) {
      size = constraints.smallest;
      return;
    }
    target.layout(_resolvedConstraints(constraints), parentUsesSize: true);
    size = target.size;
  }
}

/// Horizontal scroll wrapper that stretches tables to fill the viewport width
/// while allowing horizontal overflow scrolling when columns require more space.
class DaScrollableTable extends StatelessWidget {
  const DaScrollableTable({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final hasWidth = constraints.hasBoundedWidth && constraints.maxWidth > 0;
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: hasWidth
            ? DaResponsiveTableBox(minWidth: constraints.maxWidth, child: child)
            : child,
      );
    },
  );
}

import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'da_motion_tokens.dart';
import 'da_spring.dart';

class _DaReflowParentData extends ContainerBoxParentData<RenderBox> {
  Key? itemKey;
  Offset targetOffset = Offset.zero;
  Offset startDelta = Offset.zero;
  Offset visualOffset = Offset.zero;
}

mixin _DaReflowRenderMixin
    on
        RenderBox,
        ContainerRenderObjectMixin<RenderBox, _DaReflowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _DaReflowParentData> {
  List<Key?> _keys = const <Key?>[];
  bool _reduced = false;
  final Map<Key, Offset> _lastVisualOffsets = <Key, Offset>{};
  double _factor = 0.0;
  bool _inLayout = false;

  void configureReflow({required List<Key?> keys, required bool reduced}) {
    var changed = false;
    if (!identical(_keys, keys)) {
      _keys = keys;
      changed = true;
    }
    if (_reduced != reduced) {
      _reduced = reduced;
      if (_reduced) {
        onResetReflow();
      }
      changed = true;
    }
    if (changed) markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _DaReflowParentData) {
      child.parentData = _DaReflowParentData();
    }
  }

  double get reflowFactor => _reduced ? 0.0 : _factor;

  void setReflowFactor(double value) {
    if (_inLayout) return;
    if ((_factor - value).abs() < 1e-6 && value != 0.0) return;
    _factor = value;
    var child = firstChild;
    while (child != null) {
      final pd = child.parentData! as _DaReflowParentData;
      pd.visualOffset = pd.targetOffset + pd.startDelta * _factor;
      pd.offset = pd.visualOffset;
      if (value == 0.0) {
        pd.startDelta = Offset.zero;
      }
      if (pd.itemKey case final key?) {
        _lastVisualOffsets[key] = pd.visualOffset;
      }
      child = childAfter(child);
    }
    markNeedsPaint();
  }

  void finalizeReflowLayout() {
    final activeKeys = <Key>{};
    var anyMoved = false;
    var i = 0;
    var child = firstChild;
    while (child != null) {
      final pd = child.parentData! as _DaReflowParentData;
      final key = i < _keys.length ? _keys[i] : null;
      pd.itemKey = key;
      if (key != null) {
        activeKeys.add(key);
        final previous = _lastVisualOffsets[key];
        if (!_reduced &&
            previous != null &&
            (previous - pd.targetOffset).distance > 0.5) {
          pd.startDelta = previous - pd.targetOffset;
          anyMoved = true;
        } else {
          pd.startDelta = Offset.zero;
        }
      } else {
        pd.startDelta = Offset.zero;
      }
      child = childAfter(child);
      i++;
    }
    _lastVisualOffsets.removeWhere((k, _) => !activeKeys.contains(k));

    if (anyMoved && !_reduced) {
      _factor = 1.0;
      onStartReflow();
    } else {
      _factor = 0.0;
      onResetReflow();
    }

    child = firstChild;
    while (child != null) {
      final pd = child.parentData! as _DaReflowParentData;
      pd.visualOffset = pd.targetOffset + pd.startDelta * _factor;
      pd.offset = pd.visualOffset;
      if (pd.itemKey case final key?) {
        _lastVisualOffsets[key] = pd.visualOffset;
      }
      child = childAfter(child);
    }
  }

  void onStartReflow();
  void onResetReflow();

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return defaultHitTestChildren(result, position: position);
  }
}

/// Vertical column that smoothly FLIP-animates keyed children across reorder,
/// insertion, and removal using [DaMotion.springFluid].
class DaReflowColumn extends MultiChildRenderObjectWidget {
  const DaReflowColumn({
    super.key,
    super.children,
    this.spacing = 0.0,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
    this.mainAxisSize = MainAxisSize.min,
  });

  final double spacing;
  final CrossAxisAlignment crossAxisAlignment;
  final MainAxisSize mainAxisSize;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderDaReflowColumn(spacing, crossAxisAlignment, mainAxisSize)
      ..configureReflow(
        keys: children.map((w) => w.key).toList(growable: false),
        reduced: DaMotion.isReduced(context),
      );
  }

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderDaReflowColumn)
      ..spacing = spacing
      ..crossAxisAlignment = crossAxisAlignment
      ..mainAxisSize = mainAxisSize
      ..configureReflow(
        keys: children.map((w) => w.key).toList(growable: false),
        reduced: DaMotion.isReduced(context),
      );
  }
}

class _RenderDaReflowColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _DaReflowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _DaReflowParentData>,
        _DaReflowRenderMixin {
  _RenderDaReflowColumn(
    this._spacing,
    this._crossAxisAlignment,
    this._mainAxisSize,
  );

  double _spacing;
  CrossAxisAlignment _crossAxisAlignment;
  MainAxisSize _mainAxisSize;

  Ticker? _ticker;
  Simulation? _simulation;

  set spacing(double value) {
    if (_spacing == value) return;
    _spacing = value;
    markNeedsLayout();
  }

  set crossAxisAlignment(CrossAxisAlignment value) {
    if (_crossAxisAlignment == value) return;
    _crossAxisAlignment = value;
    markNeedsLayout();
  }

  set mainAxisSize(MainAxisSize value) {
    if (_mainAxisSize == value) return;
    _mainAxisSize = value;
    markNeedsLayout();
  }

  @override
  void onStartReflow() {
    _ticker?.stop(canceled: true);
    _simulation = SpringSimulation(
      DaMotion.springFluid,
      1.0,
      0.0,
      0.0,
      tolerance: kDaSpringTolerance,
    );
    _ticker ??= Ticker(_handleTick);
    _ticker!.start();
  }

  @override
  void onResetReflow() {
    _ticker?.stop(canceled: true);
    _simulation = null;
    _factor = 0.0;
  }

  void _handleTick(Duration elapsed) {
    final sim = _simulation;
    if (sim == null) {
      _ticker?.stop();
      return;
    }
    final t = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (t >= 1.0 || sim.isDone(t)) {
      _ticker?.stop();
      _simulation = null;
      setReflowFactor(0.0);
      return;
    }
    setReflowFactor(sim.x(t));
  }

  @override
  void detach() {
    _ticker?.dispose();
    _ticker = null;
    _simulation = null;
    super.detach();
  }

  @override
  void performLayout() {
    _inLayout = true;
    try {
      final hasBoundedW = constraints.hasBoundedWidth;
      final maxW = hasBoundedW ? constraints.maxWidth : double.infinity;
      final stretch =
          _crossAxisAlignment == CrossAxisAlignment.stretch && hasBoundedW;
      final childConstraints = stretch
          ? BoxConstraints.tightFor(width: maxW)
          : BoxConstraints(maxWidth: maxW);

      var totalHeight = 0.0;
      var maxWidth = 0.0;
      var child = firstChild;
      var count = 0;
      while (child != null) {
        child.layout(childConstraints, parentUsesSize: true);
        if (count > 0) totalHeight += _spacing;
        totalHeight += child.size.height;
        maxWidth = math.max(maxWidth, child.size.width);
        count++;
        child = childAfter(child);
      }

      final width = constraints.constrainWidth(stretch ? maxW : maxWidth);
      final desiredHeight =
          _mainAxisSize == MainAxisSize.max && constraints.hasBoundedHeight
          ? constraints.maxHeight
          : totalHeight;
      final height = constraints.constrainHeight(desiredHeight);

      var y = 0.0;
      child = firstChild;
      var index = 0;
      while (child != null) {
        if (index > 0) y += _spacing;
        final dx = switch (_crossAxisAlignment) {
          CrossAxisAlignment.end => width - child.size.width,
          CrossAxisAlignment.center => (width - child.size.width) / 2,
          _ => 0.0,
        };
        (child.parentData! as _DaReflowParentData).targetOffset = Offset(dx, y);
        y += child.size.height;
        index++;
        child = childAfter(child);
      }

      size = Size(width, height);
      finalizeReflowLayout();
    } finally {
      _inLayout = false;
    }
  }
}

/// Grid / masonry container that smoothly FLIP-animates keyed children across
/// filtering and pinning. A different viewport or column count takes effect
/// immediately so cells never use new widths with old column positions.
class DaReflowGrid extends StatefulWidget {
  const DaReflowGrid({
    super.key,
    required this.children,
    this.crossAxisCount = 2,
    this.mainAxisSpacing = 12.0,
    this.crossAxisSpacing = 12.0,
    this.masonry = false,
  }) : assert(crossAxisCount >= 1);

  final List<Widget> children;
  final int crossAxisCount;
  final double mainAxisSpacing;
  final double crossAxisSpacing;
  final bool masonry;

  @override
  State<DaReflowGrid> createState() => _DaReflowGridState();
}

class _DaReflowGridState extends State<DaReflowGrid>
    with SingleTickerProviderStateMixin {
  late final DaSpringController _spring = DaSpringController(
    vsync: this,
    value: 0.0,
  );

  void _startReflow() {
    final reduced = DaMotion.isReduced(context);
    _spring.jumpTo(1.0);
    _spring.animateToSpring(
      0.0,
      spring: DaMotion.springFluid,
      reduced: reduced,
    );
  }

  void _resetReflow() {
    if (_spring.isAnimating || _spring.value != 0.0) {
      _spring.jumpTo(0.0);
    }
  }

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _DaReflowGridRenderWidget(
      keys: widget.children.map((w) => w.key).toList(growable: false),
      reduced: DaMotion.isReduced(context),
      crossAxisCount: widget.crossAxisCount,
      mainAxisSpacing: widget.mainAxisSpacing,
      crossAxisSpacing: widget.crossAxisSpacing,
      masonry: widget.masonry,
      animation: _spring,
      onStartReflow: _startReflow,
      onResetReflow: _resetReflow,
      children: widget.children,
    );
  }
}

class _DaReflowGridRenderWidget extends MultiChildRenderObjectWidget {
  const _DaReflowGridRenderWidget({
    required this.keys,
    required this.reduced,
    required this.crossAxisCount,
    required this.mainAxisSpacing,
    required this.crossAxisSpacing,
    required this.masonry,
    required this.animation,
    required this.onStartReflow,
    required this.onResetReflow,
    required super.children,
  });

  final List<Key?> keys;
  final bool reduced;
  final int crossAxisCount;
  final double mainAxisSpacing;
  final double crossAxisSpacing;
  final bool masonry;
  final Animation<double> animation;
  final VoidCallback onStartReflow;
  final VoidCallback onResetReflow;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderDaReflowGrid(
      crossAxisCount,
      mainAxisSpacing,
      crossAxisSpacing,
      masonry,
      animation,
      onStartReflow,
      onResetReflow,
    )..configureReflow(keys: keys, reduced: reduced);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderDaReflowGrid renderObject,
  ) {
    renderObject
      ..crossAxisCount = crossAxisCount
      ..mainAxisSpacing = mainAxisSpacing
      ..crossAxisSpacing = crossAxisSpacing
      ..masonry = masonry
      ..animation = animation
      ..onStartReflowCallback = onStartReflow
      ..onResetReflowCallback = onResetReflow
      ..configureReflow(keys: keys, reduced: reduced);
  }
}

class _RenderDaReflowGrid extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _DaReflowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _DaReflowParentData>,
        _DaReflowRenderMixin {
  _RenderDaReflowGrid(
    this._crossAxisCount,
    this._mainAxisSpacing,
    this._crossAxisSpacing,
    this._masonry,
    this._animation,
    this._onStartReflowCallback,
    this._onResetReflowCallback,
  );

  (double, int)? _gridGeometry;
  int _crossAxisCount;
  double _mainAxisSpacing;
  double _crossAxisSpacing;
  bool _masonry;
  Animation<double> _animation;
  VoidCallback _onStartReflowCallback;
  VoidCallback _onResetReflowCallback;

  set crossAxisCount(int value) {
    if (_crossAxisCount == value) return;
    _crossAxisCount = value;
    markNeedsLayout();
  }

  set mainAxisSpacing(double value) {
    if (_mainAxisSpacing == value) return;
    _mainAxisSpacing = value;
    markNeedsLayout();
  }

  set crossAxisSpacing(double value) {
    if (_crossAxisSpacing == value) return;
    _crossAxisSpacing = value;
    markNeedsLayout();
  }

  set masonry(bool value) {
    if (_masonry == value) return;
    _masonry = value;
    markNeedsLayout();
  }

  set animation(Animation<double> value) {
    if (_animation == value) return;
    if (attached) _animation.removeListener(_onTick);
    _animation = value;
    if (attached) _animation.addListener(_onTick);
  }

  set onStartReflowCallback(VoidCallback value) =>
      _onStartReflowCallback = value;

  set onResetReflowCallback(VoidCallback value) =>
      _onResetReflowCallback = value;

  void _onTick() => setReflowFactor(_animation.value);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _animation.addListener(_onTick);
  }

  @override
  void detach() {
    _animation.removeListener(_onTick);
    super.detach();
  }

  @override
  void onStartReflow() => _onStartReflowCallback();

  @override
  void onResetReflow() => _onResetReflowCallback();

  @override
  void performLayout() {
    _inLayout = true;
    try {
      final cols = math.max(1, _crossAxisCount);
      final maxW = constraints.hasBoundedWidth ? constraints.maxWidth : 400.0;
      final geometry = (maxW, cols);
      if (geometry != _gridGeometry) {
        _lastVisualOffsets.clear();
        _gridGeometry = geometry;
      }
      final totalGap = _crossAxisSpacing * math.max(0, cols - 1);
      final cellW = math.max(0.0, (maxW - totalGap) / cols);
      final childConstraints = BoxConstraints(minWidth: cellW, maxWidth: cellW);

      final items = <RenderBox>[];
      var child = firstChild;
      while (child != null) {
        child.layout(childConstraints, parentUsesSize: true);
        items.add(child);
        child = childAfter(child);
      }

      var totalHeight = 0.0;
      if (_masonry) {
        final colHeights = List<double>.filled(cols, 0.0);
        for (final item in items) {
          var targetCol = 0;
          for (var c = 1; c < cols; c++) {
            if (colHeights[c] < colHeights[targetCol]) {
              targetCol = c;
            }
          }
          final y = colHeights[targetCol] == 0.0
              ? 0.0
              : colHeights[targetCol] + _mainAxisSpacing;
          final x = targetCol * (cellW + _crossAxisSpacing);
          (item.parentData! as _DaReflowParentData).targetOffset = Offset(x, y);
          colHeights[targetCol] = y + item.size.height;
        }
        for (final h in colHeights) {
          totalHeight = math.max(totalHeight, h);
        }
      } else {
        var y = 0.0;
        for (var i = 0; i < items.length; i += cols) {
          final end = math.min(i + cols, items.length);
          var rowHeight = 0.0;
          for (var j = i; j < end; j++) {
            rowHeight = math.max(rowHeight, items[j].size.height);
          }
          for (var j = i; j < end; j++) {
            final col = j - i;
            final x = col * (cellW + _crossAxisSpacing);
            (items[j].parentData! as _DaReflowParentData).targetOffset = Offset(
              x,
              y,
            );
          }
          y += rowHeight + (end < items.length ? _mainAxisSpacing : 0.0);
        }
        totalHeight = y;
      }

      size = Size(
        constraints.constrainWidth(maxW),
        constraints.constrainHeight(totalHeight),
      );
      finalizeReflowLayout();
    } finally {
      _inLayout = false;
    }
  }
}

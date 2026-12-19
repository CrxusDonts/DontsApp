import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'da_motion_tokens.dart';
import 'da_spring.dart';

/// Synchronously measures peer items along [axis] (`horizontal` or `vertical`)
/// and glides a single [thumb] indicator smoothly across selections via
/// [SpringSimulation] ([DaMotion.springSnappy]), with optional live gesture
/// [dragOffset] tracking and zero post-frame measurement jump.
class DaSlidingTrack extends StatefulWidget {
  const DaSlidingTrack({
    super.key,
    required this.selectedIndex,
    required this.thumb,
    required this.children,
    this.axis = Axis.horizontal,
    this.expand = false,
    this.spacing = 0.0,
    this.dragOffset = 0.0,
    this.spring = DaMotion.springSnappy,
    this.duration = DaMotion.snappyDuration,
    this.curve = DaMotion.snappyCurve,
    this.thumbHeight,
    this.thumbHorizontalInset = 0.0,
  });

  final int selectedIndex;
  final Widget thumb;
  final List<Widget> children;
  final Axis axis;
  final bool expand;
  final double spacing;
  final double dragOffset;
  final SpringDescription spring;
  final Duration duration;
  final Curve curve;
  final double? thumbHeight;
  final double thumbHorizontalInset;

  @override
  State<DaSlidingTrack> createState() => _DaSlidingTrackState();
}

class _DaSlidingTrackState extends State<DaSlidingTrack>
    with SingleTickerProviderStateMixin {
  late final DaSpringController _spring = DaSpringController(
    vsync: this,
    value: 1.0,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (DaMotion.isReduced(context)) {
      _spring.jumpTo(1.0);
    }
  }

  @override
  void didUpdateWidget(DaSlidingTrack oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed = oldWidget.selectedIndex != widget.selectedIndex;
    final bothValid =
        oldWidget.selectedIndex >= 0 &&
        oldWidget.selectedIndex < oldWidget.children.length &&
        widget.selectedIndex >= 0 &&
        widget.selectedIndex < widget.children.length;
    if (changed) {
      if (bothValid && !DaMotion.isReduced(context)) {
        _spring.jumpTo(0.0);
        _spring.animateToSpring(1.0, spring: widget.spring);
      } else {
        _spring.jumpTo(1.0);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
    return _DaSlidingTrackRenderWidget(
      selectedIndex: widget.selectedIndex,
      axis: widget.axis,
      expand: widget.expand,
      spacing: widget.spacing,
      dragOffset: widget.dragOffset,
      animation: _spring,
      textDirection: textDirection,
      thumbHeight: widget.thumbHeight,
      thumbHorizontalInset: widget.thumbHorizontalInset,
      children: <Widget>[widget.thumb, ...widget.children],
    );
  }

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }
}

class _DaSlidingTrackParentData extends ContainerBoxParentData<RenderBox> {}

class _DaSlidingTrackRenderWidget extends MultiChildRenderObjectWidget {
  const _DaSlidingTrackRenderWidget({
    required this.selectedIndex,
    required this.axis,
    required this.expand,
    required this.spacing,
    required this.dragOffset,
    required this.animation,
    required this.textDirection,
    required this.thumbHeight,
    required this.thumbHorizontalInset,
    required super.children,
  });

  final int selectedIndex;
  final Axis axis;
  final bool expand;
  final double spacing;
  final double dragOffset;
  final Animation<double> animation;
  final TextDirection textDirection;
  final double? thumbHeight;
  final double thumbHorizontalInset;

  @override
  _RenderDaSlidingTrack createRenderObject(BuildContext context) =>
      _RenderDaSlidingTrack(
        selectedIndex,
        axis,
        expand,
        spacing,
        dragOffset,
        animation,
        textDirection,
        thumbHeight,
        thumbHorizontalInset,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderDaSlidingTrack renderObject,
  ) {
    renderObject
      ..selectedIndex = selectedIndex
      ..axis = axis
      ..expand = expand
      ..spacing = spacing
      ..dragOffset = dragOffset
      ..animation = animation
      ..textDirection = textDirection
      ..thumbHeight = thumbHeight
      ..thumbHorizontalInset = thumbHorizontalInset;
  }
}

class _RenderDaSlidingTrack extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _DaSlidingTrackParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _DaSlidingTrackParentData> {
  _RenderDaSlidingTrack(
    this._selectedIndex,
    this._axis,
    this._expand,
    this._spacing,
    this._dragOffset,
    this._animation,
    this._textDirection,
    this._thumbHeight,
    this._thumbHorizontalInset,
  );

  int _selectedIndex;
  Axis _axis;
  bool _expand;
  double _spacing;
  double _dragOffset;
  Animation<double> _animation;
  TextDirection _textDirection;
  double? _thumbHeight;
  double _thumbHorizontalInset;

  Rect? _currentThumbRect;
  Rect? _fromRect;

  set selectedIndex(int value) {
    if (_selectedIndex == value) return;
    final previous = _selectedIndex;
    _selectedIndex = value;
    if (previous >= 0 && value >= 0 && _currentThumbRect != null) {
      _fromRect = _currentThumbRect;
    } else {
      _fromRect = null;
    }
    markNeedsLayout();
  }

  set axis(Axis value) {
    if (_axis == value) return;
    _axis = value;
    _fromRect = null;
    markNeedsLayout();
  }

  set expand(bool value) {
    if (_expand == value) return;
    _expand = value;
    markNeedsLayout();
  }

  set spacing(double value) {
    if (_spacing == value) return;
    _spacing = value;
    markNeedsLayout();
  }

  set dragOffset(double value) {
    if (_dragOffset == value) return;
    _dragOffset = value;
    markNeedsLayout();
  }

  set animation(Animation<double> value) {
    if (_animation == value) return;
    if (attached) _animation.removeListener(_onAnimationTick);
    _animation = value;
    if (attached) _animation.addListener(_onAnimationTick);
    markNeedsLayout();
  }

  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  set thumbHeight(double? value) {
    if (_thumbHeight == value) return;
    _thumbHeight = value;
    markNeedsLayout();
  }

  set thumbHorizontalInset(double value) {
    if (_thumbHorizontalInset == value) return;
    _thumbHorizontalInset = value;
    markNeedsLayout();
  }

  void _onAnimationTick() => markNeedsLayout();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _animation.addListener(_onAnimationTick);
  }

  @override
  void detach() {
    _animation.removeListener(_onAnimationTick);
    super.detach();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _DaSlidingTrackParentData) {
      child.parentData = _DaSlidingTrackParentData();
    }
  }

  bool get _isHorizontal => _axis == Axis.horizontal;
  double _mainOf(Size s) => _isHorizontal ? s.width : s.height;
  double _crossOf(Size s) => _isHorizontal ? s.height : s.width;
  Size _makeSize(double main, double cross) =>
      _isHorizontal ? Size(main, cross) : Size(cross, main);
  Offset _makeOffset(double main, double cross) =>
      _isHorizontal ? Offset(main, cross) : Offset(cross, main);

  BoxConstraints _makeConstraints({
    required double minMain,
    required double maxMain,
    required double minCross,
    required double maxCross,
  }) => _isHorizontal
      ? BoxConstraints(
          minWidth: minMain,
          maxWidth: maxMain,
          minHeight: minCross,
          maxHeight: maxCross,
        )
      : BoxConstraints(
          minWidth: minCross,
          maxWidth: maxCross,
          minHeight: minMain,
          maxHeight: maxMain,
        );

  List<RenderBox> _items() {
    final result = <RenderBox>[];
    var child = firstChild;
    if (child == null) return result;
    child = childAfter(child);
    while (child != null) {
      result.add(child);
      child = childAfter(child);
    }
    return result;
  }

  Rect _resolveThumbRect(Rect itemRect) {
    if (_isHorizontal && _thumbHeight != null) {
      final height = _thumbHeight!.clamp(0.0, itemRect.height);
      final inset = _thumbHorizontalInset.clamp(0.0, itemRect.width / 2);
      return Rect.fromLTWH(
        itemRect.left + inset,
        itemRect.bottom - height,
        math.max(0.0, itemRect.width - inset * 2),
        height,
      );
    }
    return itemRect;
  }

  double _intrinsicAxis(
    double crossHint, {
    required bool isMain,
    required bool isMax,
  }) {
    final items = _items();
    if (items.isEmpty) return 0;
    final horizontalMeasure = isMain == _isHorizontal;
    double measure(RenderBox b) => horizontalMeasure
        ? (isMax
              ? b.getMaxIntrinsicWidth(crossHint)
              : b.getMinIntrinsicWidth(crossHint))
        : (isMax
              ? b.getMaxIntrinsicHeight(crossHint)
              : b.getMinIntrinsicHeight(crossHint));

    if (!isMain) {
      return items.fold(0.0, (m, item) => math.max(m, measure(item)));
    }
    final gap = _spacing * math.max(0, items.length - 1);
    if (_expand) {
      final maxM = items.fold(0.0, (m, item) => math.max(m, measure(item)));
      return maxM * items.length + gap;
    }
    return items.fold(gap, (sum, item) => sum + measure(item));
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _intrinsicAxis(height, isMain: _isHorizontal, isMax: false);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _intrinsicAxis(height, isMain: _isHorizontal, isMax: true);

  @override
  double computeMinIntrinsicHeight(double width) =>
      _intrinsicAxis(width, isMain: !_isHorizontal, isMax: false);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _intrinsicAxis(width, isMain: !_isHorizontal, isMax: true);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    var child = firstChild;
    if (child == null) return null;
    child = childAfter(child);
    double? result;
    while (child != null) {
      final value = child.getDistanceToActualBaseline(baseline);
      if (value != null) {
        final offset = (child.parentData! as _DaSlidingTrackParentData).offset;
        final candidate = value + offset.dy;
        result = result == null ? candidate : math.min(result, candidate);
      }
      child = childAfter(child);
    }
    return result;
  }

  @override
  void performLayout() {
    final thumb = firstChild;
    if (thumb == null) {
      size = constraints.smallest;
      return;
    }
    final items = _items();
    if (items.isEmpty) {
      thumb.layout(BoxConstraints.tight(Size.zero));
      (thumb.parentData! as _DaSlidingTrackParentData).offset = Offset.zero;
      _currentThumbRect = null;
      _fromRect = null;
      size = constraints.smallest;
      return;
    }

    final totalGap = _spacing * math.max(0, items.length - 1);
    final hasBoundedMain = _isHorizontal
        ? constraints.hasBoundedWidth
        : constraints.hasBoundedHeight;
    final boundMaxMain = _isHorizontal
        ? constraints.maxWidth
        : constraints.maxHeight;
    final minCross = _isHorizontal
        ? constraints.minHeight
        : constraints.minWidth;
    final maxCross = _isHorizontal
        ? constraints.maxHeight
        : constraints.maxWidth;

    double finalMain;
    double contentCross = minCross;

    if (_expand && hasBoundedMain) {
      final avail = math.max(0.0, boundMaxMain - totalGap);
      final itemMain = avail / items.length;
      final c = _makeConstraints(
        minMain: itemMain,
        maxMain: itemMain,
        minCross: minCross,
        maxCross: maxCross,
      );
      for (final item in items) {
        item.layout(c, parentUsesSize: true);
        contentCross = math.max(contentCross, _crossOf(item.size));
      }
      finalMain = _isHorizontal
          ? constraints.constrainWidth(boundMaxMain)
          : constraints.constrainHeight(boundMaxMain);
    } else {
      final itemMaxM = hasBoundedMain
          ? math.max(0.0, boundMaxMain - totalGap)
          : double.infinity;
      final loose = _makeConstraints(
        minMain: 0,
        maxMain: itemMaxM,
        minCross: minCross,
        maxCross: maxCross,
      );
      var sumMain = 0.0;
      for (final item in items) {
        item.layout(loose, parentUsesSize: true);
        sumMain += _mainOf(item.size);
      }
      if (hasBoundedMain && sumMain + totalGap > boundMaxMain) {
        final avail = math.max(0.0, boundMaxMain - totalGap);
        final scale = sumMain > 0 ? avail / sumMain : 0.0;
        sumMain = 0.0;
        for (final item in items) {
          final maxM = (_mainOf(item.size) * scale).clamp(0.0, avail);
          item.layout(
            _makeConstraints(
              minMain: 0,
              maxMain: maxM,
              minCross: minCross,
              maxCross: maxCross,
            ),
            parentUsesSize: true,
          );
          sumMain += _mainOf(item.size);
        }
      }
      for (final item in items) {
        contentCross = math.max(contentCross, _crossOf(item.size));
      }
      finalMain = _isHorizontal
          ? constraints.constrainWidth(sumMain + totalGap)
          : constraints.constrainHeight(sumMain + totalGap);
    }

    contentCross = _isHorizontal
        ? constraints.constrainHeight(contentCross)
        : constraints.constrainWidth(contentCross);
    for (final item in items) {
      if ((_crossOf(item.size) - contentCross).abs() > 0.01) {
        item.layout(
          BoxConstraints.tight(_makeSize(_mainOf(item.size), contentCross)),
          parentUsesSize: true,
        );
      }
    }

    final itemRects = List<Rect>.filled(items.length, Rect.zero);
    final isRtl = _isHorizontal && _textDirection == TextDirection.rtl;
    var cursor = isRtl ? finalMain : 0.0;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final itemM = _mainOf(item.size);
      final itemC = _crossOf(item.size);
      if (isRtl) cursor -= itemM;
      (item.parentData! as _DaSlidingTrackParentData).offset = _makeOffset(
        cursor,
        (contentCross - itemC) / 2,
      );
      itemRects[i] = _isHorizontal
          ? Rect.fromLTWH(cursor, 0, itemM, contentCross)
          : Rect.fromLTWH(0, cursor, contentCross, itemM);
      cursor += isRtl ? -_spacing : (itemM + _spacing);
    }

    if (_selectedIndex < 0 || _selectedIndex >= items.length) {
      _currentThumbRect = null;
      _fromRect = null;
      thumb.layout(BoxConstraints.tight(Size.zero));
      (thumb.parentData! as _DaSlidingTrackParentData).offset = Offset.zero;
    } else {
      final target = _resolveThumbRect(itemRects[_selectedIndex]);
      Rect resolved;
      if (_fromRect != null && _animation.value != 1.0) {
        resolved = Rect.lerp(_fromRect!, target, _animation.value)!;
      } else {
        resolved = target;
        _fromRect = null;
      }
      if (_dragOffset != 0.0) {
        final maxMainPos = math.max(0.0, finalMain - _mainOf(resolved.size));
        final nextPos = ((_isHorizontal ? resolved.left : resolved.top) +
                _dragOffset)
            .clamp(0.0, maxMainPos);
        resolved = _isHorizontal
            ? Rect.fromLTWH(nextPos, resolved.top, resolved.width, resolved.height)
            : Rect.fromLTWH(resolved.left, nextPos, resolved.width, resolved.height);
      }
      _currentThumbRect = resolved;
      thumb.layout(BoxConstraints.tight(resolved.size));
      (thumb.parentData! as _DaSlidingTrackParentData).offset =
          resolved.topLeft;
    }

    size = _makeSize(finalMain, contentCross);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final thumb = firstChild;
    if (thumb == null) return;
    if (_currentThumbRect != null && !_currentThumbRect!.isEmpty) {
      final thumbData = thumb.parentData! as _DaSlidingTrackParentData;
      context.paintChild(thumb, offset + thumbData.offset);
    }
    var child = childAfter(thumb);
    while (child != null) {
      final childData = child.parentData! as _DaSlidingTrackParentData;
      context.paintChild(child, offset + childData.offset);
      child = childAfter(child);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final thumb = firstChild;
    if (thumb == null) return false;
    var child = lastChild;
    while (child != null && !identical(child, thumb)) {
      final childData = child.parentData! as _DaSlidingTrackParentData;
      final isHit = result.addWithPaintOffset(
        offset: childData.offset,
        position: position,
        hitTest: (BoxHitTestResult result, Offset transformed) =>
            child!.hitTest(result, position: transformed),
      );
      if (isHit) return true;
      child = childBefore(child);
    }
    return false;
  }
}

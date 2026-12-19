import 'dart:math' as math;
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ui/core/ui_core.dart';

/// Animated Native activity curve with:
/// - `springFluid` draw-in on mount and range/window switches
/// - `springSnappy` now-marker glide along the cubic spline
/// - `ambientBreath` (2s) soft glow pulse (when [DaMotion.shouldAnimateAmbient])
/// - horizontal scrubbing via [GestureDetector] + [HapticFeedback.selectionClick].
class WorkspaceActivityCurve extends StatefulWidget {
  const WorkspaceActivityCurve({
    super.key,
    required this.tokens,
    required this.compact,
    required this.days,
    required this.scores,
    required this.selectedIndex,
    required this.onSelectIndex,
  });

  final DaTokens tokens;
  final bool compact;
  final List<DateTime> days;
  final List<int> scores;
  final int selectedIndex;
  final ValueChanged<int> onSelectIndex;

  @override
  State<WorkspaceActivityCurve> createState() => _WorkspaceActivityCurveState();
}

class _WorkspaceActivityCurveState extends State<WorkspaceActivityCurve>
    with TickerProviderStateMixin {
  late final DaSpringController _drawSpring = DaSpringController(
    vsync: this,
    value: 0.0,
    lowerBound: 0.0,
    upperBound: 1.0,
  );
  late final DaSpringController _markerSpring = DaSpringController(
    vsync: this,
    value: widget.selectedIndex.toDouble(),
  );
  late final AnimationController _breathController = AnimationController(
    vsync: this,
    duration: DaMotion.ambientBreath,
    value: 0.5,
  );

  bool _initialized = false;
  int? _lastScrubIndex;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = DaMotion.isReduced(context);
    if (!_initialized) {
      _initialized = true;
      _markerSpring.jumpTo(widget.selectedIndex.toDouble());
      if (reduced) {
        _drawSpring.jumpTo(1.0);
      } else {
        _drawSpring.animateToSpring(1.0, spring: DaMotion.springFluid);
      }
    } else if (reduced) {
      _drawSpring.jumpTo(1.0);
      _markerSpring.jumpTo(widget.selectedIndex.toDouble());
    }

    if (DaMotion.shouldAnimateAmbient(context)) {
      if (!_breathController.isAnimating) {
        _breathController.repeat(reverse: true);
      }
    } else if (_breathController.isAnimating) {
      _breathController.stop();
      _breathController.value = 0.5;
    }
  }

  bool _windowChanged(WorkspaceActivityCurve oldWidget) {
    if (oldWidget.days.length != widget.days.length) return true;
    if (widget.days.isEmpty) return false;
    return oldWidget.days.first != widget.days.first ||
        oldWidget.days.last != widget.days.last;
  }

  @override
  void didUpdateWidget(covariant WorkspaceActivityCurve oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reduced = DaMotion.isReduced(context);
    if (_windowChanged(oldWidget)) {
      _lastScrubIndex = null;
      _markerSpring.jumpTo(widget.selectedIndex.toDouble());
      if (reduced) {
        _drawSpring.jumpTo(1.0);
      } else {
        _drawSpring.jumpTo(0.0);
        _drawSpring.animateToSpring(1.0, spring: DaMotion.springFluid);
      }
      return;
    }
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      _markerSpring.animateToSpring(
        widget.selectedIndex.toDouble(),
        spring: DaMotion.springSnappy,
        reduced: reduced,
      );
    }
  }

  void _scrubAt(double localDx, double width) {
    if (width <= 0 || widget.scores.isEmpty) return;
    final count = widget.scores.length;
    final index = ((localDx / width) * count).floor().clamp(0, count - 1);
    if (_lastScrubIndex == index && index == widget.selectedIndex) return;
    if (_lastScrubIndex != index) {
      _lastScrubIndex = index;
      HapticFeedback.selectionClick();
    }
    if (index != widget.selectedIndex) {
      widget.onSelectIndex(index);
    }
  }

  @override
  void dispose() {
    _drawSpring.dispose();
    _markerSpring.dispose();
    _breathController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repaint = Listenable.merge(<Listenable>[
      _drawSpring,
      _markerSpring,
      _breathController,
    ]);
    return ExcludeSemantics(
      child: SizedBox(
        height: widget.compact ? 52 : 56,
        child: LayoutBuilder(
          builder: (context, constraints) => GestureDetector(
            key: const ValueKey('workspace-activity-curve-scrub'),
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (details) {
              _lastScrubIndex = widget.selectedIndex;
              _scrubAt(details.localPosition.dx, constraints.maxWidth);
            },
            onHorizontalDragUpdate: (details) =>
                _scrubAt(details.localPosition.dx, constraints.maxWidth),
            onHorizontalDragEnd: (_) => _lastScrubIndex = null,
            onHorizontalDragCancel: () => _lastScrubIndex = null,
            child: AnimatedBuilder(
              animation: repaint,
              builder: (context, _) => CustomPaint(
                painter: _NativeActivityCurvePainter(
                  tokens: widget.tokens,
                  scores: widget.scores,
                  markerIndex: _markerSpring.value,
                  drawProgress: _drawSpring.value,
                  breathProgress: _breathController.value,
                ),
                size: Size.infinite,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NativeActivityCurvePainter extends CustomPainter {
  const _NativeActivityCurvePainter({
    required this.tokens,
    required this.scores,
    required this.markerIndex,
    required this.drawProgress,
    required this.breathProgress,
  });

  final DaTokens tokens;
  final List<int> scores;
  final double markerIndex;
  final double drawProgress;
  final double breathProgress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || scores.isEmpty) return;
    final count = scores.length;
    final maxScore = math.max(1, scores.fold<int>(0, math.max));
    final baselineY = size.height - 9.0;
    const topY = 12.0;
    final usableHeight = math.max(1.0, baselineY - topY);
    final dark = tokens.brightness == Brightness.dark;
    final drawT = drawProgress.clamp(0.0, 1.0);

    // 1. Hairline baseline with hollow endpoints
    final baselinePaint = Paint()
      ..color = tokens.hairline
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    const endInset = 4.0;
    canvas.drawLine(
      Offset(endInset, baselineY),
      Offset(math.max(endInset, size.width - endInset), baselineY),
      baselinePaint,
    );
    final endpointFill = Paint()..color = tokens.canvas;
    final endpointStroke = Paint()
      ..color = tokens.hairline
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    for (final x in <double>[endInset, size.width - endInset]) {
      final center = Offset(x, baselineY);
      canvas.drawCircle(center, 3.5, endpointFill);
      canvas.drawCircle(center, 3.5, endpointStroke);
    }

    // 2. Compute points aligned with day columns & split spline at markerIndex
    final points = <Offset>[
      for (var i = 0; i < count; i++)
        Offset(
          ((i + 0.5) / count) * size.width,
          baselineY - (scores[i] / maxScore) * usableHeight,
        ),
    ];
    final clampedIndex = markerIndex.clamp(0.0, (count - 1).toDouble());
    final (:travelledPath, :futurePath, :marker) = _splitSpline(
      points,
      clampedIndex,
    );

    // 3. Glow area fill beneath travelled segment
    if (clampedIndex > 0.001 && drawT > 0.001) {
      final areaPath = Path.from(travelledPath)
        ..lineTo(marker.dx, baselineY)
        ..lineTo(points.first.dx, baselineY)
        ..close();
      final areaPaint = Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, topY),
          Offset(0, baselineY),
          <Color>[
            tokens.glow.withValues(alpha: (dark ? 0.28 : 0.42) * drawT),
            tokens.glow.withValues(alpha: (dark ? 0.02 : 0.04) * drawT),
          ],
        );
      if (drawT < 0.999) {
        final clipRight = ui.lerpDouble(points.first.dx, marker.dx, drawT)!;
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(0, 0, clipRight, size.height));
        canvas.drawPath(areaPath, areaPaint);
        canvas.restore();
      } else {
        canvas.drawPath(areaPath, areaPaint);
      }
    }

    // 4. Dotted future curve (lightly fades in as draw-in completes)
    final futureAlpha = ((drawT - 0.35) / 0.65).clamp(0.0, 1.0);
    if (clampedIndex < count - 1 - 0.001 && futureAlpha > 0.01) {
      final dotPaint = Paint()
        ..color = tokens.ink3.withValues(alpha: tokens.ink3.a * futureAlpha)
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      for (final metric in futurePath.computeMetrics()) {
        for (double dist = 4; dist < metric.length; dist += 6.5) {
          final tangent = metric.getTangentForOffset(dist);
          if (tangent != null) {
            canvas.drawPoints(ui.PointMode.points, <Offset>[
              tangent.position,
            ], dotPaint);
          }
        }
      }
    }

    // 5. Solid amber travelled curve (smooth path-length draw-in)
    if (clampedIndex > 0.001 && drawT > 0.001) {
      final strokePaint = Paint()
        ..color = tokens.amber
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      if (drawT < 0.999) {
        for (final metric in travelledPath.computeMetrics()) {
          canvas.drawPath(
            metric.extractPath(0, metric.length * drawT),
            strokePaint,
          );
        }
      } else {
        canvas.drawPath(travelledPath, strokePaint);
      }
    }

    // 6. Signature Native now/selected marker: glow aura + white ring + amber dot
    final markerAlpha = (drawT / 0.35).clamp(0.0, 1.0);
    if (markerAlpha <= 0.01) return;
    final breath = breathProgress.clamp(0.0, 1.0);
    final glowRadius = 20.0 + 4.0 * breath;
    final glowAlpha = ((dark ? 0.38 : 0.70) + 0.12 * breath) * markerAlpha;
    final glowPaint = Paint()
      ..shader = ui.Gradient.radial(marker, glowRadius, <Color>[
        tokens.glow.withValues(alpha: glowAlpha),
        tokens.glow.withValues(alpha: 0),
      ]);
    canvas.drawCircle(marker, glowRadius, glowPaint);

    if (!dark) {
      canvas.drawCircle(
        marker + const Offset(0, 1.5),
        8.5,
        Paint()
          ..color = Color.fromRGBO(17, 17, 19, 0.10 * markerAlpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }
    final ringColor = dark ? tokens.glassSolid : const Color(0xFFFFFFFF);
    canvas.drawCircle(
      marker,
      8.0,
      Paint()..color = ringColor.withValues(alpha: ringColor.a * markerAlpha),
    );
    canvas.drawCircle(
      marker,
      5.0,
      Paint()
        ..color = tokens.amber.withValues(alpha: tokens.amber.a * markerAlpha),
    );
  }

  static ({Path travelledPath, Path futurePath, Offset marker}) _splitSpline(
    List<Offset> points,
    double index,
  ) {
    final travelled = Path()..moveTo(points.first.dx, points.first.dy);
    final future = Path();
    final floorIdx = index.floor().clamp(0, points.length - 1);
    final t = (index - floorIdx).clamp(0.0, 1.0);

    for (var i = 0; i < floorIdx; i++) {
      final curr = points[i];
      final next = points[i + 1];
      final midX = (curr.dx + next.dx) / 2;
      travelled.cubicTo(midX, curr.dy, midX, next.dy, next.dx, next.dy);
    }

    final Offset marker;
    if (floorIdx >= points.length - 1 || t <= 0.0001) {
      marker = points[floorIdx];
      future.moveTo(marker.dx, marker.dy);
      for (var i = floorIdx; i < points.length - 1; i++) {
        final curr = points[i];
        final next = points[i + 1];
        final midX = (curr.dx + next.dx) / 2;
        future.cubicTo(midX, curr.dy, midX, next.dy, next.dx, next.dy);
      }
    } else {
      final p0 = points[floorIdx];
      final p1 = points[floorIdx + 1];
      final midX = (p0.dx + p1.dx) / 2;
      final c1 = Offset(midX, p0.dy);
      final c2 = Offset(midX, p1.dy);
      final q0 = Offset.lerp(p0, c1, t)!;
      final q1 = Offset.lerp(c1, c2, t)!;
      final q2 = Offset.lerp(c2, p1, t)!;
      final r0 = Offset.lerp(q0, q1, t)!;
      final r1 = Offset.lerp(q1, q2, t)!;
      marker = Offset.lerp(r0, r1, t)!;
      travelled.cubicTo(q0.dx, q0.dy, r0.dx, r0.dy, marker.dx, marker.dy);
      future
        ..moveTo(marker.dx, marker.dy)
        ..cubicTo(r1.dx, r1.dy, q2.dx, q2.dy, p1.dx, p1.dy);
      for (var i = floorIdx + 1; i < points.length - 1; i++) {
        final curr = points[i];
        final next = points[i + 1];
        final segMidX = (curr.dx + next.dx) / 2;
        future.cubicTo(segMidX, curr.dy, segMidX, next.dy, next.dx, next.dy);
      }
    }
    return (travelledPath: travelled, futurePath: future, marker: marker);
  }

  @override
  bool shouldRepaint(covariant _NativeActivityCurvePainter oldDelegate) {
    if (oldDelegate.markerIndex != markerIndex ||
        oldDelegate.drawProgress != drawProgress ||
        oldDelegate.breathProgress != breathProgress ||
        oldDelegate.tokens.brightness != tokens.brightness ||
        oldDelegate.tokens.amber != tokens.amber ||
        oldDelegate.scores.length != scores.length) {
      return true;
    }
    for (var i = 0; i < scores.length; i++) {
      if (oldDelegate.scores[i] != scores[i]) return true;
    }
    return false;
  }
}

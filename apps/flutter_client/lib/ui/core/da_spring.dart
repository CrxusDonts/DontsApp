import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

/// Default convergence tolerance for DontsApp spring curves and controllers,
/// matching the `1000ms` safety cap so `pumpAndSettle()` always settles cleanly.
const Tolerance kDaSpringTolerance = Tolerance(
  distance: 0.001,
  velocity: 0.001,
);

/// Maximum physical simulation duration before snapping cleanly to target.
const Duration kDaSpringMaxDuration = Duration(milliseconds: 1000);

/// A normalized, monotonic `[0, 1]` [Curve] backed by a Flutter
/// [SpringSimulation] so `ImplicitlyAnimatedWidget`s (`DaAnimatedSurface`,
/// `AnimatedScale`, `AnimatedRotation`, `AnimatedSize`) share identical
/// physical timing with explicit [DaSpringController] animations.
class DaSpringCurve extends Curve {
  const DaSpringCurve(
    this.spring, {
    this.tolerance = kDaSpringTolerance,
  });

  final SpringDescription spring;
  final Tolerance tolerance;

  _SampledSpring get _table => _SampledSpring.resolve(spring, tolerance);

  /// Estimated physical settling duration for this spring at [tolerance],
  /// capped at [kDaSpringMaxDuration].
  Duration get estimatedDuration =>
      Duration(microseconds: (_table.settleSeconds * 1e6).round());

  @override
  double transformInternal(double t) => _table.sample(t);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DaSpringCurve &&
        other.spring.mass == spring.mass &&
        other.spring.stiffness == spring.stiffness &&
        other.spring.damping == spring.damping &&
        other.tolerance.distance == tolerance.distance &&
        other.tolerance.velocity == tolerance.velocity;
  }

  @override
  int get hashCode => Object.hash(
        spring.mass,
        spring.stiffness,
        spring.damping,
        tolerance.distance,
        tolerance.velocity,
      );
}

final class _CurveKey {
  const _CurveKey(
    this.mass,
    this.stiffness,
    this.damping,
    this.distanceTolerance,
    this.velocityTolerance,
  );

  final double mass;
  final double stiffness;
  final double damping;
  final double distanceTolerance;
  final double velocityTolerance;

  @override
  bool operator ==(Object other) {
    return other is _CurveKey &&
        other.mass == mass &&
        other.stiffness == stiffness &&
        other.damping == damping &&
        other.distanceTolerance == distanceTolerance &&
        other.velocityTolerance == velocityTolerance;
  }

  @override
  int get hashCode => Object.hash(
        mass,
        stiffness,
        damping,
        distanceTolerance,
        velocityTolerance,
      );
}

final class _SampledSpring {
  _SampledSpring._(this.settleSeconds, this.samples);

  static const int _steps = 256;
  static final Map<_CurveKey, _SampledSpring> _cache =
      <_CurveKey, _SampledSpring>{};

  final double settleSeconds;
  final List<double> samples;

  static _SampledSpring resolve(SpringDescription spring, Tolerance tolerance) {
    final key = _CurveKey(
      spring.mass,
      spring.stiffness,
      spring.damping,
      tolerance.distance,
      tolerance.velocity,
    );
    return _cache.putIfAbsent(key, () => _build(spring, tolerance));
  }

  static _SampledSpring _build(SpringDescription spring, Tolerance tolerance) {
    final sim = SpringSimulation(
      spring,
      0.0,
      1.0,
      0.0,
      tolerance: tolerance,
    );
    const maxSeconds = 1.0;
    const probeStep = 0.002;
    var settle = maxSeconds;
    for (var t = 0.04; t <= maxSeconds; t += probeStep) {
      if (sim.isDone(t)) {
        settle = t;
        break;
      }
    }

    final samples = List<double>.filled(_steps + 1, 0.0);
    samples[0] = 0.0;
    for (var i = 1; i < _steps; i++) {
      final time = (i / _steps) * settle;
      final clamped = sim.x(time).clamp(0.0, 1.0);
      // Keep implicit curves monotonic and overshoot-free so Opacity/Align
      // consumers never receive out-of-range values.
      samples[i] = math.max(samples[i - 1], clamped);
    }
    samples[_steps] = 1.0;
    return _SampledSpring._(settle, samples);
  }

  double sample(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    final scaled = t * _steps;
    final idx = scaled.floor();
    if (idx >= _steps) return 1.0;
    final frac = scaled - idx;
    final a = samples[idx];
    final b = samples[idx + 1];
    return a + (b - a) * frac;
  }
}

/// Spring-physics animation controller wrapping [AnimationController] with
/// release-velocity injection, reduced-motion instant settle (zero ticks),
/// and a deterministic [kDaSpringMaxDuration] convergence guardrail.
class DaSpringController extends Animation<double> {
  DaSpringController({
    required TickerProvider vsync,
    double value = 0.0,
    double? lowerBound,
    double? upperBound,
  }) : _target = value,
       _controller = (lowerBound != null || upperBound != null)
           ? AnimationController(
               vsync: vsync,
               value: value,
               lowerBound: lowerBound ?? 0.0,
               upperBound: upperBound ?? 1.0,
             )
           : AnimationController.unbounded(vsync: vsync, value: value);

  final AnimationController _controller;
  double _target;

  @override
  double get value => _controller.value;

  set value(double next) {
    _target = next;
    _controller.value = next;
  }

  double get target => _target;
  double get velocity => _controller.velocity;

  @override
  bool get isAnimating => _controller.isAnimating;

  @override
  bool get isDismissed => _controller.isDismissed;

  @override
  bool get isCompleted => _controller.isCompleted;

  @override
  AnimationStatus get status => _controller.status;

  @override
  void addListener(VoidCallback listener) => _controller.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _controller.removeListener(listener);

  @override
  void addStatusListener(AnimationStatusListener listener) =>
      _controller.addStatusListener(listener);

  @override
  void removeStatusListener(AnimationStatusListener listener) =>
      _controller.removeStatusListener(listener);

  void jumpTo(double next) {
    _target = next;
    _controller.value = next;
  }

  void stop({bool canceled = true}) => _controller.stop(canceled: canceled);

  /// Drives the controller from its current [value] to [target] using
  /// [SpringSimulation], preserving [velocity] (units per second).
  ///
  /// When [reduced] is `true`, jumps immediately to [target] with zero ticks.
  TickerFuture animateToSpring(
    double target, {
    required SpringDescription spring,
    double velocity = 0.0,
    bool reduced = false,
    Tolerance tolerance = kDaSpringTolerance,
    Duration maxDuration = kDaSpringMaxDuration,
  }) {
    _target = target;
    if (reduced ||
        ((_controller.value - target).abs() <= tolerance.distance &&
            velocity.abs() <= tolerance.velocity)) {
      _controller.value = target;
      return TickerFuture.complete();
    }
    final inner = SpringSimulation(
      spring,
      _controller.value,
      target,
      velocity,
      tolerance: tolerance,
    );
    final maxSeconds =
        maxDuration.inMicroseconds / Duration.microsecondsPerSecond;
    return _controller.animateWith(
      _CappedSpringSimulation(
        inner: inner,
        target: target,
        maxSeconds: maxSeconds,
      ),
    );
  }

  void dispose() => _controller.dispose();
}

final class _CappedSpringSimulation extends Simulation {
  _CappedSpringSimulation({
    required this.inner,
    required this.target,
    required this.maxSeconds,
  }) : super(tolerance: inner.tolerance);

  final SpringSimulation inner;
  final double target;
  final double maxSeconds;

  @override
  double x(double time) =>
      time >= maxSeconds || inner.isDone(time) ? target : inner.x(time);

  @override
  double dx(double time) =>
      time >= maxSeconds || inner.isDone(time) ? 0.0 : inner.dx(time);

  @override
  bool isDone(double time) => time >= maxSeconds || inner.isDone(time);
}

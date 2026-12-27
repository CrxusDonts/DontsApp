import 'package:flutter/widgets.dart';
import 'package:flutter_animate/flutter_animate.dart';

import 'da_spring.dart';

/// Unified Native spring physics, minimal fade/ambient durations,
/// reduced-motion lookup, and test-safe ambient animation control.
///
/// Guardrails:
/// - Never wrap an `AppKitView` (`WKWebView`), `AndroidViewSurface`, or
///   `EditorView` host in opacity, scale, transform, or dynamic clip
///   animations.
/// - Always check [shouldAnimateAmbient] before starting repeating pulses or
///   shimmers so reduced motion and `flutter test`'s `pumpAndSettle()` stay
///   clean.
abstract final class DaMotion {
  // ---------------------------------------------------------------------------
  // 4 Physical Springs (1:1 parity with Web DA_SPRINGS)
  // ---------------------------------------------------------------------------

  /// Buttons, pills, list-row press rebound, switches, checkboxes, hover lift.
  static const SpringDescription springTactile = SpringDescription(
    mass: 0.8,
    stiffness: 520,
    damping: 34,
  );

  /// Sliding capsule pills (`DaSlidingTrack`, `DaSegmentedControl`), chevrons,
  /// popovers, menus, tooltips, dialogs, and chart now-marker glide.
  static const SpringDescription springSnappy = SpringDescription(
    mass: 0.9,
    stiffness: 420,
    damping: 32,
  );

  /// Sidebars, drawers, sheets, velocity-aware gestures, disclosure bodies,
  /// list/grid/tree reflow, curve draw-in, and rolling digits.
  static const SpringDescription springFluid = SpringDescription(
    mass: 1.0,
    stiffness: 300,
    damping: 30,
  );

  /// Graphic-only celebration badges/icons (NEVER wrap clipped/WebView containers).
  static const SpringDescription springBouncy = SpringDescription(
    mass: 0.9,
    stiffness: 380,
    damping: 22,
  );

  // ---------------------------------------------------------------------------
  // 4 Minimal Non-Displacement Durations
  // ---------------------------------------------------------------------------

  /// Press opacity, hover action bars, focus rings, fast overlay exits.
  static const Duration fadeFast = Duration(milliseconds: 110);

  /// Route arrival (`0.9 -> 1`), floating menus, scrim fades, markdown blocks.
  static const Duration fadeOverlay = Duration(milliseconds: 140);

  /// `DaSkeleton` composited opacity breath (static when reduced / disabled).
  static const Duration skeletonPulse = Duration(milliseconds: 1900);

  /// `DaBreathingDot` & now-marker soft glow cycle.
  static const Duration ambientBreath = Duration(milliseconds: 2000);

  // ---------------------------------------------------------------------------
  // Spring Curves & Settling Durations (for ImplicitlyAnimatedWidgets)
  // ---------------------------------------------------------------------------

  static const Curve tactileCurve = DaSpringCurve(springTactile);
  static const Curve snappyCurve = DaSpringCurve(springSnappy);
  static const Curve fluidCurve = DaSpringCurve(springFluid);
  static const Curve bouncyCurve = DaSpringCurve(springBouncy);

  static const Duration tactileDuration = Duration(milliseconds: 220);
  static const Duration snappyDuration = Duration(milliseconds: 280);
  static const Duration fluidDuration = Duration(milliseconds: 420);
  static const Duration bouncyDuration = Duration(milliseconds: 460);

  /// Test-friendly hook to disable repeating ambient animations (breathing dots
  /// and skeleton pulses) so widget tests using `pumpAndSettle()` never hang.
  static bool disableContinuousAnimations = false;

  /// Returns whether system / MediaQuery animations are disabled.
  static bool isReduced(BuildContext context) {
    return MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  /// Returns whether continuous ambient animations (breathing dots, skeleton
  /// shimmer/pulse, now-marker glow) should run.
  static bool shouldAnimateAmbient(BuildContext context) {
    if (disableContinuousAnimations) return false;
    return !isReduced(context);
  }

  /// Resolves [duration] to [Duration.zero] when reduced motion is enabled.
  static Duration resolve(BuildContext context, Duration duration) {
    return isReduced(context) ? Duration.zero : duration;
  }

  static Duration fadeFastOf(BuildContext context) =>
      resolve(context, fadeFast);

  static Duration fadeOverlayOf(BuildContext context) =>
      resolve(context, fadeOverlay);

  // ---------------------------------------------------------------------------
  // Declarative Overlay Effects (`flutter_animate` / `shadcn_ui`)
  // ---------------------------------------------------------------------------

  static const List<Effect<dynamic>> popoverEffects = <Effect<dynamic>>[
    FadeEffect(duration: fadeOverlay, curve: snappyCurve),
    MoveEffect(
      begin: Offset(0, 4),
      end: Offset.zero,
      duration: snappyDuration,
      curve: snappyCurve,
    ),
    ScaleEffect(
      begin: Offset(0.97, 0.97),
      end: Offset(1, 1),
      duration: snappyDuration,
      curve: snappyCurve,
    ),
  ];

  static const List<Effect<dynamic>> defaultDialogInEffects = <Effect<dynamic>>[
    FadeEffect(duration: fadeOverlay, curve: snappyCurve),
    MoveEffect(
      begin: Offset(0, 6),
      end: Offset.zero,
      duration: snappyDuration,
      curve: snappyCurve,
    ),
    ScaleEffect(
      begin: Offset(0.96, 0.96),
      end: Offset(1, 1),
      duration: snappyDuration,
      curve: snappyCurve,
    ),
  ];

  static const List<Effect<dynamic>> defaultDialogOutEffects =
      <Effect<dynamic>>[
        FadeEffect(begin: 1, end: 0, duration: fadeFast, curve: tactileCurve),
        ScaleEffect(
          begin: Offset(1, 1),
          end: Offset(0.96, 0.96),
          duration: fadeFast,
          curve: tactileCurve,
        ),
      ];

  static final defaultToastInEffects = _toastIn(false);
  static final _topToastInEffects = _toastIn(true);

  static List<Effect<dynamic>> _toastIn(bool fromTop) => <Effect<dynamic>>[
    const FadeEffect(duration: fadeOverlay, curve: snappyCurve),
    MoveEffect(
      begin: Offset(0, fromTop ? -10 : 10),
      end: Offset.zero,
      duration: snappyDuration,
      curve: snappyCurve,
    ),
    const ScaleEffect(
      begin: Offset(0.96, 0.96),
      end: Offset(1, 1),
      duration: snappyDuration,
      curve: snappyCurve,
    ),
  ];

  static final defaultToastOutEffects = _toastOut(false);
  static final _topToastOutEffects = _toastOut(true);

  static List<Effect<dynamic>> _toastOut(bool fromTop) => <Effect<dynamic>>[
    const FadeEffect(begin: 1, end: 0, duration: fadeFast, curve: tactileCurve),
    MoveEffect(
      begin: Offset.zero,
      end: Offset(0, fromTop ? -6 : 6),
      duration: fadeFast,
      curve: tactileCurve,
    ),
  ];

  static List<Effect<dynamic>> popoverEffectsOf(BuildContext context) {
    if (isReduced(context)) return const <Effect<dynamic>>[];
    return popoverEffects;
  }

  static List<Effect<dynamic>> dialogInEffects(BuildContext context) {
    if (isReduced(context)) return const <Effect<dynamic>>[];
    return defaultDialogInEffects;
  }

  static List<Effect<dynamic>> dialogOutEffects(BuildContext context) {
    if (isReduced(context)) return const <Effect<dynamic>>[];
    return defaultDialogOutEffects;
  }

  static List<Effect<dynamic>> toastInEffects(
    BuildContext context, {
    bool fromTop = false,
  }) {
    if (isReduced(context)) return const <Effect<dynamic>>[];
    return fromTop ? _topToastInEffects : defaultToastInEffects;
  }

  static List<Effect<dynamic>> toastOutEffects(
    BuildContext context, {
    bool fromTop = false,
  }) {
    if (isReduced(context)) return const <Effect<dynamic>>[];
    return fromTop ? _topToastOutEffects : defaultToastOutEffects;
  }
}

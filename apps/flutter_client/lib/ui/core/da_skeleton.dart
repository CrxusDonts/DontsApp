import 'package:flutter/widgets.dart';
import 'package:skeletonizer/skeletonizer.dart';

import 'da_motion.dart';
import 'da_tokens.dart';

/// Native wrapper around [Skeletonizer] that renders low-contrast `well` pulse
/// placeholders and degrades to a static [SolidColorEffect] (zero tickers) when
/// reduced motion or [DaMotion.disableContinuousAnimations] is active.
class DaSkeleton extends StatelessWidget {
  const DaSkeleton({
    super.key,
    required this.enabled,
    required this.child,
    this.ignoreContainers,
    this.justifyMultiLineText = true,
    this.ignorePointers = true,
    this.enableSwitchAnimation = true,
  }) : _mode = _DaSkeletonMode.standard;

  const DaSkeleton.zone({
    super.key,
    required this.enabled,
    required this.child,
    this.ignoreContainers,
    this.justifyMultiLineText = true,
    this.ignorePointers = true,
    this.enableSwitchAnimation = true,
  }) : _mode = _DaSkeletonMode.zone;

  const DaSkeleton.sliver({
    super.key,
    required this.enabled,
    required this.child,
    this.ignoreContainers,
    this.justifyMultiLineText = true,
    this.ignorePointers = true,
  }) : enableSwitchAnimation = false,
       _mode = _DaSkeletonMode.sliver;

  final bool enabled;
  final Widget child;
  final bool? ignoreContainers;
  final bool justifyMultiLineText;
  final bool ignorePointers;
  final bool enableSwitchAnimation;
  final _DaSkeletonMode _mode;

  static PaintingEffect effectFor(BuildContext context, DaTokens da) {
    final baseColor = da.well;
    final highlightColor = da.hairline;
    if (!DaMotion.shouldAnimateAmbient(context)) {
      return SolidColorEffect(color: baseColor);
    }
    return PulseEffect(
      from: baseColor,
      to: highlightColor,
      duration: DaMotion.skeletonPulse ~/ 2,
    );
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final effect = effectFor(context, da);
    final textRadius = TextBoneBorderRadius(da.borderRadiusRibbon);
    final animateSwitch =
        enableSwitchAnimation && !DaMotion.isReduced(context);
    final switchConfig = SwitchAnimationConfig(
      duration: DaMotion.fadeOverlayOf(context),
      switchInCurve: DaMotion.snappyCurve,
      switchOutCurve: DaMotion.snappyCurve,
    );

    final skeleton = switch (_mode) {
      _DaSkeletonMode.standard => Skeletonizer(
        enabled: enabled,
        effect: effect,
        containersColor: null,
        textBoneBorderRadius: textRadius,
        ignoreContainers: ignoreContainers,
        justifyMultiLineText: justifyMultiLineText,
        ignorePointers: ignorePointers,
        enableSwitchAnimation: animateSwitch,
        switchAnimationConfig: switchConfig,
        child: child,
      ),
      _DaSkeletonMode.zone => Skeletonizer.zone(
        enabled: enabled,
        effect: effect,
        containersColor: null,
        textBoneBorderRadius: textRadius,
        ignoreContainers: ignoreContainers,
        justifyMultiLineText: justifyMultiLineText,
        ignorePointers: ignorePointers,
        enableSwitchAnimation: animateSwitch,
        switchAnimationConfig: switchConfig,
        child: child,
      ),
      _DaSkeletonMode.sliver => Skeletonizer.sliver(
        enabled: enabled,
        effect: effect,
        containersColor: null,
        textBoneBorderRadius: textRadius,
        ignoreContainers: ignoreContainers,
        justifyMultiLineText: justifyMultiLineText,
        ignorePointers: ignorePointers,
        child: child,
      ),
    };
    if (!enabled) return skeleton;
    if (_mode == _DaSkeletonMode.sliver) {
      return SliverSemantics(
        label: '正在加载',
        liveRegion: true,
        excludeSemantics: true,
        sliver: skeleton,
      );
    }
    return Semantics(
      label: '正在加载',
      liveRegion: true,
      excludeSemantics: true,
      child: skeleton,
    );
  }
}

enum _DaSkeletonMode { standard, zone, sliver }

/// Read-only preview for a selected item while its detail request is pending.
class DaDetailLoading extends StatelessWidget {
  const DaDetailLoading({super.key, required this.label, this.title});

  final String label;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title case final value?) ...[
              Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: da.uiTextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                  color: da.ink,
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(label, style: da.uiTextStyle(fontSize: 13, color: da.ink2)),
            const SizedBox(height: 20),
            const ExcludeSemantics(
              child: DaSkeleton.zone(
                enabled: true,
                child: Bone.multiText(lines: 3, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/widgets.dart';

import 'da_motion_tokens.dart';
import 'da_rolling_number.dart';
import 'da_tokens.dart';

/// Standard Native figure display tiers (`DESIGN.md` §3).
enum DaFigureSize {
  /// 96pt (72pt on compact widths) with ~40% unit on the same baseline.
  hero,

  /// 64pt (52pt on compact widths) panel figure with ~40% unit.
  panel,

  /// 36pt (32pt on compact widths) stat-tile figure with ~47% unit.
  tile,
}

/// One digit + optional unit pair rendered inside [DaFigure].
@immutable
class DaFigurePart {
  const DaFigurePart({required this.value, this.unit, this.unitPrefix = false});

  final String value;
  final String? unit;
  final bool unitPrefix;
}

/// Native medium-weight (`FontWeight.w500`) proportional figure paired with a
/// baseline-aligned `ink2` unit at ~40% size (`DESIGN.md` §3 & §4).
class DaFigure extends StatelessWidget {
  const DaFigure({
    super.key,
    this.size = DaFigureSize.hero,
    this.value,
    this.unit,
    this.unitPrefix = false,
    this.parts,
    this.compact = false,
    this.digitSize,
    this.unitSize,
    this.color,
    this.unitColor,
    this.textAlign = TextAlign.start,
    this.animate = true,
  }) : assert(
         value != null || (parts != null && parts.length > 0),
         'Provide either value or non-empty parts.',
       );

  final DaFigureSize size;
  final String? value;
  final String? unit;
  final bool unitPrefix;
  final List<DaFigurePart>? parts;
  final bool compact;
  final double? digitSize;
  final double? unitSize;
  final Color? color;
  final Color? unitColor;
  final TextAlign textAlign;
  final bool animate;

  (double, double) _resolveSizes(BuildContext context) {
    final width = MediaQuery.maybeSizeOf(context)?.width ?? 400.0;
    final narrow = compact || width < 390.0;
    final (defaultDigit, defaultUnit) = switch (size) {
      DaFigureSize.hero => narrow ? (72.0, 30.0) : (96.0, 38.0),
      DaFigureSize.panel => narrow ? (52.0, 22.0) : (64.0, 26.0),
      DaFigureSize.tile => narrow ? (32.0, 15.0) : (36.0, 17.0),
    };
    return (digitSize ?? defaultDigit, unitSize ?? defaultUnit);
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final (resolvedDigit, resolvedUnit) = _resolveSizes(context);
    final tracking = -resolvedDigit * 0.025;
    final pairGap = resolvedDigit * 0.13;
    final resolvedItems = (parts != null && parts!.isNotEmpty)
        ? parts!
        : <DaFigurePart>[
            DaFigurePart(value: value!, unit: unit, unitPrefix: unitPrefix),
          ];

    final digitStyle = da.uiTextStyle(
      fontSize: resolvedDigit,
      fontWeight: FontWeight.w500,
      height: 1.05,
      letterSpacing: tracking,
      color: color ?? da.ink,
    );
    final resolvedUnitStyle = da.uiTextStyle(
      fontSize: resolvedUnit,
      fontWeight: FontWeight.w500,
      height: 1.05,
      letterSpacing: 0,
      color: unitColor ?? da.ink2,
    );

    final spans = <InlineSpan>[];
    for (var i = 0; i < resolvedItems.length; i++) {
      final part = resolvedItems[i];
      if (i > 0) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: SizedBox(width: pairGap),
          ),
        );
      }
      final hasUnit = part.unit != null && part.unit!.isNotEmpty;
      if (hasUnit && part.unitPrefix) {
        spans.add(TextSpan(text: part.unit, style: resolvedUnitStyle));
        spans.add(
          const WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: SizedBox(width: 3),
          ),
        );
      }
      if (animate && !DaMotion.isReduced(context)) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: DaRollingNumber(
              value: part.value,
              style: digitStyle,
              animate: animate,
              textAlign: textAlign,
              textScaler: TextScaler.noScaling,
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: part.value, style: digitStyle));
      }
      if (hasUnit && !part.unitPrefix) {
        spans.add(
          const WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: SizedBox(width: 3),
          ),
        );
        spans.add(TextSpan(text: part.unit, style: resolvedUnitStyle));
      }
    }

    return Text.rich(
      TextSpan(children: spans),
      textAlign: textAlign,
      textScaler: TextScaler.noScaling,
    );
  }
}

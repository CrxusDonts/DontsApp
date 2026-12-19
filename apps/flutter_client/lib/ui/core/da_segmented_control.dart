// Shares Flutter Material colors and cursors with Native controls.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'da_motion.dart';
import 'da_tokens.dart';

/// Option item displayed inside [DaSegmentedControl].
class DaSegmentedOption<T> {
  const DaSegmentedOption({
    required this.value,
    required this.label,
    this.icon,
    this.key,
    this.enabled = true,
  });

  final T value;
  final String label;
  final IconData? icon;
  final Key? key;
  final bool enabled;
}

/// Native full-capsule segmented control (`well` track + gliding
/// `segmentThumb` pill with `shadowSegment`, `DESIGN.md` §4).
class DaSegmentedControl<T> extends StatelessWidget {
  const DaSegmentedControl({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.enabled = true,
    this.compact = false,
    this.expand = false,
    this.semanticLabel,
    this.trackColor,
    this.trackBorder,
    this.trackRadius,
    this.trackPadding,
    this.itemPadding,
    this.fontSize,
    this.selectedFontWeight,
  });

  final T value;
  final List<DaSegmentedOption<T>> options;
  final ValueChanged<T>? onChanged;
  final bool enabled;
  final bool compact;
  final bool expand;
  final String? semanticLabel;
  final Color? trackColor;
  final BoxBorder? trackBorder;
  final BorderRadiusGeometry? trackRadius;
  final EdgeInsetsGeometry? trackPadding;
  final EdgeInsetsGeometry? itemPadding;
  final double? fontSize;
  final FontWeight? selectedFontWeight;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final interactive = enabled && onChanged != null;
    final effectiveTrackPadding = trackPadding ?? const EdgeInsets.all(2);
    final effectiveItemPadding =
        itemPadding ??
        (compact
            ? const EdgeInsets.symmetric(horizontal: 10, vertical: 4)
            : const EdgeInsets.symmetric(horizontal: 12, vertical: 5));
    final selectedIndex = options.indexWhere((option) => option.value == value);

    final children = <Widget>[
      for (final option in options)
        _DaSegmentItem(
          key: option.key,
          label: option.label,
          icon: option.icon,
          selected: option.value == value,
          enabled: interactive && option.enabled,
          expand: expand,
          padding: effectiveItemPadding,
          fontSize: fontSize ?? (compact ? 12 : 13),
          selectedFontWeight: selectedFontWeight ?? FontWeight.w600,
          onTap: interactive && option.enabled
              ? () {
                  if (option.value != value) onChanged!(option.value);
                }
              : null,
        ),
    ];

    final control = Container(
      constraints: BoxConstraints(minHeight: compact ? 28 : 32),
      padding: effectiveTrackPadding,
      decoration: BoxDecoration(
        color: trackColor ?? da.well,
        borderRadius: trackRadius ?? da.borderRadiusFull,
        border: trackBorder,
      ),
      child: DaSlidingTrack(
        selectedIndex: selectedIndex,
        expand: expand,
        spring: DaMotion.springSnappy,
        duration: DaMotion.snappyDuration,
        curve: DaMotion.snappyCurve,
        thumb: DecoratedBox(
          key: const ValueKey('da-segmented-thumb'),
          decoration: BoxDecoration(
            color: da.segmentThumb,
            borderRadius: da.borderRadiusFull,
            boxShadow: da.shadowSegment,
          ),
        ),
        children: children,
      ),
    );
    if (semanticLabel == null) return control;
    return Semantics(label: semanticLabel, child: control);
  }
}

class _DaSegmentItem extends StatefulWidget {
  const _DaSegmentItem({
    super.key,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.expand,
    required this.padding,
    required this.fontSize,
    required this.selectedFontWeight,
    required this.onTap,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final bool enabled;
  final bool expand;
  final EdgeInsetsGeometry padding;
  final double fontSize;
  final FontWeight selectedFontWeight;
  final VoidCallback? onTap;

  @override
  State<_DaSegmentItem> createState() => _DaSegmentItemState();
}

class _DaSegmentItemState extends State<_DaSegmentItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final bg = !widget.selected && _hovered && widget.enabled
        ? da.hover
        : Colors.transparent;
    final fg = !widget.enabled
        ? da.ink3
        : widget.selected
        ? da.ink
        : _hovered
        ? da.ink
        : da.ink2;

    return Semantics(
      button: true,
      selected: widget.selected,
      enabled: widget.enabled,
      child: MouseRegion(
        cursor: widget.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: DaAnimatedSurface(
            duration: DaMotion.fadeOverlayOf(context),
            curve: DaMotion.snappyCurve,
            padding: widget.padding,
            alignment: widget.expand ? Alignment.center : null,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: da.borderRadiusFull,
            ),
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: fg),
              duration: DaMotion.resolve(context, DaMotion.snappyDuration),
              curve: DaMotion.snappyCurve,
              builder: (context, animatedColor, _) {
                final resolvedFg = animatedColor ?? fg;
                return Center(
                  widthFactor: widget.expand ? null : 1.0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (widget.icon != null) ...<Widget>[
                        Icon(widget.icon, size: 13, color: resolvedFg),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: da.uiTextStyle(
                            fontSize: widget.fontSize,
                            fontWeight: widget.selected
                                ? widget.selectedFontWeight
                                : FontWeight.w500,
                            height: 1.25,
                            color: resolvedFg,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

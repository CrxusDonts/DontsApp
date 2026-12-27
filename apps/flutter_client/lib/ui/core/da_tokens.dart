import 'dart:ui' show FontFeature, lerpDouble;

// Shares Flutter Material ThemeExtension with MaterialApp.router.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

part 'da_soft_palette.dart';

/// Soft tokens shared with packages/ui. Accent, action fill and warning
/// have distinct contrast requirements.
@immutable
class DaTokens extends ThemeExtension<DaTokens> {
  const DaTokens({
    required this.brightness,
    // Soft atomic palette
    required this.canvas,
    required this.well,
    required this.hairline,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.accent,
    required this.action,
    required this.actionHover,
    required this.onAction,
    required this.surface,
    required this.glassChrome,
    required this.readingSurface,
    required this.dangerSolid,
    required this.onDanger,
    required this.segmentThumb,
    // Interactive foreground and emphasis
    required this.onPrimary,
    required this.accentSoft,
    required this.accentFg,
    // Borders & interactive states
    required this.lineStrong,
    required this.control,
    required this.hover,
    required this.ring,
    required this.scrim,
    // Floating dark tooltips / batch pills
    required this.floatBg,
    required this.floatFg,
    // Code blocks
    required this.codeBg,
    required this.codeFg,
    required this.codeHead,
    required this.codeMuted,
    required this.codeKeyword,
    required this.codeString,
    required this.codeNumber,
    required this.codeFunction,
    required this.codeType,
    required this.codeProperty,
    // Semantic status
    required this.danger,
    required this.dangerTint,
    required this.warning,
    required this.warningTint,
    required this.success,
    required this.successTint,
    // Shape
    this.radiusTrack = 4,
    this.radiusRibbon = 8,
    this.radiusTile = 12,
    this.radiusPanel = 16,
    this.radiusHeroPanel = 20,
    this.radiusFull = 9999,
    // Shadows
    required this.shadowGlass,
    required this.shadowSegment,
    required this.shadowOverlay,
    // Local system font stacks
    this.fontUi = defaultFontUi,
    this.fontUiFallback = defaultFontUiFallback,
    this.fontSerif = defaultFontSerif,
    this.fontSerifFallback = defaultFontSerifFallback,
    this.fontMono = defaultFontMono,
    this.fontMonoFallback = defaultFontMonoFallback,
  });

  static const String defaultFontUi = 'CupertinoSystemText';
  static const List<String> defaultFontUiFallback = <String>[
    'PingFang SC',
    'Hiragino Sans GB',
    'Noto Sans SC',
    'sans-serif',
  ];

  static const String defaultFontSerif = 'Songti SC';
  static const List<String> defaultFontSerifFallback = <String>[
    'STSong',
    'Noto Serif SC',
    'Georgia',
    'serif',
  ];

  static const String defaultFontMono = 'JetBrains Mono';
  static const List<String> defaultFontMonoFallback = <String>[
    'SF Mono',
    'Menlo',
    'Monaco',
    'Consolas',
    'monospace',
  ];

  final Brightness brightness;

  // Soft atomic palette
  final Color canvas;
  final Color well;
  final Color hairline;
  final Color ink;
  final Color ink2;
  final Color ink3;
  final Color accent;
  final Color action;
  final Color actionHover;
  final Color onAction;
  final Color surface;
  final Color glassChrome;
  final Color readingSurface;
  final Color dangerSolid;
  final Color onDanger;
  final Color segmentThumb;

  // Interactive foreground and emphasis
  final Color onPrimary;
  final Color accentSoft;
  final Color accentFg;

  // Borders & interactive states
  final Color lineStrong;
  final Color control;
  final Color hover;
  final Color ring;
  final Color scrim;

  // Floating dark tooltips / batch pills
  final Color floatBg;
  final Color floatFg;

  // Code blocks
  final Color codeBg;
  final Color codeFg;
  final Color codeHead;
  final Color codeMuted;
  final Color codeKeyword;
  final Color codeString;
  final Color codeNumber;
  final Color codeFunction;
  final Color codeType;
  final Color codeProperty;

  // Semantic status
  final Color danger;
  final Color dangerTint;
  final Color warning;
  final Color warningTint;
  final Color success;
  final Color successTint;

  // Soft radius scale
  final double radiusTrack;
  final double radiusRibbon;
  final double radiusTile;
  final double radiusPanel;
  final double radiusHeroPanel;
  final double radiusFull;

  // Shadows for panels, selected segments and overlays.
  final List<BoxShadow> shadowGlass;
  final List<BoxShadow> shadowSegment;
  final List<BoxShadow> shadowOverlay;

  // Local System Font Stacks (no remote font fetching)
  final String fontUi;
  final List<String> fontUiFallback;
  final String fontSerif;
  final List<String> fontSerifFallback;
  final String fontMono;
  final List<String> fontMonoFallback;

  // Existing component names resolve to the same opaque surfaces. A theme
  // override therefore cannot leave a mismatched outline or translucent fallback.
  Color get glass => surface;
  Color get glassSolid => surface;
  Color get glassClear => surface;
  Color get readingSurfaceSolid => readingSurface;
  Color get rimFlat => hairline;
  Color get amber => accentFg;
  Color get glow => action;
  Color get glowHover => actionHover;
  Color get onGlow => onAction;

  Color get paper => readingSurface;
  Color get sidebar => surface;
  Color get panel => surface;
  Color get subtle => well;
  Color get fg => ink;
  Color get fgMuted => ink2;
  Color get fgFaint => ink3;
  Color get primary => ink;
  Color get tint => well;
  Color get tintFg => ink;
  Color get line => hairline;
  Color get overlay => surface;
  double get radiusMenuItem => radiusRibbon;
  double get radiusControl => 10;
  BorderRadius get borderRadiusSegment => BorderRadius.circular(radiusTile - 3);

  BorderRadius get borderRadiusTrack => BorderRadius.circular(radiusTrack);
  BorderRadius get borderRadiusRibbon => BorderRadius.circular(radiusRibbon);
  BorderRadius get borderRadiusMenuItem =>
      BorderRadius.circular(radiusMenuItem);
  BorderRadius get borderRadiusControl => BorderRadius.circular(radiusControl);
  BorderRadius get borderRadiusTile => BorderRadius.circular(radiusTile);
  BorderRadius get borderRadiusPanel => BorderRadius.circular(radiusPanel);
  BorderRadius get borderRadiusHeroPanel =>
      BorderRadius.circular(radiusHeroPanel);
  BorderRadius get borderRadiusFull => BorderRadius.circular(radiusFull);

  TextStyle uiTextStyle({
    double? fontSize,
    FontWeight? fontWeight,
    double? height,
    double? letterSpacing,
    Color? color,
    List<FontFeature>? fontFeatures,
  }) {
    return TextStyle(
      fontFamily: fontUi,
      fontFamilyFallback: fontUiFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: height,
      letterSpacing: letterSpacing,
      color: color ?? ink,
      fontFeatures: fontFeatures,
    );
  }

  /// System UI text style with tabular numerals enabled for rows, stamps, and
  /// metrics (`tabular-nums`).
  TextStyle tabularTextStyle({
    double? fontSize,
    FontWeight? fontWeight,
    double? height,
    double? letterSpacing,
    Color? color,
  }) {
    return uiTextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: height,
      letterSpacing: letterSpacing,
      color: color,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
  }

  /// Serif text style reserved exclusively for optional long-form reading prose.
  TextStyle serifTextStyle({
    double? fontSize,
    FontWeight? fontWeight,
    double? height,
    double? letterSpacing,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: fontSerif,
      fontFamilyFallback: fontSerifFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: height,
      letterSpacing: letterSpacing,
      color: color ?? ink,
    );
  }

  TextStyle monoTextStyle({
    double? fontSize,
    FontWeight? fontWeight,
    double? height,
    double? letterSpacing,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: fontMono,
      fontFamilyFallback: fontMonoFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: height,
      letterSpacing: letterSpacing,
      color: color ?? ink,
    );
  }

  /// A shared focus outline for composite search controls. Keep the same
  /// border width so entering a query never moves the text or trailing actions.
  BoxDecoration searchDecoration({
    required bool focused,
    bool hovered = false,
  }) => BoxDecoration(
    color: surface,
    borderRadius: borderRadiusControl,
    border: Border.all(
      color: focused ? accent : (hovered ? control : lineStrong),
    ),
    boxShadow: focused ? [BoxShadow(color: ring, spreadRadius: 3)] : null,
  );

  /// DesignMe Composer. Its border stays the same width when focused so
  /// textarea layout and the position of adjacent controls remain stable.
  BoxDecoration composerDecoration({
    required bool focused,
    bool dragging = false,
  }) {
    final active = focused || dragging;
    return BoxDecoration(
      color: dragging ? accentSoft : surface,
      borderRadius: borderRadiusPanel,
      border: Border.all(color: active ? accent : lineStrong),
      boxShadow: [
        ...shadowGlass,
        if (active) BoxShadow(color: ring, spreadRadius: 3),
      ],
    );
  }

  static const DaTokens light = _softLight;
  static const DaTokens dark = _softDark;

  static DaTokens forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  static DaTokens of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<DaTokens>() ?? forBrightness(theme.brightness);
  }

  @override
  DaTokens copyWith({
    Brightness? brightness,
    Color? canvas,
    Color? well,
    Color? hairline,
    Color? ink,
    Color? ink2,
    Color? ink3,
    Color? accent,
    Color? action,
    Color? actionHover,
    Color? onAction,
    Color? surface,
    Color? glassChrome,
    Color? readingSurface,
    Color? dangerSolid,
    Color? onDanger,
    Color? segmentThumb,
    Color? onPrimary,
    Color? accentSoft,
    Color? accentFg,
    Color? lineStrong,
    Color? control,
    Color? hover,
    Color? ring,
    Color? scrim,
    Color? floatBg,
    Color? floatFg,
    Color? codeBg,
    Color? codeFg,
    Color? codeHead,
    Color? codeMuted,
    Color? codeKeyword,
    Color? codeString,
    Color? codeNumber,
    Color? codeFunction,
    Color? codeType,
    Color? codeProperty,
    Color? danger,
    Color? dangerTint,
    Color? warning,
    Color? warningTint,
    Color? success,
    Color? successTint,
    double? radiusTrack,
    double? radiusRibbon,
    double? radiusTile,
    double? radiusPanel,
    double? radiusHeroPanel,
    double? radiusFull,
    List<BoxShadow>? shadowGlass,
    List<BoxShadow>? shadowSegment,
    List<BoxShadow>? shadowOverlay,
    String? fontUi,
    List<String>? fontUiFallback,
    String? fontSerif,
    List<String>? fontSerifFallback,
    String? fontMono,
    List<String>? fontMonoFallback,
  }) {
    return DaTokens(
      brightness: brightness ?? this.brightness,
      canvas: canvas ?? this.canvas,
      well: well ?? this.well,
      hairline: hairline ?? this.hairline,
      ink: ink ?? this.ink,
      ink2: ink2 ?? this.ink2,
      ink3: ink3 ?? this.ink3,
      accent: accent ?? this.accent,
      action: action ?? this.action,
      actionHover: actionHover ?? this.actionHover,
      onAction: onAction ?? this.onAction,
      surface: surface ?? this.surface,
      glassChrome: glassChrome ?? this.glassChrome,
      readingSurface: readingSurface ?? this.readingSurface,
      dangerSolid: dangerSolid ?? this.dangerSolid,
      onDanger: onDanger ?? this.onDanger,
      segmentThumb: segmentThumb ?? this.segmentThumb,
      onPrimary: onPrimary ?? this.onPrimary,
      accentSoft: accentSoft ?? this.accentSoft,
      accentFg: accentFg ?? this.accentFg,
      lineStrong: lineStrong ?? this.lineStrong,
      control: control ?? this.control,
      hover: hover ?? this.hover,
      ring: ring ?? this.ring,
      scrim: scrim ?? this.scrim,
      floatBg: floatBg ?? this.floatBg,
      floatFg: floatFg ?? this.floatFg,
      codeBg: codeBg ?? this.codeBg,
      codeFg: codeFg ?? this.codeFg,
      codeHead: codeHead ?? this.codeHead,
      codeMuted: codeMuted ?? this.codeMuted,
      codeKeyword: codeKeyword ?? this.codeKeyword,
      codeString: codeString ?? this.codeString,
      codeNumber: codeNumber ?? this.codeNumber,
      codeFunction: codeFunction ?? this.codeFunction,
      codeType: codeType ?? this.codeType,
      codeProperty: codeProperty ?? this.codeProperty,
      danger: danger ?? this.danger,
      dangerTint: dangerTint ?? this.dangerTint,
      warning: warning ?? this.warning,
      warningTint: warningTint ?? this.warningTint,
      success: success ?? this.success,
      successTint: successTint ?? this.successTint,
      radiusTrack: radiusTrack ?? this.radiusTrack,
      radiusRibbon: radiusRibbon ?? this.radiusRibbon,
      radiusTile: radiusTile ?? this.radiusTile,
      radiusPanel: radiusPanel ?? this.radiusPanel,
      radiusHeroPanel: radiusHeroPanel ?? this.radiusHeroPanel,
      radiusFull: radiusFull ?? this.radiusFull,
      shadowGlass: shadowGlass ?? this.shadowGlass,
      shadowSegment: shadowSegment ?? this.shadowSegment,
      shadowOverlay: shadowOverlay ?? this.shadowOverlay,
      fontUi: fontUi ?? this.fontUi,
      fontUiFallback: fontUiFallback ?? this.fontUiFallback,
      fontSerif: fontSerif ?? this.fontSerif,
      fontSerifFallback: fontSerifFallback ?? this.fontSerifFallback,
      fontMono: fontMono ?? this.fontMono,
      fontMonoFallback: fontMonoFallback ?? this.fontMonoFallback,
    );
  }

  @override
  DaTokens lerp(covariant ThemeExtension<DaTokens>? other, double t) {
    if (other is! DaTokens) return this;
    return DaTokens(
      brightness: t < 0.5 ? brightness : other.brightness,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      well: Color.lerp(well, other.well, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      ink2: Color.lerp(ink2, other.ink2, t)!,
      ink3: Color.lerp(ink3, other.ink3, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      action: Color.lerp(action, other.action, t)!,
      actionHover: Color.lerp(actionHover, other.actionHover, t)!,
      onAction: Color.lerp(onAction, other.onAction, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      glassChrome: Color.lerp(glassChrome, other.glassChrome, t)!,
      readingSurface: Color.lerp(readingSurface, other.readingSurface, t)!,
      dangerSolid: Color.lerp(dangerSolid, other.dangerSolid, t)!,
      onDanger: Color.lerp(onDanger, other.onDanger, t)!,
      segmentThumb: Color.lerp(segmentThumb, other.segmentThumb, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      accentFg: Color.lerp(accentFg, other.accentFg, t)!,
      lineStrong: Color.lerp(lineStrong, other.lineStrong, t)!,
      control: Color.lerp(control, other.control, t)!,
      hover: Color.lerp(hover, other.hover, t)!,
      ring: Color.lerp(ring, other.ring, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
      floatBg: Color.lerp(floatBg, other.floatBg, t)!,
      floatFg: Color.lerp(floatFg, other.floatFg, t)!,
      codeBg: Color.lerp(codeBg, other.codeBg, t)!,
      codeFg: Color.lerp(codeFg, other.codeFg, t)!,
      codeHead: Color.lerp(codeHead, other.codeHead, t)!,
      codeMuted: Color.lerp(codeMuted, other.codeMuted, t)!,
      codeKeyword: Color.lerp(codeKeyword, other.codeKeyword, t)!,
      codeString: Color.lerp(codeString, other.codeString, t)!,
      codeNumber: Color.lerp(codeNumber, other.codeNumber, t)!,
      codeFunction: Color.lerp(codeFunction, other.codeFunction, t)!,
      codeType: Color.lerp(codeType, other.codeType, t)!,
      codeProperty: Color.lerp(codeProperty, other.codeProperty, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerTint: Color.lerp(dangerTint, other.dangerTint, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningTint: Color.lerp(warningTint, other.warningTint, t)!,
      success: Color.lerp(success, other.success, t)!,
      successTint: Color.lerp(successTint, other.successTint, t)!,
      radiusTrack: lerpDouble(radiusTrack, other.radiusTrack, t)!,
      radiusRibbon: lerpDouble(radiusRibbon, other.radiusRibbon, t)!,
      radiusTile: lerpDouble(radiusTile, other.radiusTile, t)!,
      radiusPanel: lerpDouble(radiusPanel, other.radiusPanel, t)!,
      radiusHeroPanel: lerpDouble(radiusHeroPanel, other.radiusHeroPanel, t)!,
      radiusFull: lerpDouble(radiusFull, other.radiusFull, t)!,
      shadowGlass:
          BoxShadow.lerpList(shadowGlass, other.shadowGlass, t) ??
          const <BoxShadow>[],
      shadowSegment:
          BoxShadow.lerpList(shadowSegment, other.shadowSegment, t) ??
          const <BoxShadow>[],
      shadowOverlay:
          BoxShadow.lerpList(shadowOverlay, other.shadowOverlay, t) ??
          const <BoxShadow>[],
      fontUi: t < 0.5 ? fontUi : other.fontUi,
      fontUiFallback: t < 0.5 ? fontUiFallback : other.fontUiFallback,
      fontSerif: t < 0.5 ? fontSerif : other.fontSerif,
      fontSerifFallback: t < 0.5 ? fontSerifFallback : other.fontSerifFallback,
      fontMono: t < 0.5 ? fontMono : other.fontMono,
      fontMonoFallback: t < 0.5 ? fontMonoFallback : other.fontMonoFallback,
    );
  }
}

extension DaTokensBuildContext on BuildContext {
  DaTokens get da => DaTokens.of(this);
}

// Shares Flutter Material types with MaterialApp.router and existing features.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'da_shad_overlay_theme.dart';
import 'da_tokens.dart';

/// Ensures [ShadTheme] is present even when a screen or dialog is rendered
/// inside a standalone Material route or widget test without [ShadApp].
Widget ensureDaShadTheme(BuildContext context, {required Widget child}) {
  if (ShadTheme.maybeOf(context) != null) return child;
  return ShadTheme(
    data: workspaceShadTheme(Theme.of(context).brightness),
    child: child,
  );
}

/// Wraps [appBuilder] in [ShadApp.custom] while accepting Flutter's [ThemeMode].
///
/// Under Flutter 3.50.1, `shadcn_ui` 0.61.x uses `package:material_ui`'s
/// `ThemeMode` while existing workspace screens use `package:flutter/material.dart`'s
/// [ThemeMode]. Bridging via [theme]/[darkTheme] lets callers drive light,
/// dark, and system modes cleanly without importing transitive `material_ui`.
Widget buildWorkspaceShadApp({
  ThemeMode themeMode = ThemeMode.system,
  required WidgetBuilder appBuilder,
}) {
  return switch (themeMode) {
    ThemeMode.light => ShadApp.custom(
      theme: workspaceShadTheme(Brightness.light),
      darkTheme: workspaceShadTheme(Brightness.light),
      appBuilder: appBuilder,
    ),
    ThemeMode.dark => ShadApp.custom(
      theme: workspaceShadTheme(Brightness.dark),
      darkTheme: workspaceShadTheme(Brightness.dark),
      appBuilder: appBuilder,
    ),
    ThemeMode.system => ShadApp.custom(
      theme: workspaceShadTheme(Brightness.light),
      darkTheme: workspaceShadTheme(Brightness.dark),
      appBuilder: appBuilder,
    ),
  };
}

/// Soft form controls use the same shapes and colors as Material.
ShadThemeData workspaceShadTheme(Brightness brightness, {DaTokens? palette}) {
  final tokens = palette ?? DaTokens.forBrightness(brightness);
  final scheme = ShadColorScheme(
    background: tokens.canvas,
    foreground: tokens.ink,
    card: tokens.surface,
    cardForeground: tokens.ink,
    popover: tokens.glassChrome,
    popoverForeground: tokens.ink,
    primary: tokens.action,
    primaryForeground: tokens.onAction,
    secondary: tokens.well,
    secondaryForeground: tokens.ink,
    muted: tokens.well,
    mutedForeground: tokens.ink2,
    accent: tokens.accentSoft,
    accentForeground: tokens.accentFg,
    destructive: tokens.dangerSolid,
    destructiveForeground: tokens.onDanger,
    border: tokens.hairline,
    input: tokens.control,
    ring: tokens.ring,
    selection: tokens.accentSoft,
  );

  final textTheme = ShadTextTheme.custom(
    family: tokens.fontUi,
    h1Large: tokens.uiTextStyle(
      fontSize: 34,
      fontWeight: FontWeight.w700,
      height: 1.18,
      color: tokens.ink,
    ),
    h1: tokens.uiTextStyle(
      fontSize: 28,
      fontWeight: FontWeight.w700,
      height: 1.24,
      color: tokens.ink,
    ),
    h2: tokens.uiTextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w600,
      height: 1.32,
      color: tokens.ink,
    ),
    h3: tokens.uiTextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      height: 1.38,
      color: tokens.ink,
    ),
    h4: tokens.uiTextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      height: 1.4,
      color: tokens.ink,
    ),
    p: tokens.uiTextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w400,
      height: 1.75,
      color: tokens.ink,
    ),
    blockquote: tokens.uiTextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w400,
      height: 1.65,
      color: tokens.ink2,
    ),
    table: tokens.uiTextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w400,
      height: 1.5,
      color: tokens.ink,
    ),
    list: tokens.uiTextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w400,
      height: 1.5,
      color: tokens.ink,
    ),
    lead: tokens.uiTextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w400,
      height: 1.55,
      color: tokens.ink2,
    ),
    large: tokens.uiTextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      height: 1.35,
      color: tokens.ink,
    ),
    small: tokens.uiTextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w500,
      height: 1.35,
      color: tokens.ink,
    ),
    muted: tokens.uiTextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w400,
      height: 1.45,
      color: tokens.ink2,
    ),
  );

  final badgeShape = RoundedRectangleBorder(
    borderRadius: tokens.borderRadiusRibbon,
  );
  final buttonTextStyle = tokens.uiTextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.25,
  );
  final primaryButtonTextStyle = tokens.uiTextStyle(
    fontSize: 13.5,
    fontWeight: FontWeight.w600,
    height: 1.25,
  );
  final secondaryHover = Color.alphaBlend(tokens.hover, tokens.surface);
  final overlays = buildWorkspaceShadOverlayThemes(
    brightness: brightness,
    tokens: tokens,
    textTheme: textTheme,
  );

  return ShadThemeData(
    brightness: brightness,
    colorScheme: scheme,
    radius: tokens.borderRadiusControl,
    textTheme: textTheme,
    decoration: ShadDecoration(
      secondaryBorder: ShadBorder.all(width: 0),
      secondaryFocusedBorder: ShadBorder.all(
        width: 2,
        color: tokens.ring,
        radius: tokens.borderRadiusControl,
        offset: 2,
      ),
    ),
    checkboxTheme: ShadCheckboxTheme(
      color: tokens.action,
      uncheckedColor: tokens.surface,
      decoration: ShadDecoration(
        border: ShadBorder.all(
          width: 1,
          color: tokens.control,
          radius: BorderRadius.circular(6),
        ),
      ),
    ),
    primaryButtonTheme: ShadButtonTheme(
      backgroundColor: tokens.action,
      hoverBackgroundColor: tokens.actionHover,
      foregroundColor: tokens.onAction,
      hoverForegroundColor: tokens.onAction,
      textStyle: primaryButtonTextStyle,
      decoration: ShadDecoration(
        shadows: tokens.shadowSegment,
        border: ShadBorder.all(
          radius: tokens.borderRadiusControl,
          color: tokens.action,
          width: 1,
        ),
      ),
    ),
    secondaryButtonTheme: ShadButtonTheme(
      backgroundColor: tokens.surface,
      hoverBackgroundColor: secondaryHover,
      foregroundColor: tokens.ink,
      hoverForegroundColor: tokens.ink,
      textStyle: buttonTextStyle,
      decoration: ShadDecoration(
        shadows: tokens.shadowSegment,
        border: ShadBorder.all(
          radius: tokens.borderRadiusControl,
          color: tokens.hairline,
          width: 0.5,
        ),
      ),
    ),
    outlineButtonTheme: ShadButtonTheme(
      backgroundColor: tokens.surface,
      hoverBackgroundColor: secondaryHover,
      foregroundColor: tokens.ink,
      hoverForegroundColor: tokens.ink,
      textStyle: buttonTextStyle,
      decoration: ShadDecoration(
        shadows: tokens.shadowSegment,
        border: ShadBorder.all(
          radius: tokens.borderRadiusControl,
          color: tokens.hairline,
          width: 0.5,
        ),
      ),
    ),
    ghostButtonTheme: ShadButtonTheme(
      hoverBackgroundColor: tokens.hover,
      foregroundColor: tokens.ink,
      hoverForegroundColor: tokens.ink,
      textStyle: buttonTextStyle,
      decoration: ShadDecoration(
        border: ShadBorder.all(radius: tokens.borderRadiusControl, width: 0),
      ),
    ),
    destructiveButtonTheme: ShadButtonTheme(
      backgroundColor: tokens.dangerSolid,
      hoverBackgroundColor: Color.alphaBlend(tokens.hover, tokens.dangerSolid),
      foregroundColor: tokens.onDanger,
      hoverForegroundColor: tokens.onDanger,
      textStyle: primaryButtonTextStyle,
      decoration: ShadDecoration(
        border: ShadBorder.all(radius: tokens.borderRadiusControl, width: 0),
      ),
    ),
    buttonSizesTheme: const ShadButtonSizesTheme(
      regular: ShadButtonSizeTheme(
        height: 36,
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      ),
      sm: ShadButtonSizeTheme(
        height: 30,
        padding: EdgeInsets.symmetric(horizontal: 12),
      ),
      lg: ShadButtonSizeTheme(
        height: 46,
        padding: EdgeInsets.symmetric(horizontal: 22, vertical: 10),
      ),
      icon: ShadButtonSizeTheme(
        height: 34,
        width: 34,
        padding: EdgeInsets.zero,
      ),
    ),
    primaryBadgeTheme: ShadBadgeTheme(
      backgroundColor: tokens.accentSoft,
      hoverBackgroundColor: tokens.accentSoft,
      foregroundColor: tokens.accentFg,
      shape: badgeShape.copyWith(side: BorderSide.none),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    ),
    secondaryBadgeTheme: ShadBadgeTheme(
      backgroundColor: tokens.well,
      hoverBackgroundColor: tokens.well,
      foregroundColor: tokens.ink2,
      shape: badgeShape.copyWith(side: BorderSide.none),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    ),
    destructiveBadgeTheme: ShadBadgeTheme(
      backgroundColor: tokens.dangerTint,
      hoverBackgroundColor: tokens.dangerTint,
      foregroundColor: tokens.danger,
      shape: badgeShape.copyWith(side: BorderSide.none),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    ),
    outlineBadgeTheme: ShadBadgeTheme(
      foregroundColor: tokens.ink,
      shape: badgeShape.copyWith(
        side: BorderSide(color: tokens.hairline, width: 0.5),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    ),
    cardTheme: ShadCardTheme(
      backgroundColor: tokens.surface,
      padding: const EdgeInsets.all(18),
      border: ShadBorder.all(color: tokens.hairline, width: 0.5),
      radius: tokens.borderRadiusPanel,
      shadows: tokens.shadowGlass,
    ),
    inputTheme: ShadInputTheme(
      style: textTheme.small.copyWith(
        fontWeight: FontWeight.w400,
        color: tokens.ink,
      ),
      placeholderStyle: textTheme.small.copyWith(
        fontWeight: FontWeight.w400,
        color: tokens.ink3,
      ),
      cursorColor: tokens.accent,
      decoration: ShadDecoration(
        color: tokens.surface,
        border: ShadBorder.all(
          width: 1,
          color: tokens.lineStrong,
          radius: tokens.borderRadiusControl,
        ),
        focusedBorder: ShadBorder.all(
          width: 1,
          color: tokens.accent,
          radius: tokens.borderRadiusControl,
        ),
        secondaryFocusedBorder: ShadBorder.all(
          width: 2,
          color: tokens.ring,
          radius: tokens.borderRadiusControl,
          offset: 1,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    ),
    textareaTheme: ShadTextareaTheme(
      style: textTheme.small.copyWith(
        fontWeight: FontWeight.w400,
        height: 1.55,
        color: tokens.ink,
      ),
      placeholderStyle: textTheme.small.copyWith(
        fontWeight: FontWeight.w400,
        color: tokens.ink3,
      ),
      decoration: ShadDecoration(
        color: tokens.surface,
        border: ShadBorder.all(
          width: 1,
          color: tokens.lineStrong,
          radius: tokens.borderRadiusTile,
        ),
        focusedBorder: ShadBorder.all(
          width: 1,
          color: tokens.accent,
          radius: tokens.borderRadiusTile,
        ),
        secondaryFocusedBorder: ShadBorder.all(
          width: 2,
          color: tokens.ring,
          radius: tokens.borderRadiusTile,
          offset: 1,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    ),
    tooltipTheme: overlays.tooltipTheme,
    selectTheme: overlays.selectTheme,
    optionTheme: overlays.optionTheme,
    popoverTheme: overlays.popoverTheme,
    primaryDialogTheme: overlays.primaryDialogTheme,
    alertDialogTheme: overlays.alertDialogTheme,
    sheetTheme: overlays.sheetTheme,
    tabsTheme: overlays.tabsTheme,
    accordionTheme: overlays.accordionTheme,
    separatorTheme: overlays.separatorTheme,
    resizableTheme: overlays.resizableTheme,
    sonnerTheme: overlays.sonnerTheme,
    primaryToastTheme: overlays.primaryToastTheme,
    destructiveToastTheme: overlays.destructiveToastTheme,
    contextMenuTheme: overlays.contextMenuTheme,
    switchTheme: overlays.switchTheme,
  );
}

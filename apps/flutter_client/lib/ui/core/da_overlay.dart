// Shares Flutter Material primitives with workspace screens and dialog helpers.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'da_motion.dart';
import 'da_tokens.dart';

/// Resolves the subtle `0.5px` Native overlay perimeter rim so popups, sheets,
/// dialogs, and floating toasts remain cleanly edged on both warm-white
/// reading sheets and dark graphite surfaces.
Color daOverlayRimColor(DaTokens da) => da.brightness == Brightness.dark
    ? da.rimFlat
    : Color.alphaBlend(da.hairline.withValues(alpha: 0.65), da.rimFlat);

/// Standard Native `36×5px` pill grabber bar placed at the top of bottom
/// sheets (`DESIGN.md` §4 Sheets).
class DaSheetGrabber extends StatelessWidget {
  const DaSheetGrabber({
    super.key,
    this.margin = const EdgeInsets.only(top: 10, bottom: 8),
  });

  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Center(
      child: Container(
        width: 36,
        height: 5,
        margin: margin,
        decoration: BoxDecoration(
          color: da.ink3,
          borderRadius: da.borderRadiusFull,
        ),
      ),
    );
  }
}

/// Opens a Native modal bottom sheet with `28px` top continuous corners,
/// opaque WebView-safe [DaTokens.readingSurfaceSolid], `0.5px` top rim, and
/// [DaTokens.scrim] barrier.
Future<T?> showDaBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useRootNavigator = true,
  bool useSafeArea = true,
  bool showDragHandle = false,
  BoxConstraints? constraints,
}) {
  final da = context.da;
  final reduced = DaMotion.isReduced(context);
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useSafeArea: useSafeArea,
    showDragHandle: showDragHandle,
    sheetAnimationStyle: reduced
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: DaMotion.navPill,
            reverseDuration: DaMotion.crossFade,
            curve: DaMotion.easeOut,
            reverseCurve: DaMotion.easeIn,
          ),
    backgroundColor: da.readingSurfaceSolid,
    barrierColor: da.scrim,
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    constraints: constraints,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(da.radiusHeroPanel),
      ),
      side: BorderSide(color: daOverlayRimColor(da), width: 0.5),
    ),
    builder: builder,
  );
}

/// Opens a modal dialog with the Native [DaTokens.scrim] backdrop and crisp
/// Native scale (`0.96 -> 1.0`) + fade (`200ms` enter / `140ms` exit).
///
/// Set [containsPlatformView] to `true` whenever the dialog hosts an
/// `EditorView`, `HtmlRuntimePreview`, `DrawioDialog`, or `WebViewWidget` so
/// the platform view is NEVER wrapped in `FadeTransition`, `ScaleTransition`,
/// or `Transform` animations.
Future<T?> showDaDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
  bool useSafeArea = true,
  bool containsPlatformView = false,
  RouteSettings? routeSettings,
}) {
  final da = context.da;
  final reduced = DaMotion.isReduced(context);
  final animate = !containsPlatformView && !reduced;
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final barrierLabel = Localizations.of<MaterialLocalizations>(
    context,
    MaterialLocalizations,
  )?.modalBarrierDismissLabel;

  return navigator.push<T>(
    _DaDialogRoute<T>(
      animate ? DaMotion.overlay : Duration.zero,
      barrierDismissible: barrierDismissible,
      barrierColor: da.scrim,
      barrierLabel: barrierLabel,
      settings: routeSettings,
      transitionDuration: animate ? DaMotion.view : Duration.zero,
      pageBuilder: (routeContext, _, _) {
        final content = Builder(builder: builder);
        return themes.wrap(useSafeArea ? SafeArea(child: content) : content);
      },
    ),
  );
}

class _DaDialogRoute<T> extends RawDialogRoute<T> {
  _DaDialogRoute(
    this._reverseTransitionDuration, {
    required super.pageBuilder,
    required super.transitionDuration,
    super.barrierDismissible,
    super.barrierColor,
    super.barrierLabel,
    super.settings,
  });

  final Duration _reverseTransitionDuration;
  CurvedAnimation? _progress;
  bool _skipMotion = false;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (transitionDuration == Duration.zero) return child;
    // Keep the subtree mounted if the system preference changes mid-flight.
    // The next dialog will read the current preference on open.
    _skipMotion = _skipMotion || DaMotion.isReduced(context);
    final progress = _skipMotion
        ? kAlwaysCompleteAnimation
        : _progress ??= CurvedAnimation(
            parent: animation,
            curve: DaMotion.easeOut,
            reverseCurve: DaMotion.easeIn,
          );
    final t = progress.value;
    return FadeTransition(
      opacity: progress,
      child: Transform.translate(
        offset: Offset(0, 6 * (1 - t)),
        child: Transform.scale(scale: 0.96 + 0.04 * t, child: child),
      ),
    );
  }

  @override
  void dispose() {
    _progress?.dispose();
    super.dispose();
  }

  @override
  Duration get reverseTransitionDuration => _reverseTransitionDuration;
}

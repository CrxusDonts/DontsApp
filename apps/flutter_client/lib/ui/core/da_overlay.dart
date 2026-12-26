// Shares Flutter Material primitives with workspace screens and dialog helpers.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'da_motion.dart';
import 'da_shad_theme.dart';
import 'da_tokens.dart';

/// Hides an open [ShadPopoverController] safely, deferring to a microtask
/// when called during a widget-tree build or teardown phase so `ShadPopover`
/// never throws `setState() called during build`.
void hideShadPopoverSafely(
  ShadPopoverController controller, {
  required bool Function() isMounted,
  bool defer = true,
}) {
  if (!controller.isOpen) return;
  final phase = SchedulerBinding.instance.schedulerPhase;
  if (!defer &&
      (phase == SchedulerPhase.idle ||
          phase == SchedulerPhase.postFrameCallbacks)) {
    controller.hide();
    return;
  }
  Future.microtask(() {
    if (isMounted() && controller.isOpen) {
      controller.hide();
    }
  });
}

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
            duration: DaMotion.fluidDuration,
            reverseDuration: DaMotion.fadeOverlay,
            curve: DaMotion.fluidCurve,
            reverseCurve: DaMotion.tactileCurve,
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
    builder: (context) => _SheetMotion(child: Builder(builder: builder)),
  );
}

/// A sheet route normally snapshots the preference once at push. Its own
/// controller remains owned by Flutter, including any interactive drag.
class _SheetMotion extends StatefulWidget {
  const _SheetMotion({required this.child});
  final Widget child;

  @override
  State<_SheetMotion> createState() => _SheetMotionState();
}

class _SheetMotionState extends State<_SheetMotion> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = DaMotion.isReduced(context);
    final controller = context
        .findAncestorWidgetOfExactType<BottomSheet>()
        ?.animationController;
    if (controller == null) return;
    controller.duration = reduced ? Duration.zero : DaMotion.fluidDuration;
    controller.reverseDuration = reduced ? Duration.zero : DaMotion.fadeOverlay;
    if (!reduced || !controller.isAnimating) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !controller.isAnimating || !DaMotion.isReduced(context)) {
        return;
      }
      controller.value = controller.status == AnimationStatus.reverse ? 0 : 1;
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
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
      animate ? DaMotion.fadeOverlay : Duration.zero,
      barrierDismissible: barrierDismissible,
      barrierColor: da.scrim,
      barrierLabel: barrierLabel,
      settings: routeSettings,
      transitionDuration: animate ? DaMotion.snappyDuration : Duration.zero,
      pageBuilder: (routeContext, _, _) {
        final content = Builder(builder: builder);
        return themes.wrap(useSafeArea ? SafeArea(child: content) : content);
      },
    ),
  );
}

/// Keep both actions together and allow natural wrapping for large text.
Future<bool?> showDaConfirmation(
  BuildContext context, {
  required String title,
  required String description,
  required String action,
  String cancel = '取消',
  bool destructive = false,
}) => showDaDialog<bool>(
  context: context,
  builder: (dialogContext) => ensureDaShadTheme(
    dialogContext,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: ShadDialog.alert(
        title: Text(title),
        description: Text(description),
        actions: [
          OverflowBar(
            spacing: 10,
            overflowSpacing: 8,
            alignment: MainAxisAlignment.end,
            overflowAlignment: OverflowBarAlignment.end,
            children: [
              ShadButton.outline(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(cancel),
              ),
              if (destructive)
                ShadButton.destructive(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(action),
                )
              else
                ShadButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(action),
                ),
            ],
          ),
        ],
      ),
    ),
  ),
);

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
    if (_skipMotion) controller?.reverseDuration = Duration.zero;
    final progress = _skipMotion
        ? kAlwaysCompleteAnimation
        : _progress ??= CurvedAnimation(
            parent: animation,
            curve: DaMotion.snappyCurve,
            reverseCurve: DaMotion.tactileCurve,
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

/// Native wrapper around [PopupMenuButton] that opens menus on the root
/// navigator by default (`useRootNavigator: true`) so its barrier covers the
/// outer shell sidebar and rail, and automatically closes orphaned popup menu
/// routes if the anchor widget disposes mid-navigation.
class DaPopupMenuButton<T> extends StatefulWidget {
  const DaPopupMenuButton({
    super.key,
    required this.itemBuilder,
    this.initialValue,
    this.onOpened,
    this.onSelected,
    this.onCanceled,
    this.tooltip,
    this.elevation,
    this.shadowColor,
    this.surfaceTintColor,
    this.padding = const EdgeInsets.all(8.0),
    this.menuPadding,
    this.child,
    this.borderRadius,
    this.splashRadius,
    this.icon,
    this.iconSize,
    this.offset = Offset.zero,
    this.enabled = true,
    this.shape,
    this.color,
    this.iconColor,
    this.enableFeedback,
    this.constraints,
    this.position,
    this.clipBehavior = Clip.none,
    this.useRootNavigator = true,
    this.popUpAnimationStyle,
    this.routeSettings,
    this.style,
    this.requestFocus,
  }) : assert(
         !(child != null && icon != null),
         'You can only pass [child] or [icon], not both.',
       );

  final PopupMenuItemBuilder<T> itemBuilder;
  final T? initialValue;
  final VoidCallback? onOpened;
  final PopupMenuItemSelected<T>? onSelected;
  final PopupMenuCanceled? onCanceled;
  final String? tooltip;
  final double? elevation;
  final Color? shadowColor;
  final Color? surfaceTintColor;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? menuPadding;
  final Widget? child;
  final BorderRadius? borderRadius;
  final double? splashRadius;
  final Widget? icon;
  final double? iconSize;
  final Offset offset;
  final bool enabled;
  final ShapeBorder? shape;
  final Color? color;
  final Color? iconColor;
  final bool? enableFeedback;
  final BoxConstraints? constraints;
  final PopupMenuPosition? position;
  final Clip clipBehavior;
  final bool useRootNavigator;
  final AnimationStyle? popUpAnimationStyle;
  final RouteSettings? routeSettings;
  final ButtonStyle? style;
  final bool? requestFocus;

  @override
  State<DaPopupMenuButton<T>> createState() => _DaPopupMenuButtonState<T>();
}

class _DaPopupMenuButtonState<T> extends State<DaPopupMenuButton<T>> {
  bool _menuOpen = false;
  NavigatorState? _openNavigator;

  void _handleOpened() {
    _menuOpen = true;
    _openNavigator = Navigator.of(
      context,
      rootNavigator: widget.useRootNavigator,
    );
    widget.onOpened?.call();
  }

  void _handleSelected(T value) {
    _menuOpen = false;
    _openNavigator = null;
    if (!mounted) return;
    widget.onSelected?.call(value);
  }

  void _handleCanceled() {
    _menuOpen = false;
    _openNavigator = null;
    if (!mounted) return;
    widget.onCanceled?.call();
  }

  @override
  void dispose() {
    if (_menuOpen && _openNavigator != null) {
      final nav = _openNavigator!;
      _menuOpen = false;
      _openNavigator = null;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!nav.mounted) return;
        nav.popUntil(
          (route) =>
              route is! PopupRoute ||
              route is RawDialogRoute ||
              route is ModalBottomSheetRoute,
        );
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<T>(
      itemBuilder: widget.itemBuilder,
      initialValue: widget.initialValue,
      onOpened: _handleOpened,
      onSelected: _handleSelected,
      onCanceled: _handleCanceled,
      tooltip: widget.tooltip,
      elevation: widget.elevation,
      shadowColor: widget.shadowColor,
      surfaceTintColor: widget.surfaceTintColor,
      padding: widget.padding,
      menuPadding: widget.menuPadding,
      borderRadius: widget.borderRadius,
      splashRadius: widget.splashRadius,
      icon: widget.icon,
      iconSize: widget.iconSize,
      offset: widget.offset,
      enabled: widget.enabled,
      shape: widget.shape,
      color: widget.color,
      iconColor: widget.iconColor,
      enableFeedback: widget.enableFeedback,
      constraints: widget.constraints,
      position: widget.position,
      clipBehavior: widget.clipBehavior,
      useRootNavigator: widget.useRootNavigator,
      popUpAnimationStyle: widget.popUpAnimationStyle,
      routeSettings: widget.routeSettings,
      style: widget.style,
      requestFocus: widget.requestFocus,
      child: widget.child,
    );
  }
}

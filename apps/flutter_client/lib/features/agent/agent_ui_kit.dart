import 'dart:math' as math;

// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../app/workspace_theme.dart';
import '../../ui/core/ui_core.dart';
import 'agent_mobile_layout.dart';

export '../../app/workspace_theme.dart' show ensureDaShadTheme;
export 'agent_citations.dart';
export 'agent_markdown_view.dart';
export 'agent_status_meta.dart';
export 'agent_soft_theme.dart';

Future<bool?> confirmAgentSettingsDiscard(
  BuildContext context, {
  required bool pending,
}) => showDaConfirmation(
  context,
  title: pending ? '保存尚未确认' : '放弃本次编辑？',
  description: pending ? '关闭后请在模型服务中核对保存结果。' : '关闭后将丢失尚未保存的修改。',
  action: '关闭编辑',
  cancel: '继续编辑',
  destructive: true,
);

/// 触屏和窄窗口使用底部面板，桌面使用居中对话框。
Future<T?> showAgentAdaptiveSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  String? title,
  Widget? headerTrailing,
  double maxDialogWidth = 480,
  double maxDialogHeight = 580,
  double maxSheetHeightFactor = 0.88,
  EdgeInsetsGeometry contentPadding = const EdgeInsets.fromLTRB(16, 8, 16, 16),
  bool barrierDismissible = true,
  bool scrollable = false,
}) {
  final compact = agentUsesTouchUi(context) || isCompactViewport(context);
  if (compact) {
    return showDaBottomSheet<T>(
      context: context,
      isDismissible: barrierDismissible,
      enableDrag: barrierDismissible,
      builder: (sheetContext) {
        final da = sheetContext.da;
        final size = MediaQuery.sizeOf(sheetContext);
        final viewInsets = MediaQuery.viewInsetsOf(sheetContext);
        final body = Padding(
          padding: contentPadding,
          child: builder(sheetContext),
        );
        return ensureDaShadTheme(
          sheetContext,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.only(bottom: viewInsets.bottom),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight:
                      (size.height - viewInsets.bottom) * maxSheetHeightFactor,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const DaSheetGrabber(),
                    if (title != null || headerTrailing != null) ...<Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 2, 12, 10),
                        child: Row(
                          children: <Widget>[
                            if (title != null)
                              Expanded(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: da.uiTextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w500,
                                    color: da.ink,
                                  ),
                                ),
                              )
                            else
                              const Spacer(),
                            ?headerTrailing,
                          ],
                        ),
                      ),
                      Divider(height: 0.5, thickness: 0.5, color: da.hairline),
                    ],
                    Flexible(
                      fit: FlexFit.loose,
                      child: scrollable
                          ? SingleChildScrollView(child: body)
                          : body,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
  return showDaDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (dialogContext) {
      final da = dialogContext.da;
      final viewport = MediaQuery.sizeOf(dialogContext);
      final body = Padding(
        padding: contentPadding,
        child: builder(dialogContext),
      );
      return ensureDaShadTheme(
        dialogContext,
        child: Dialog(
          backgroundColor: da.readingSurfaceSolid,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: da.borderRadiusHeroPanel,
            side: BorderSide(color: da.rimFlat, width: 0.5),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.min(viewport.width - 24, maxDialogWidth),
              maxHeight: math.min(viewport.height * 0.86, maxDialogHeight),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (title != null || headerTrailing != null) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 14, 12),
                    child: Row(
                      children: <Widget>[
                        if (title != null)
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: da.uiTextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                color: da.ink,
                              ),
                            ),
                          )
                        else
                          const Spacer(),
                        ?headerTrailing,
                      ],
                    ),
                  ),
                  Divider(height: 0.5, thickness: 0.5, color: da.hairline),
                ],
                Flexible(
                  fit: FlexFit.loose,
                  child: scrollable ? SingleChildScrollView(child: body) : body,
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Realistic conversation-shaped skeleton (right-aligned user prompt bubble +
/// left-aligned assistant answer lines) shown while switching conversations.
class AgentConversationSkeleton extends StatelessWidget {
  const AgentConversationSkeleton({super.key, this.maxContentWidth = 960.0});

  final double maxContentWidth;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxContentWidth),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
          child: DaSkeleton(
            enabled: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    width: 240,
                    height: 38,
                    decoration: BoxDecoration(
                      color: da.well,
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Container(
                  height: 14,
                  width: 180,
                  decoration: BoxDecoration(
                    color: da.well,
                    borderRadius: da.borderRadiusRibbon,
                  ),
                ),
                const SizedBox(height: 12),
                for (final factor in const <double>[
                  1.0,
                  0.92,
                  0.78,
                ]) ...<Widget>[
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: factor,
                    child: Container(
                      height: 13,
                      decoration: BoxDecoration(
                        color: da.well,
                        borderRadius: da.borderRadiusRibbon,
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                ],
                const SizedBox(height: 10),
                Container(
                  height: 88,
                  decoration: BoxDecoration(
                    color: da.well,
                    borderRadius: da.borderRadiusTile,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Quiet Native skeleton block replacing jarring linear progress bars.
class AgentLoadingPlaceholder extends StatelessWidget {
  const AgentLoadingPlaceholder({
    super.key,
    this.lines = 2,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
  });

  final int lines;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Padding(
      padding: padding,
      child: DaSkeleton(
        enabled: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (var i = 0; i < lines; i++) ...<Widget>[
              Container(
                height: 12,
                width: i == lines - 1 ? 140 : double.infinity,
                decoration: BoxDecoration(
                  color: da.well,
                  borderRadius: da.borderRadiusRibbon,
                ),
              ),
              if (i < lines - 1) const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }
}

class AgentMenuOption extends StatelessWidget {
  const AgentMenuOption({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.detail,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final compact = agentUsesTouchUi(context) || isCompactViewport(context);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? da.well : Colors.transparent,
        borderRadius: da.borderRadiusRibbon,
        child: InkWell(
          onTap: onTap,
          borderRadius: da.borderRadiusRibbon,
          child: Container(
            constraints: BoxConstraints(minHeight: compact ? 44 : 34),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: selected ? da.accentFg : da.ink2),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: da.uiTextStyle(
                          fontSize: 13,
                          fontWeight: selected
                              ? FontWeight.w500
                              : FontWeight.w400,
                          color: onTap == null ? da.ink2 : da.ink,
                        ),
                      ),
                      if (detail != null)
                        Text(
                          detail!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: da.uiTextStyle(fontSize: 11.5, color: da.ink2),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (selected)
                  Icon(LucideIcons.check, size: 14, color: da.accentFg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 流式状态文字仅在允许持续动画时高亮。
///
/// Strictly guarded by [DaMotion.shouldAnimateAmbient]: degrades to plain
/// static [Text] with zero active tickers under reduced motion or
/// `DaMotion.disableContinuousAnimations = true` so `pumpAndSettle()` never
/// hangs.
class DaTextShimmer extends StatefulWidget {
  const DaTextShimmer({
    super.key,
    required this.text,
    this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.active = true,
    this.duration = DaMotion.skeletonPulse,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow overflow;
  final bool active;
  final Duration duration;

  @override
  State<DaTextShimmer> createState() => _DaTextShimmerState();
}

class _DaTextShimmerState extends State<DaTextShimmer>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _animating = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant DaTextShimmer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.duration != widget.duration) {
      if (_controller != null && oldWidget.duration != widget.duration) {
        _controller!.duration = widget.duration;
      }
      _syncController();
    }
  }

  void _syncController() {
    final animate = widget.active && DaMotion.shouldAnimateAmbient(context);
    _animating = animate;
    if (animate) {
      final controller = _controller ??= AnimationController(
        vsync: this,
        duration: widget.duration,
      );
      if (!controller.isAnimating) {
        controller.repeat();
      }
    } else {
      _controller?.stop(canceled: true);
      _controller?.reset();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final resolvedStyle =
        widget.style ?? da.uiTextStyle(fontSize: 12, color: da.fgMuted);
    final child = Text(
      widget.text,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      style: resolvedStyle,
    );
    final controller = _controller;
    if (!_animating || controller == null) {
      return child;
    }
    final baseColor = resolvedStyle.color ?? da.fgMuted;
    final highlightColor = Color.lerp(baseColor, da.ink, 0.78) ?? da.ink;
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, inner) {
        final sweep = -0.6 + controller.value * 2.2;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            stops: <double>[
              (sweep - 0.25).clamp(0.0, 1.0),
              sweep.clamp(0.0, 1.0),
              (sweep + 0.25).clamp(0.0, 1.0),
            ],
            colors: <Color>[baseColor, highlightColor, baseColor],
          ).createShader(bounds),
          child: inner,
        );
      },
    );
  }
}

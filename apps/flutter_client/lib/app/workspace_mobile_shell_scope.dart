// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../data/api_client.dart';
import '../ui/core/ui_core.dart';
import 'responsive_layout.dart';
import 'workspace_account_avatar.dart';

/// Height of the slim zero-bottom-bar mobile top bar (`48dp`).
const double kWorkspaceMobileTopBarHeight = 48.0;

/// Height of the centered frosted-glass 4-segment capsule inside [WorkspaceMobileTopBar].
const double kWorkspaceMobileTopCapsuleHeight = 36.0;

/// Diameter of the warm-glow mobile floating action button (`52dp`).
const double kWorkspaceMobileFabSize = 52.0;

/// Ordered primary mobile destinations (`Agent · 收集 · 文档 · 订阅`).
const List<(String, String, IconData, String)> workspaceMobilePrimaryTabs =
    <(String, String, IconData, String)>[
      ('/agent', 'Agent', LucideIcons.sparkles, 'mobile-top-nav-agent'),
      ('/captures', '收集', LucideIcons.inbox, 'mobile-top-nav-captures'),
      ('/documents', '文档', LucideIcons.fileText, 'mobile-top-nav-documents'),
      ('/subscriptions', '订阅', LucideIcons.rss, 'mobile-top-nav-subscriptions'),
    ];

/// Exposes mobile & wide-foldable shell state and shell-level actions to child
/// workspace routes without coupling features directly to `DontsApp`.
class WorkspaceMobileShellScope extends InheritedWidget {
  const WorkspaceMobileShellScope({
    super.key,
    required this.mode,
    required this.isMobile,
    required this.currentPath,
    required this.captureCount,
    required this.agentHasAttention,
    required this.username,
    this.api,
    this.avatarAssetId,
    required this.onNavigate,
    required this.onSearch,
    required this.onOpenAccountSheet,
    required this.onOpenQuickCapture,
    required this.onBackToPrimary,
    required super.child,
  });

  final WorkspaceViewportMode mode;
  final bool isMobile;
  final String currentPath;
  final int captureCount;
  final bool agentHasAttention;
  final String username;
  final ApiClient? api;
  final String? avatarAssetId;
  final ValueChanged<String> onNavigate;
  final VoidCallback onSearch;
  final VoidCallback onOpenAccountSheet;
  final VoidCallback onOpenQuickCapture;
  final VoidCallback onBackToPrimary;

  static WorkspaceMobileShellScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WorkspaceMobileShellScope>();

  static WorkspaceMobileShellScope of(BuildContext context) {
    final scope = maybeOf(context);
    assert(scope != null, 'No WorkspaceMobileShellScope found in context.');
    return scope!;
  }

  @override
  bool updateShouldNotify(covariant WorkspaceMobileShellScope oldWidget) =>
      mode != oldWidget.mode ||
      isMobile != oldWidget.isMobile ||
      currentPath != oldWidget.currentPath ||
      captureCount != oldWidget.captureCount ||
      agentHasAttention != oldWidget.agentHasAttention ||
      username != oldWidget.username ||
      api != oldWidget.api ||
      avatarAssetId != oldWidget.avatarAssetId;
}

/// 48dp zero-bottom-bar mobile primary top bar:
/// - Optional 40x40 [leading] control (e.g. session drawer `[≡]` or search `[🔍]`)
/// - Centered 36dp frosted-glass 4-segment capsule (`Agent | 收集 | 文档 | 订阅`) using
///   [DaSlidingTrack] + `well` active pill + amber icon/label (`DESIGN.md` Hard
///   Rules) + attention/capture dots + horizontal swipe gesture
/// - Trailing 40x40 circular avatar button opening the mobile account sheet.
class WorkspaceMobileTopBar extends StatefulWidget {
  const WorkspaceMobileTopBar({
    super.key,
    this.leading,
    this.currentPath,
    this.captureCount,
    this.agentHasAttention,
    this.username,
    this.api,
    this.avatarAssetId,
    this.onNavigate,
    this.onOpenAccountSheet,
    this.enableBlur = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
  });

  final Widget? leading;
  final String? currentPath;
  final int? captureCount;
  final bool? agentHasAttention;
  final String? username;
  final ApiClient? api;
  final String? avatarAssetId;
  final ValueChanged<String>? onNavigate;
  final VoidCallback? onOpenAccountSheet;
  final bool enableBlur;
  final EdgeInsetsGeometry padding;

  @override
  State<WorkspaceMobileTopBar> createState() => _WorkspaceMobileTopBarState();
}

class _WorkspaceMobileTopBarState extends State<WorkspaceMobileTopBar> {
  double _swipeDelta = 0.0;

  void _switchByDelta(
    int delta, {
    required int currentIndex,
    required ValueChanged<String>? onNavigate,
  }) {
    if (onNavigate == null || currentIndex < 0) return;
    final nextIndex = (currentIndex + delta).clamp(
      0,
      workspaceMobilePrimaryTabs.length - 1,
    );
    if (nextIndex == currentIndex) return;
    onNavigate(workspaceMobilePrimaryTabs[nextIndex].$1);
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final scope = WorkspaceMobileShellScope.maybeOf(context);
    final currentPath = widget.currentPath ?? scope?.currentPath ?? '/agent';
    final captureCount = widget.captureCount ?? scope?.captureCount ?? 0;
    final agentHasAttention =
        widget.agentHasAttention ?? scope?.agentHasAttention ?? false;
    final username = widget.username ?? scope?.username ?? '';
    final api = widget.api ?? scope?.api;
    final avatarAssetId = widget.avatarAssetId ?? scope?.avatarAssetId;
    final onNavigate = widget.onNavigate ?? scope?.onNavigate;
    final onOpenAccountSheet =
        widget.onOpenAccountSheet ?? scope?.onOpenAccountSheet;

    final selectedIndex = workspaceMobilePrimaryTabs.indexWhere(
      (item) => item.$1 == currentPath,
    );
    final avatarGlyph = _avatarInitial(username);

    return SizedBox(
      height: kWorkspaceMobileTopBarHeight,
      child: Padding(
        padding: widget.padding,
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 40,
              height: 40,
              child: widget.leading == null
                  ? null
                  : Center(child: widget.leading),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 236),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final painter = TextPainter(
                        textDirection: Directionality.of(context),
                        textScaler: MediaQuery.textScalerOf(context),
                        text: TextSpan(
                          text: 'Agent',
                          style: da.uiTextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )..layout();
                      final iconOnly =
                          (painter.width + 14) *
                              workspaceMobilePrimaryTabs.length >
                          constraints.maxWidth - 6;
                      painter.dispose();
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart: (_) => _swipeDelta = 0.0,
                        onHorizontalDragUpdate: (details) {
                          _swipeDelta += details.delta.dx;
                        },
                        onHorizontalDragCancel: () => _swipeDelta = 0.0,
                        onHorizontalDragEnd: (details) {
                          final velocity = details.primaryVelocity ?? 0.0;
                          final delta = _swipeDelta;
                          _swipeDelta = 0.0;
                          if (velocity < -120 || delta <= -28) {
                            _switchByDelta(
                              1,
                              currentIndex: selectedIndex,
                              onNavigate: onNavigate,
                            );
                          } else if (velocity > 120 || delta >= 28) {
                            _switchByDelta(
                              -1,
                              currentIndex: selectedIndex,
                              onNavigate: onNavigate,
                            );
                          }
                        },
                        child: DaGlassCapsule(
                          key: const ValueKey('mobile-top-nav-capsule'),
                          material: DaGlassMaterial.chrome,
                          height: kWorkspaceMobileTopCapsuleHeight,
                          padding: const EdgeInsets.all(3),
                          enableBlur: widget.enableBlur,
                          child: DaSlidingTrack(
                            selectedIndex: selectedIndex,
                            expand: true,
                            duration: DaMotion.navPill,
                            curve: DaMotion.easeOut,
                            thumb: DecoratedBox(
                              key: const ValueKey('mobile-top-nav-active-pill'),
                              decoration: BoxDecoration(
                                color: da.well,
                                borderRadius: da.borderRadiusFull,
                              ),
                            ),
                            children: <Widget>[
                              for (final (route, label, icon, keyName)
                                  in workspaceMobilePrimaryTabs)
                                _TopNavSegment(
                                  key: ValueKey(keyName),
                                  label: label,
                                  icon: icon,
                                  selected: currentPath == route,
                                  iconOnly: iconOnly,
                                  showDot:
                                      (route == '/captures' &&
                                          captureCount > 0) ||
                                      (route == '/agent' && agentHasAttention),
                                  dotKey: route == '/captures'
                                      ? const ValueKey(
                                          'mobile-top-nav-captures-dot',
                                        )
                                      : route == '/agent'
                                      ? const ValueKey(
                                          'mobile-top-nav-agent-dot',
                                        )
                                      : null,
                                  onTap: () => onNavigate?.call(route),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            DaGlassCircleButton(
              key: const ValueKey('mobile-top-bar-avatar'),
              tooltip: '账号与工具',
              semanticLabel: '账号与工具',
              size: 40,
              iconSize: 18,
              enableBlur: widget.enableBlur,
              onPressed: onOpenAccountSheet,
              child:
                  api != null &&
                      avatarAssetId != null &&
                      avatarAssetId.isNotEmpty
                  ? WorkspaceAccountAvatar(
                      api: api,
                      displayName: username,
                      avatarAssetId: avatarAssetId,
                      size: 32,
                      fontSize: 13,
                    )
                  : avatarGlyph != null
                  ? Text(
                      avatarGlyph,
                      style: da.uiTextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        height: 1.0,
                        color: da.ink,
                      ),
                    )
                  : Icon(LucideIcons.user, size: 17, color: da.ink),
            ),
          ],
        ),
      ),
    );
  }
}

/// 52dp warm-glow circular `+` floating action button tucked neatly
/// bottom-right above `SafeArea.bottom`.
class WorkspaceMobileFab extends StatelessWidget {
  const WorkspaceMobileFab({
    super.key,
    this.onPressed,
    this.icon = LucideIcons.plus,
    this.tooltip = '随手记',
    this.semanticLabel,
    this.buttonKey,
    this.padding = const EdgeInsets.fromLTRB(0, 0, 16, 16),
    this.alignBottomRight = true,
  });

  final VoidCallback? onPressed;
  final IconData icon;
  final String tooltip;
  final String? semanticLabel;
  final Key? buttonKey;
  final EdgeInsetsGeometry padding;
  final bool alignBottomRight;

  @override
  Widget build(BuildContext context) {
    final effectiveOnPressed =
        onPressed ??
        WorkspaceMobileShellScope.maybeOf(context)?.onOpenQuickCapture;
    final button = SafeArea(
      top: false,
      left: false,
      child: Padding(
        padding: padding,
        child: DaGlassCircleButton(
          key: buttonKey ?? const ValueKey('mobile-floating-fab'),
          tooltip: tooltip,
          semanticLabel: semanticLabel ?? tooltip,
          icon: icon,
          size: kWorkspaceMobileFabSize,
          iconSize: 22,
          glow: true,
          enableBlur: false,
          onPressed: effectiveOnPressed,
        ),
      ),
    );
    if (!alignBottomRight) return button;
    return Align(alignment: Alignment.bottomRight, child: button);
  }
}

class _TopNavSegment extends StatefulWidget {
  const _TopNavSegment({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.iconOnly,
    required this.showDot,
    required this.onTap,
    this.dotKey,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool iconOnly;
  final bool showDot;
  final Key? dotKey;
  final VoidCallback onTap;

  @override
  State<_TopNavSegment> createState() => _TopNavSegmentState();
}

class _TopNavSegmentState extends State<_TopNavSegment> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final fg = widget.selected ? da.amber : da.ink2;
    final reduced = DaMotion.isReduced(context);

    final content = TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: fg),
      duration: DaMotion.navPillOf(context),
      curve: DaMotion.easeOut,
      builder: (context, animatedColor, _) {
        final resolvedFg = animatedColor ?? fg;
        return Center(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (widget.iconOnly)
                Icon(widget.icon, size: 17, color: resolvedFg)
              else
                Text(
                  widget.label,
                  maxLines: 1,
                  style: da.uiTextStyle(
                    fontSize: 12.5,
                    fontWeight: widget.selected
                        ? FontWeight.w600
                        : FontWeight.w500,
                    height: 1.2,
                    color: resolvedFg,
                  ),
                ),
              if (widget.showDot)
                Positioned(
                  right: -6,
                  top: -1,
                  child: SizedBox.square(
                    key: widget.dotKey,
                    dimension: 5.5,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: da.amber,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: reduced
            ? content
            : AnimatedScale(
                scale: _pressed ? 0.96 : 1.0,
                duration: DaMotion.pressOf(context),
                curve: DaMotion.curve,
                child: AnimatedOpacity(
                  opacity: _pressed ? 0.72 : 1.0,
                  duration: DaMotion.pressOf(context),
                  curve: DaMotion.curve,
                  child: content,
                ),
              ),
      ),
    );
  }
}

String? _avatarInitial(String username) {
  final trimmed = username.trim();
  if (trimmed.isEmpty) return null;
  return String.fromCharCode(trimmed.runes.first).toUpperCase();
}

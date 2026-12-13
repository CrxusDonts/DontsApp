// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../ui/core/ui_core.dart';
import 'workspace_navigation.dart';

/// Iconic Native floating mobile bottom bar (`DESIGN.md` §4):
/// - Left: 62px floating frosted-glass capsule (`首页 / 收集箱 / Agent`) with
///   inset `well` active pill and amber selected icon + 10px/w600 label.
/// - Right (10px gap): detached 62px floating glass circle (Search by default,
///   or custom [trailingAction] such as Glow `+` on `/captures`).
class WorkspaceMobileBottomNav extends StatelessWidget {
  const WorkspaceMobileBottomNav({
    super.key,
    required this.currentPath,
    required this.onSelect,
    required this.onSearch,
    this.captureCount = 0,
    this.agentHasAttention = false,
    this.trailingAction,
    this.enableBlur = true,
    this.showBottomScrim = false,
  });

  final String currentPath;
  final ValueChanged<String> onSelect;
  final VoidCallback onSearch;
  final int captureCount;
  final bool agentHasAttention;
  final WorkspaceMobileTrailingAction? trailingAction;
  final bool enableBlur;
  final bool showBottomScrim;

  static const _destinations = <(String, String, IconData, String)>[
    ('/documents', '首页', LucideIcons.house, 'mobile-nav-documents'),
    ('/captures', '收集箱', LucideIcons.inbox, 'mobile-nav-captures'),
    ('/agent', 'Agent', LucideIcons.sparkles, 'mobile-nav-agent'),
  ];

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final trailing = trailingAction;

    final barRow = SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 390),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: DaGlassCapsule(
                    key: const ValueKey('mobile-nav-capsule'),
                    material: DaGlassMaterial.chrome,
                    height: kWorkspaceMobileBottomNavHeight,
                    padding: const EdgeInsets.all(4),
                    enableBlur: enableBlur,
                    child: DaSlidingTrack(
                      selectedIndex: _destinations.indexWhere(
                        (d) => d.$1 == currentPath,
                      ),
                      expand: true,
                      duration: DaMotion.navPill,
                      curve: DaMotion.easeOut,
                      thumb: DecoratedBox(
                        key: const ValueKey('mobile-nav-active-pill'),
                        decoration: BoxDecoration(
                          color: da.well,
                          borderRadius: da.borderRadiusFull,
                        ),
                      ),
                      children: <Widget>[
                        for (final (route, label, icon, keyName)
                            in _destinations)
                          _FloatingMobileTab(
                            key: ValueKey(keyName),
                            label: label,
                            icon: icon,
                            selected: currentPath == route,
                            showDot:
                                (route == '/captures' && captureCount > 0) ||
                                (route == '/agent' && agentHasAttention),
                            onTap: () => onSelect(route),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                if (trailing != null)
                  DaGlassCircleButton(
                    key: trailing.key,
                    tooltip: trailing.tooltip,
                    semanticLabel: trailing.semanticLabel ?? trailing.tooltip,
                    icon: trailing.icon,
                    size: kWorkspaceMobileBottomNavHeight,
                    iconSize: 24,
                    glow: trailing.glow,
                    enableBlur: enableBlur,
                    onPressed: trailing.onPressed,
                  )
                else
                  DaGlassCircleButton(
                    key: const ValueKey('mobile-nav-search'),
                    tooltip: '搜索',
                    semanticLabel: '搜索',
                    icon: LucideIcons.search,
                    size: kWorkspaceMobileBottomNavHeight,
                    iconSize: 22,
                    enableBlur: enableBlur,
                    onPressed: onSearch,
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!showBottomScrim) return barRow;

    return Stack(
      alignment: Alignment.bottomCenter,
      children: <Widget>[
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 112,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: <Color>[
                    da.canvas.withValues(alpha: 0.85),
                    da.canvas.withValues(alpha: 0.35),
                    da.canvas.withValues(alpha: 0),
                  ],
                  stops: const <double>[0.0, 0.55, 1.0],
                ),
              ),
            ),
          ),
        ),
        barRow,
      ],
    );
  }
}

class _FloatingMobileTab extends StatefulWidget {
  const _FloatingMobileTab({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.showDot,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool showDot;
  final VoidCallback onTap;

  @override
  State<_FloatingMobileTab> createState() => _FloatingMobileTabState();
}

class _FloatingMobileTabState extends State<_FloatingMobileTab> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final fg = widget.selected ? da.amber : da.ink;
    final reduced = DaMotion.isReduced(context);

    final pill = TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: fg),
      duration: DaMotion.navPillOf(context),
      curve: DaMotion.easeOut,
      builder: (context, animatedColor, _) {
        final resolvedFg = animatedColor ?? fg;
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Icon(widget.icon, size: 22, color: resolvedFg),
                if (widget.showDot)
                  Positioned(
                    right: -4,
                    top: -2,
                    child: SizedBox.square(
                      dimension: 6,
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
            const SizedBox(height: 2),
            Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: da.uiTextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                height: 1.2,
                color: resolvedFg,
              ),
            ),
          ],
        );
      },
    );

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: reduced
            ? pill
            : AnimatedScale(
                scale: _pressed ? 0.97 : 1.0,
                duration: DaMotion.pressOf(context),
                curve: DaMotion.curve,
                child: AnimatedOpacity(
                  opacity: _pressed ? 0.7 : 1.0,
                  duration: DaMotion.pressOf(context),
                  curve: DaMotion.curve,
                  child: pill,
                ),
              ),
      ),
    );
  }
}

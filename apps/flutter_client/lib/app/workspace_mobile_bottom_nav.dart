// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../ui/core/ui_core.dart';
import 'workspace_navigation.dart';

/// Shares destinations with the sidebar, with a separate search or create action.
class WorkspaceMobileBottomNav extends StatelessWidget {
  const WorkspaceMobileBottomNav({
    super.key,
    required this.currentPath,
    required this.onSelect,
    required this.onSearch,
    this.captureCount = 0,
    this.agentHasAttention = false,
    this.trailingAction,
    this.showBottomScrim = false,
  });

  final String currentPath;
  final ValueChanged<String> onSelect;
  final VoidCallback onSearch;
  final int captureCount;
  final bool agentHasAttention;
  final WorkspaceMobileTrailingAction? trailingAction;
  final bool showBottomScrim;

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
                    child: DaSlidingTrack(
                      selectedIndex: workspacePrimarySections.indexWhere(
                        (d) => d.$1 == currentPath,
                      ),
                      expand: true,
                      spring: DaMotion.springSnappy,
                      thumb: DecoratedBox(
                        key: const ValueKey('mobile-nav-active-pill'),
                        decoration: BoxDecoration(
                          color: da.accentSoft,
                          borderRadius: da.borderRadiusTile,
                        ),
                      ),
                      children: <Widget>[
                        for (final (route, label, icon, keyName)
                            in workspacePrimarySections)
                          _FloatingMobileTab(
                            key: ValueKey('mobile-$keyName'),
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

class _FloatingMobileTab extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final da = context.da;
    final fg = selected ? da.accentFg : da.ink2;

    final pill = TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: fg),
      duration: DaMotion.resolve(context, DaMotion.snappyDuration),
      curve: DaMotion.snappyCurve,
      builder: (context, animatedColor, _) {
        final resolvedFg = animatedColor ?? fg;
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Icon(icon, size: 22, color: resolvedFg),
                if (showDot)
                  Positioned(
                    right: -4,
                    top: -2,
                    child: SizedBox.square(
                      dimension: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: da.accentFg,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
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
      selected: selected,
      label: label,
      child: DaPressFeedback(
        focusRadius: context.da.borderRadiusRibbon,
        variant: DaPressVariant.capsule,
        onTap: onTap,
        child: pill,
      ),
    );
  }
}

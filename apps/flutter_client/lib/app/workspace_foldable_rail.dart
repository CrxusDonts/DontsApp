// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../data/api_client.dart';
import '../ui/core/ui_core.dart';
import 'workspace_account_avatar.dart';

/// Width of the floating frosted-glass Navigation Rail on unfolded wide
/// foldables (`foldableWide`, `>= 720dp` touch).
const double kWorkspaceFoldableRailWidth = 64.0;

/// 64dp floating frosted-glass Navigation Rail for `foldableWide` devices
/// (e.g. Xiaomi 18 Fold unfolded ~840x590dp):
/// - 12dp outer margin, 26dp continuous panel radius (`da.radiusPanel`)
/// - Top vertical destinations: `Agent`, `收集`, `文档` with `well` active pill,
///   amber icon/label (`DESIGN.md` Hard Rules), and attention/capture dots
/// - Bottom controls: 44dp warm-glow `+` button, 40dp search circle, and 40dp
///   account avatar circle. Zero bottom bar!
class WorkspaceFoldableRail extends StatelessWidget {
  const WorkspaceFoldableRail({
    super.key,
    required this.currentPath,
    required this.onNavigate,
    required this.onPrimaryAction,
    required this.onSearch,
    required this.onOpenAccountSheet,
    this.captureCount = 0,
    this.agentHasAttention = false,
    this.username = '',
    this.api,
    this.avatarAssetId,
    this.primaryActionTooltip = '随手记',
    this.enableBlur = true,
  });

  final String currentPath;
  final ValueChanged<String> onNavigate;
  final VoidCallback onPrimaryAction;
  final VoidCallback onSearch;
  final VoidCallback onOpenAccountSheet;
  final int captureCount;
  final bool agentHasAttention;
  final String username;
  final ApiClient? api;
  final String? avatarAssetId;
  final String primaryActionTooltip;
  final bool enableBlur;

  static const _destinations = <(String, String, IconData, String)>[
    ('/agent', 'Agent', LucideIcons.sparkles, 'foldable-rail-agent'),
    ('/captures', '收集', LucideIcons.inbox, 'foldable-rail-captures'),
    ('/documents', '文档', LucideIcons.fileText, 'foldable-rail-documents'),
    ('/subscriptions', '订阅', LucideIcons.rss, 'foldable-rail-subscriptions'),
  ];

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final avatarGlyph = _railAvatarInitial(username);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
      child: DaGlassPanel(
        key: const ValueKey('foldable-nav-rail'),
        material: DaGlassMaterial.glass,
        width: kWorkspaceFoldableRailWidth,
        radius: da.radiusPanel,
        enableBlur: enableBlur,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compactHeight = constraints.maxHeight < 390;
            final selectedIndex = _destinations.indexWhere(
              (d) => d.$1 == currentPath,
            );
            return Column(
              children: <Widget>[
                DaSlidingTrack(
                  axis: Axis.vertical,
                  selectedIndex: selectedIndex,
                  spacing: compactHeight ? 4 : 6,
                  spring: DaMotion.springSnappy,
                  thumb: DecoratedBox(
                    key: const ValueKey('foldable-rail-active-pill'),
                    decoration: BoxDecoration(
                      color: da.well,
                      borderRadius: da.borderRadiusTile,
                    ),
                  ),
                  children: <Widget>[
                    for (final (route, label, icon, keyName) in _destinations)
                      _RailDestinationItem(
                        key: ValueKey(keyName),
                        label: label,
                        icon: icon,
                        selected: currentPath == route,
                        compact: compactHeight,
                        showDot:
                            (route == '/captures' && captureCount > 0) ||
                            (route == '/agent' && agentHasAttention),
                        dotKey: route == '/captures'
                            ? const ValueKey('foldable-rail-captures-dot')
                            : route == '/agent'
                            ? const ValueKey('foldable-rail-agent-dot')
                            : null,
                        onTap: () => onNavigate(route),
                      ),
                  ],
                ),
                const Spacer(),
                DaGlassCircleButton(
                  key: const ValueKey('foldable-rail-primary-action'),
                  tooltip: primaryActionTooltip,
                  semanticLabel: primaryActionTooltip,
                  icon: LucideIcons.plus,
                  size: 44,
                  iconSize: 20,
                  glow: true,
                  enableBlur: false,
                  onPressed: onPrimaryAction,
                ),
                SizedBox(height: compactHeight ? 6 : 8),
                DaGlassCircleButton(
                  key: const ValueKey('foldable-rail-search'),
                  tooltip: '搜索',
                  semanticLabel: '搜索',
                  icon: LucideIcons.search,
                  size: 40,
                  iconSize: 18,
                  enableBlur: false,
                  showShadow: false,
                  onPressed: onSearch,
                ),
                SizedBox(height: compactHeight ? 6 : 8),
                DaGlassCircleButton(
                  key: const ValueKey('foldable-rail-avatar'),
                  tooltip: '账号与工具',
                  semanticLabel: '账号与工具',
                  size: 40,
                  iconSize: 18,
                  enableBlur: false,
                  showShadow: false,
                  onPressed: onOpenAccountSheet,
                  child:
                      api != null &&
                          avatarAssetId != null &&
                          avatarAssetId!.isNotEmpty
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
            );
          },
        ),
      ),
    );
  }
}

class _RailDestinationItem extends StatefulWidget {
  const _RailDestinationItem({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.showDot,
    required this.compact,
    required this.onTap,
    this.dotKey,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool showDot;
  final bool compact;
  final Key? dotKey;
  final VoidCallback onTap;

  @override
  State<_RailDestinationItem> createState() => _RailDestinationItemState();
}

class _RailDestinationItemState extends State<_RailDestinationItem> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final bg = _hovered || _pressed ? da.hover : Colors.transparent;
    final fg = widget.selected ? da.amber : da.ink2;

    final tile = DaAnimatedSurface(
      duration: DaMotion.fadeFastOf(context),
      curve: DaMotion.snappyCurve,
      width: 52,
      height: widget.compact ? 46 : 52,
      decoration: BoxDecoration(color: bg, borderRadius: da.borderRadiusTile),
      child: TweenAnimationBuilder<Color?>(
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
                  Icon(widget.icon, size: 19, color: resolvedFg),
                  if (widget.showDot)
                    Positioned(
                      right: -4,
                      top: -2,
                      child: SizedBox.square(
                        key: widget.dotKey,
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
              const SizedBox(height: 3),
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: da.uiTextStyle(
                  fontSize: 10,
                  fontWeight: widget.selected
                      ? FontWeight.w600
                      : FontWeight.w500,
                  height: 1.15,
                  color: resolvedFg,
                ),
              ),
            ],
          );
        },
      ),
    );

    return Tooltip(
      message: widget.label,
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: widget.label,
        child: DaPressFeedback(
          variant: DaPressVariant.capsule,
          onTap: widget.onTap,
          onHoverChanged: (hovered) => setState(() => _hovered = hovered),
          onPressedChanged: (pressed) => setState(() => _pressed = pressed),
          child: tile,
        ),
      ),
    );
  }
}

String? _railAvatarInitial(String username) {
  final trimmed = username.trim();
  if (trimmed.isEmpty) return null;
  return String.fromCharCode(trimmed.runes.first).toUpperCase();
}

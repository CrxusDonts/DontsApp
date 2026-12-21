import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../platform/window_chrome.dart';
import '../ui/core/ui_core.dart';
import 'responsive_layout.dart';
import 'workspace_navigation.dart';
import 'workspace_shell.dart';

class WorkspaceSidebarHeader extends StatelessWidget {
  const WorkspaceSidebarHeader({
    super.key,
    required this.path,
    required this.onToggle,
    required this.onSearch,
    required this.onNavigate,
    this.homeSelected,
    this.captureCount = 0,
  });

  final String path;
  final VoidCallback onToggle;
  final VoidCallback onSearch;
  final ValueChanged<String> onNavigate;
  final bool? homeSelected;
  final int captureCount;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: kMacTitlebarHeight,
          child: Padding(
            padding: const EdgeInsets.only(left: 14, right: 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: WindowDragArea(
                    child: SizedBox(
                      height: kMacTitlebarHeight,
                      child: Row(
                        children: <Widget>[
                          Icon(LucideIcons.bookOpen, size: 18, color: da.amber),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'DontsApp',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: da.uiTextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
                                color: da.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                WorkspaceIconButton(
                  key: const ValueKey('sidebar-collapse-button'),
                  tooltip:
                      WorkspaceMobileDrawerScope.maybeOf(context)?.isCompact ==
                          true
                      ? '关闭导航栏'
                      : '折叠侧栏',
                  icon: LucideIcons.panelLeftClose,
                  size: 30,
                  iconSize: 15,
                  onPressed: () {
                    final drawer = WorkspaceMobileDrawerScope.maybeOf(context);
                    if (drawer != null && drawer.isCompact) {
                      drawer.closeDrawer();
                    } else {
                      onToggle();
                    }
                  },
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _SidebarSearchButton(
                onTap: () {
                  WorkspaceMobileDrawerScope.maybeOf(context)?.closeDrawer();
                  onSearch();
                },
              ),
              const SizedBox(height: 10),
              DaSlidingTrack(
                key: const ValueKey('sidebar-primary-nav-track'),
                axis: Axis.vertical,
                spacing: 3,
                selectedIndex: workspacePrimarySections.indexWhere((section) {
                  final route = section.$1;
                  return route == '/documents'
                      ? (homeSelected ?? path == '/documents')
                      : path == route;
                }),
                thumb: DecoratedBox(
                  key: const ValueKey('sidebar-primary-nav-pill'),
                  decoration: BoxDecoration(
                    color: da.well,
                    borderRadius: da.borderRadiusFull,
                  ),
                ),
                children: <Widget>[
                  for (final (route, label, icon, keyName)
                      in workspacePrimarySections)
                    WorkspaceNavItem(
                      key: ValueKey(keyName),
                      label: label,
                      icon: icon,
                      managedSelectionBackground: true,
                      verticalPadding: 0,
                      selected: route == '/documents'
                          ? (homeSelected ?? path == '/documents')
                          : path == route,
                      trailing: route == '/captures' && captureCount > 0
                          ? _SidebarCountBadge(
                              key: const ValueKey('nav-captures-count-badge'),
                              count: captureCount,
                              selected: path == route,
                            )
                          : null,
                      onTap: () {
                        WorkspaceMobileDrawerScope.maybeOf(context)
                            ?.closeDrawer();
                        onNavigate(route);
                      },
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Container(height: 0.5, color: da.hairline),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SidebarCountBadge extends StatelessWidget {
  const _SidebarCountBadge({
    super.key,
    required this.count,
    required this.selected,
  });

  final int count;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Text(
      count > 99 ? '99+' : '$count',
      style: da.tabularTextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        height: 1.15,
        color: selected ? da.ink : da.ink2,
      ),
    );
  }
}

class _SidebarSearchButton extends StatefulWidget {
  const _SidebarSearchButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_SidebarSearchButton> createState() => _SidebarSearchButtonState();
}

class _SidebarSearchButtonState extends State<_SidebarSearchButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Semantics(
      button: true,
      label: '搜索或执行命令',
      child: Focus(
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.space)) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: DaPressFeedback(
          key: const ValueKey('sidebar-search-button'),
          variant: DaPressVariant.row,
          onTap: widget.onTap,
          onHoverChanged: (hovered) => setState(() => _hovered = hovered),
          child: DaAnimatedSurface(
            duration: DaMotion.fadeOverlayOf(context),
            curve: DaMotion.snappyCurve,
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              color: _hovered ? Color.alphaBlend(da.hover, da.well) : da.well,
              borderRadius: da.borderRadiusFull,
              border: _focused ? Border.all(color: da.amber, width: 1.5) : null,
            ),
            child: Row(
              children: <Widget>[
                Icon(LucideIcons.search, size: 14, color: da.ink2),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '搜索或执行命令',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(
                      fontSize: 12.5,
                      color: da.ink2,
                      height: 1.2,
                    ),
                  ),
                ),
                if (!isCompactViewport(context) &&
                    !Platform.isAndroid) ...<Widget>[
                  const SizedBox(width: 6),
                  const DaKbd('⌘K', fontSize: 10.5),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

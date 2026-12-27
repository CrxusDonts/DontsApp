import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../data/api_client.dart';
import '../ui/core/ui_core.dart';
import 'responsive_layout.dart';
import 'workspace_account_avatar.dart';
import 'workspace_navigation.dart';
import 'workspace_shell.dart';

class WorkspaceSidebarFooter extends StatefulWidget {
  const WorkspaceSidebarFooter({
    super.key,
    required this.path,
    required this.username,
    required this.onNavigate,
    required this.onQuickCapture,
    required this.onAccountAction,
    this.api,
    this.avatarAssetId,
    this.themePreference = 'system',
    this.onToggleTheme,
  });

  final String path;
  final String username;
  final ValueChanged<String> onNavigate;
  final VoidCallback onQuickCapture;
  final ValueChanged<WorkspaceAccountAction> onAccountAction;
  final ApiClient? api;
  final String? avatarAssetId;
  final String themePreference;
  final VoidCallback? onToggleTheme;

  @override
  State<WorkspaceSidebarFooter> createState() => _WorkspaceSidebarFooterState();
}

class _WorkspaceSidebarFooterState extends State<WorkspaceSidebarFooter> {
  final _accountFocus = FocusNode(debugLabel: 'Workspace account menu');

  @override
  void dispose() {
    _accountFocus.dispose();
    super.dispose();
  }

  Widget _accountOption(
    WorkspaceAccountAction action,
    IconData icon,
    String label,
  ) {
    return DaMenuItem(
      icon: icon,
      label: label,
      autofocus: action == WorkspaceAccountAction.profile,
      danger: action == WorkspaceAccountAction.logout,
      onPressed: () {
        WorkspaceMobileDrawerScope.maybeOf(context)?.closeDrawer();
        widget.onAccountAction(action);
      },
    );
  }

  (IconData, String) _themeButtonMeta() => switch (widget.themePreference) {
    'light' => (LucideIcons.sun, '主题：浅色'),
    'dark' => (LucideIcons.moon, '主题：深色'),
    _ => (LucideIcons.monitor, '主题：跟随系统'),
  };

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final (themeIcon, themeTooltip) = _themeButtonMeta();
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(height: 0.5, color: da.hairline),
          const SizedBox(height: 6),
          DaSlidingTrack(
            key: const ValueKey('sidebar-footer-nav-track'),
            axis: Axis.vertical,
            spacing: 3,
            selectedIndex: switch (widget.path) {
              '/blog' => 0,
              '/settings' => 1,
              _ => -1,
            },
            thumb: DecoratedBox(
              key: const ValueKey('sidebar-footer-nav-pill'),
              decoration: BoxDecoration(
                color: da.accentSoft,
                borderRadius: da.borderRadiusRibbon,
              ),
            ),
            children: <Widget>[
              WorkspaceNavItem(
                key: const ValueKey('nav-blog'),
                label: '博客管理',
                icon: LucideIcons.globe,
                managedSelectionBackground: true,
                verticalPadding: 0,
                selected: widget.path == '/blog',
                onTap: () {
                  WorkspaceMobileDrawerScope.maybeOf(context)?.closeDrawer();
                  widget.onNavigate('/blog');
                },
              ),
              WorkspaceNavItem(
                key: const ValueKey('nav-settings'),
                label: '设置',
                icon: LucideIcons.settings,
                managedSelectionBackground: true,
                verticalPadding: 0,
                selected: widget.path == '/settings',
                onTap: () {
                  WorkspaceMobileDrawerScope.maybeOf(context)?.closeDrawer();
                  widget.onNavigate('/settings');
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: <Widget>[
              Expanded(
                child: MenuAnchor(
                  key: ValueKey(widget.path),
                  childFocusNode: _accountFocus,
                  alignmentOffset: const Offset(0, 6),
                  menuChildren: [
                    _accountOption(
                      WorkspaceAccountAction.profile,
                      LucideIcons.circleUser,
                      '个人资料',
                    ),
                    _accountOption(
                      WorkspaceAccountAction.settings,
                      LucideIcons.settings,
                      '设置',
                    ),
                    _accountOption(
                      WorkspaceAccountAction.trash,
                      LucideIcons.trash2,
                      '回收站',
                    ),
                    if (!isCompactViewport(context) && !Platform.isAndroid)
                      _accountOption(
                        WorkspaceAccountAction.shortcuts,
                        LucideIcons.keyboard,
                        '键盘快捷键',
                      ),
                    Divider(height: 9, thickness: 0.5, color: da.hairline),
                    _accountOption(
                      WorkspaceAccountAction.logout,
                      LucideIcons.logOut,
                      '退出登录',
                    ),
                  ],
                  builder: (context, controller, _) => Tooltip(
                    message: '账户',
                    child: _AccountMenuTrigger(
                      key: const ValueKey('sidebar-account-menu'),
                      focusNode: _accountFocus,
                      api: widget.api,
                      username: widget.username,
                      avatarAssetId: widget.avatarAssetId,
                      onTap: controller.isOpen
                          ? controller.close
                          : controller.open,
                    ),
                  ),
                ),
              ),
              if (widget.onToggleTheme case final toggleTheme?) ...<Widget>[
                const SizedBox(width: 2),
                WorkspaceIconButton(
                  key: const ValueKey('sidebar-theme-toggle-button'),
                  tooltip: themeTooltip,
                  icon: themeIcon,
                  animateIcon: true,
                  size: 32,
                  iconSize: 15,
                  onPressed: toggleTheme,
                ),
              ],
              const SizedBox(width: 2),
              WorkspaceIconButton(
                key: const ValueKey('sidebar-quick-capture-button'),
                tooltip: '快速收集',
                icon: LucideIcons.plus,
                size: 32,
                iconSize: 15,
                onPressed: () {
                  WorkspaceMobileDrawerScope.maybeOf(context)?.closeDrawer();
                  widget.onQuickCapture();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AccountMenuTrigger extends StatefulWidget {
  const _AccountMenuTrigger({
    super.key,
    required this.username,
    required this.onTap,
    required this.focusNode,
    this.api,
    this.avatarAssetId,
  });

  final String username;
  final VoidCallback onTap;
  final FocusNode focusNode;
  final ApiClient? api;
  final String? avatarAssetId;

  @override
  State<_AccountMenuTrigger> createState() => _AccountMenuTriggerState();
}

class _AccountMenuTriggerState extends State<_AccountMenuTrigger> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Semantics(
      button: true,
      label: '账户',
      child: DaPressFeedback(
        focusRadius: da.borderRadiusRibbon,
        focusNode: widget.focusNode,
        variant: DaPressVariant.row,
        onTap: widget.onTap,
        onHoverChanged: (hovered) => setState(() => _hovered = hovered),
        onPressedChanged: (pressed) => setState(() => _pressed = pressed),
        child: DaAnimatedSurface(
          duration: DaMotion.fadeOverlayOf(context),
          curve: DaMotion.snappyCurve,
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: _hovered || _pressed ? da.hover : Colors.transparent,
            borderRadius: da.borderRadiusRibbon,
          ),
          child: Row(
            children: <Widget>[
              WorkspaceAccountAvatar(
                api: widget.api,
                displayName: widget.username,
                avatarAssetId: widget.avatarAssetId,
                size: 22,
                fontSize: 10.5,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.username,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: da.uiTextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: da.ink,
                  ),
                ),
              ),
              Icon(LucideIcons.chevronsUpDown, size: 13, color: da.ink3),
            ],
          ),
        ),
      ),
    );
  }
}

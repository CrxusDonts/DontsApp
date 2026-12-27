// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:unorm_dart/unorm_dart.dart' show nfkc;

import '../../app/responsive_layout.dart';
import '../../app/workspace_shell.dart';
import '../../platform/window_chrome.dart';
import '../../ui/core/ui_core.dart';

enum SettingsCategory {
  profile('个人资料', LucideIcons.circleUser),
  general('通用', LucideIcons.slidersHorizontal),
  agent('Agent', LucideIcons.sparkles),
  models('模型服务', LucideIcons.cpu),
  data('数据管理', LucideIcons.hardDrive),
  connections('连接与授权', LucideIcons.cable),
  devices('设备与会话', LucideIcons.monitorSmartphone),
  trash('回收站', LucideIcons.trash2),
  shortcuts('快捷键', LucideIcons.keyboard);

  const SettingsCategory(this.label, this.icon);
  final String label;
  final IconData icon;
}

const Map<String, List<SettingsCategory>> settingsCategoryGroups =
    <String, List<SettingsCategory>>{
      '工作区': [
        SettingsCategory.profile,
        SettingsCategory.general,
        SettingsCategory.shortcuts,
      ],
      'AI 与能力': [
        SettingsCategory.agent,
        SettingsCategory.models,
        SettingsCategory.connections,
      ],
      '数据与安全': [
        SettingsCategory.data,
        SettingsCategory.devices,
        SettingsCategory.trash,
      ],
    };

final _settingsNavigationOrder = [
  for (final group in settingsCategoryGroups.values) ...group,
];

const Map<SettingsCategory, String> _categoryKeywords =
    <SettingsCategory, String>{
      SettingsCategory.profile:
          '个人资料 头像 用户名 昵称 名字 邮箱 登录邮箱 账号 创建时间 修改密码 密码 安全 退出登录',
      SettingsCategory.general: '外观偏好 自动保存 其他设备 恢复 主题 浅色 暗色 跟随系统 正文字体 文章字体 无衬线 衬线 正文宽度 文章宽度 标准 宽 阅读 排版 更新 版本 apk',
      SettingsCategory.agent:
          '长期记忆 记忆 语义检索 向量 技能 skill github 执行限制 轮数 审批 bypass 免审批',
      SettingsCategory.models: 'model 模型 服务商 responses api key base url 默认模型 向量 语义检索 embedding 推理 视觉 服务端加密保存',
      SettingsCategory.connections:
          'agent 服务连接 写入收集箱 授权 tavily 搜索 e2b 沙箱 出站代理 proxy worker mcp 收集授权',
      SettingsCategory.data: '导入 导出 markdown html zip 备份 迁移 附件',
      SettingsCategory.devices: '设备 会话 cli 浏览器扩展 browser extension token 撤销',
      SettingsCategory.trash: '回收站 删除 恢复 永久清理 卡片',
      SettingsCategory.shortcuts: '快捷键 键盘 keymap ⌘ mod 查找 缩进',
    };

final Map<SettingsCategory, String> _categorySearchText = {
  for (final category in SettingsCategory.values)
    category: nfkc('${category.label} ${_categoryKeywords[category]!}')
        .toLowerCase(),
};

List<SettingsCategory> matchingSettingsCategories(String query) {
  final words = query.split(RegExp(r'\s+'));
  return _settingsNavigationOrder.where((category) {
    return words.every(_categorySearchText[category]!.contains);
  }).toList();
}

class SettingsHeader extends StatelessWidget {
  const SettingsHeader({super.key, this.onClose});

  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final singlePane = isMobileSinglePane(context);
    final mobileShell = WorkspaceMobileShellScope.maybeOf(context);
    final sidebarCollapsed = WorkspaceSidebarChromeScope.isCollapsedOf(context);

    if (singlePane) {
      final backAction = onClose ?? mobileShell?.onBackToPrimary;
      return SizedBox(
        height: kWorkspaceMobileTopBarHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: <Widget>[
              if (backAction != null) ...<Widget>[
                DaIconButton(
                  key: const ValueKey('settings-mobile-back-button'),
                  tooltip: '返回',
                  icon: LucideIcons.arrowLeft,
                  size: 40,
                  iconSize: 18,
                  onPressed: backAction,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  '设置',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: da.uiTextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                    color: da.fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return WindowDragArea(
      child: Container(
        height: kMacTitlebarHeight,
        padding: EdgeInsets.fromLTRB(sidebarCollapsed ? 16 : 24, 0, 20, 0),
        child: Row(
          children: <Widget>[
            if (sidebarCollapsed) ...<Widget>[
              const MacTrafficLightSpacer(),
              const SizedBox(width: 40),
            ],
            Text(
              '设置',
              style: da.uiTextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.25,
                height: 1.05,
                color: da.fg,
              ),
            ),
            const Spacer(),
            if (onClose case final close?)
              Tooltip(
                message: '返回工作区',
                child: ShadButton.outline(
                  size: ShadButtonSize.sm,
                  onPressed: close,
                  leading: Icon(
                    LucideIcons.arrowLeft,
                    size: 13,
                    color: da.fgMuted,
                  ),
                  child: const Text('返回'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class SettingsNarrowCategoryPicker extends StatelessWidget {
  const SettingsNarrowCategoryPicker({
    super.key,
    required this.selectedCategory,
    required this.onSelected,
  });

  final SettingsCategory selectedCategory;
  final ValueChanged<SettingsCategory> onSelected;

  @override
  Widget build(BuildContext context) {
    final hideShortcuts =
        isCompactViewport(context) || isTouchMobileDevice(context);
    final visibleCategories = <SettingsCategory>[
      for (final entry in _settingsNavigationOrder)
        if (!hideShortcuts ||
            entry != SettingsCategory.shortcuts ||
            selectedCategory == SettingsCategory.shortcuts)
          entry,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: DaSelect<SettingsCategory>(
        key: const ValueKey('settings-category-select'),
        value: selectedCategory,
        semanticLabel: '设置分类',
        onChanged: (value) {
          if (value != null) onSelected(value);
        },
        options: [
          for (final entry in visibleCategories)
            DaSelectOption(value: entry, label: entry.label, icon: entry.icon),
        ],
      ),
    );
  }
}

class SettingsLeftNavigation extends StatelessWidget {
  const SettingsLeftNavigation({
    super.key,
    this.width,
    required this.selectedCategory,
    required this.filterController,
    required this.onSelectCategory,
    required this.onFilterChanged,
    required this.onClearFilter,
  });

  /// A standalone settings screen owns its own panel. The workspace already
  /// provides the background, width and scroll area in its shared sidebar.
  final double? width;
  final SettingsCategory selectedCategory;
  final TextEditingController filterController;
  final ValueChanged<SettingsCategory> onSelectCategory;
  final VoidCallback onFilterChanged;
  final VoidCallback onClearFilter;

  Widget _categoryItem(SettingsCategory entry) => _SettingsNavItem(
    key: ValueKey('settings-nav-${entry.name}'),
    icon: entry.icon,
    label: entry.label,
    selected: entry == selectedCategory,
    onTap: () => onSelectCategory(entry),
  );

  Widget _navigationItems(BuildContext context, {required bool grouped}) {
    final da = context.da;
    final query = nfkc(filterController.text).trim().toLowerCase();
    Widget track(String key, int index, List<Widget> children) =>
        DaSlidingTrack(
          key: ValueKey(key),
          axis: Axis.vertical,
          spacing: 3,
          selectedIndex: index,
          thumb: DecoratedBox(
            key: const ValueKey('settings-nav-pill'),
            decoration: BoxDecoration(
              color: da.accentSoft,
              borderRadius: da.borderRadiusRibbon,
            ),
          ),
          children: children,
        );

    if (query.isEmpty) {
      final children = <Widget>[];
      var selectedIndex = -1;
      for (final group in settingsCategoryGroups.entries) {
        if (grouped) {
          children.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 8, 2),
              child: Text(
                group.key,
                style: da.uiTextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: da.fgFaint,
                ),
              ),
            ),
          );
        }
        for (final entry in group.value) {
          if (entry == selectedCategory) {
            selectedIndex = children.length;
          }
          children.add(_categoryItem(entry));
        }
      }
      return track('settings-nav-track', selectedIndex, children);
    }
    final matches = matchingSettingsCategories(query);
    if (matches.isNotEmpty) {
      return track(
        'settings-nav-filtered-track',
        matches.indexOf(selectedCategory),
        matches.map(_categoryItem).toList(),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '未找到匹配的设置分类',
            style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
          ),
          const SizedBox(height: 8),
          ShadButton.outline(
            size: ShadButtonSize.sm,
            onPressed: onClearFilter,
            child: const Text('显示全部分类'),
          ),
        ],
      ),
    );
  }

  Widget _items(BuildContext context, {required bool grouped}) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 14),
      children: <Widget>[
        Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            final composing = filterController.value.composing;
            if (composing.isValid &&
                !composing.isCollapsed &&
                (event.logicalKey == LogicalKeyboardKey.escape ||
                    event.logicalKey == LogicalKeyboardKey.enter ||
                    event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: DaSearchField(
            key: const ValueKey('settings-filter-input'),
            controller: filterController,
            hint: '筛选设置',
            onChanged: (_) => onFilterChanged(),
            clearLabel: '清空设置筛选',
            onClear: onClearFilter,
          ),
        ),
        const SizedBox(height: 6),
        _navigationItems(context, grouped: grouped),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (width == null) {
      return LayoutBuilder(
        builder: (context, bounds) {
          if (bounds.maxHeight < 220) {
            return SingleChildScrollView(
              padding: const EdgeInsets.only(top: 12),
              child: SettingsNarrowCategoryPicker(
                selectedCategory: selectedCategory,
                onSelected: onSelectCategory,
              ),
            );
          }
          return DaScrollFade(
            child: _items(context, grouped: bounds.maxHeight >= 470),
          );
        },
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 0, 16),
      child: SizedBox(
        width: width,
        child: DaGlassPanel(
          radius: context.da.radiusPanel,
          child: _items(context, grouped: true),
        ),
      ),
    );
  }
}

class _SettingsNavItem extends StatelessWidget {
  const _SettingsNavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          alignment: AlignmentDirectional.centerStart,
          foregroundColor: selected ? da.ink : da.ink2,
          visualDensity: VisualDensity.standard,
          minimumSize: Size(0, daControlExtent(context, 32)),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: da.borderRadiusRibbon),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          textStyle: da.uiTextStyle(
            fontSize: 13.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            height: 1.25,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 15, color: selected ? da.accentFg : da.ink2),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.start,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

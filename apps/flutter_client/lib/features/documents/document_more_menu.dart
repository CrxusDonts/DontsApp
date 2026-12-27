// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'document_session.dart';

/// Flutter positions the menu within the window and scrolls lengthy menus.
class DocumentMoreMenu extends StatelessWidget {
  const DocumentMoreMenu({
    super.key,
    required this.session,
    required this.controller,
    required this.buttonSize,
    required this.iconSize,
    required this.canFindReplace,
    this.hideDesktopShortcuts = false,
    this.onToggleOutline,
    required this.onHistory,
    required this.onExportPage,
    required this.onExportMarkdown,
    required this.onMove,
    required this.onCopyPageLink,
    required this.onOpenFindReplace,
    required this.onShowShortcuts,
    required this.onAttachments,
    required this.onBacklinks,
    this.onShareDocument,
    required this.onOpenBlog,
    required this.onTrashCurrent,
  });

  final DocumentSession session;
  final MenuController controller;
  final double buttonSize;
  final double iconSize;
  final bool canFindReplace;
  final bool hideDesktopShortcuts;
  final VoidCallback? onToggleOutline;
  final VoidCallback onHistory;
  final VoidCallback onExportPage;
  final VoidCallback onExportMarkdown;
  final VoidCallback onMove;
  final VoidCallback onCopyPageLink;
  final VoidCallback onOpenFindReplace;
  final VoidCallback onShowShortcuts;
  final VoidCallback onAttachments;
  final VoidCallback onBacklinks;
  final VoidCallback? onShareDocument;
  final VoidCallback? onOpenBlog;
  final VoidCallback onTrashCurrent;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return DaIconMenu(
      controller: controller,
      tooltip: '更多操作',
      icon: LucideIcons.ellipsis,
      size: buttonSize,
      iconSize: iconSize,
      items: [
        if (onToggleOutline != null)
          DaMenuItem(
            icon: LucideIcons.listTree,
            label: '页面目录',
            autofocus: true,
            onPressed: onToggleOutline,
          ),
        DaMenuItem(
          icon: LucideIcons.history,
          label: '历史版本',
          autofocus: onToggleOutline == null,
          onPressed: onHistory,
        ),
        DaMenuItem(
          icon: LucideIcons.download,
          label: '导出此页',
          onPressed: onExportPage,
        ),
        DaMenuItem(
          icon: LucideIcons.fileCode,
          label: '导出 Markdown',
          onPressed: onExportMarkdown,
        ),
        DaMenuItem(
          icon: LucideIcons.folderInput,
          label: '移动页面',
          onPressed: onMove,
        ),
        DaMenuItem(
          icon: LucideIcons.link2,
          label: '复制页面链接',
          onPressed: onCopyPageLink,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Divider(height: 0.5, thickness: 0.5, color: da.hairline),
        ),
        DaMenuItem(
          icon: LucideIcons.search,
          label: '查找与替换',
          shortcut: hideDesktopShortcuts ? null : '⌘F',
          onPressed: canFindReplace ? onOpenFindReplace : null,
        ),
        if (!hideDesktopShortcuts)
          DaMenuItem(
            icon: LucideIcons.keyboard,
            label: '键盘快捷键',
            onPressed: !session.composing ? onShowShortcuts : null,
          ),
        DaMenuItem(
          icon: LucideIcons.paperclip,
          label: '文档附件',
          onPressed: onAttachments,
        ),
        DaMenuItem(
          icon: LucideIcons.arrowLeftRight,
          label: '反向链接',
          onPressed: onBacklinks,
        ),
        if (onShareDocument != null)
          DaMenuItem(
            icon: LucideIcons.share2,
            label: '分享链接',
            onPressed: onShareDocument,
          ),
        if (onOpenBlog != null)
          DaMenuItem(
            icon: LucideIcons.globe,
            label: '发布到博客',
            onPressed: onOpenBlog,
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Divider(height: 0.5, thickness: 0.5, color: da.hairline),
        ),
        DaMenuItem(
          icon: LucideIcons.trash2,
          label: '移入回收站',
          danger: true,
          onPressed: onTrashCurrent,
        ),
      ],
    );
  }
}

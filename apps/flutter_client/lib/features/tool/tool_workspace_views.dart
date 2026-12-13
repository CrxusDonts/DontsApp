// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../app/workspace_theme.dart';
import '../../platform/window_chrome.dart';
import '../../ui/core/ui_core.dart';

enum ToolMode { search, editor, inbox, capture }

class ToolLocation {
  const ToolLocation({
    required this.mode,
    this.query = '',
    this.documentId,
    this.blockId,
  });

  final ToolMode mode;
  final String query;
  final String? documentId, blockId;
}

Future<bool> showToolDiscardPendingCaptureDialog(BuildContext context) async {
  final da = context.da;
  return await showDialog<bool>(
        context: context,
        barrierColor: da.scrim,
        builder: (dialogContext) => ensureDaShadTheme(
          dialogContext,
          child: ShadDialog.alert(
            title: const Text('待收集内容尚未加入'),
            description: const Text('离开会放弃待收集内容。'),
            actions: <Widget>[
              ShadButton.outline(
                size: ShadButtonSize.sm,
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('继续收集'),
              ),
              ShadButton.destructive(
                size: ShadButtonSize.sm,
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('放弃并离开'),
              ),
            ],
          ),
        ),
      ) ==
      true;
}

class ToolWorkspaceTopbar extends StatelessWidget {
  const ToolWorkspaceTopbar({
    super.key,
    required this.mode,
    required this.creating,
    required this.hasCreatedDocument,
    required this.documentId,
    required this.blockId,
    required this.onNavigateSearch,
    required this.onNavigateInbox,
    required this.onQuickCapture,
    required this.onCreateDocument,
    this.onOpenDocumentWindow,
  });

  final ToolMode mode;
  final bool creating;
  final bool hasCreatedDocument;
  final String? documentId;
  final String? blockId;
  final VoidCallback onNavigateSearch;
  final VoidCallback onNavigateInbox;
  final VoidCallback onQuickCapture;
  final VoidCallback onCreateDocument;
  final void Function(String documentId, String? blockId)? onOpenDocumentWindow;

  Widget _navButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback? onPressed,
  }) {
    final da = context.da;
    return ShadButton.ghost(
      size: ShadButtonSize.sm,
      enabled: onPressed != null,
      onPressed: onPressed,
      decoration: ShadDecoration(
        border: ShadBorder.all(radius: da.borderRadiusFull, width: 0),
      ),
      backgroundColor: active ? da.well : Colors.transparent,
      hoverBackgroundColor: active ? da.well : da.hover,
      foregroundColor: da.ink,
      hoverForegroundColor: da.ink,
      leading: Icon(icon, size: 14, color: active ? da.amber : da.ink2),
      child: Text(
        label,
        style: da.uiTextStyle(
          fontSize: 13,
          fontWeight: active ? FontWeight.w600 : FontWeight.w500,
          color: da.ink,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final compact = isCompactViewport(context);
    final leadingItems = <Widget>[
      _navButton(
        context,
        icon: mode == ToolMode.editor
            ? LucideIcons.arrowLeft
            : LucideIcons.fileText,
        label: mode == ToolMode.editor ? '返回搜索' : '文章',
        active: mode == ToolMode.search,
        onPressed: onNavigateSearch,
      ),
      if (mode != ToolMode.editor) ...<Widget>[
        const SizedBox(width: 4),
        _navButton(
          context,
          icon: LucideIcons.inbox,
          label: '收集箱',
          active: mode == ToolMode.inbox || mode == ToolMode.capture,
          onPressed: onNavigateInbox,
        ),
        const SizedBox(width: 4),
        ShadButton.ghost(
          size: ShadButtonSize.sm,
          decoration: ShadDecoration(
            border: ShadBorder.all(radius: da.borderRadiusFull, width: 0),
          ),
          onPressed: onQuickCapture,
          leading: Icon(LucideIcons.sparkles, size: 14, color: da.ink2),
          child: const Text('快速收集'),
        ),
        const SizedBox(width: 6),
        ShadButton(
          size: ShadButtonSize.sm,
          enabled: !creating,
          onPressed: creating ? null : onCreateDocument,
          leading: creating
              ? const DaSpinner(label: '正在创建文章')
              : const Icon(LucideIcons.plus, size: 13.5),
          child: Text(hasCreatedDocument ? '打开已创建文章' : '新建文章'),
        ),
      ],
    ];
    final trailingAction =
        mode == ToolMode.editor &&
            documentId != null &&
            onOpenDocumentWindow != null
        ? ShadButton.outline(
            size: ShadButtonSize.sm,
            onPressed: () => onOpenDocumentWindow!(documentId!, blockId),
            leading: const Icon(LucideIcons.externalLink, size: 13),
            child: const Text('新窗口打开'),
          )
        : null;
    return WindowDragArea(
      child: Container(
        height: kMacTitlebarHeight + 4,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: da.hairline, width: 0.5)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: compact
            ? SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    ...leadingItems,
                    if (trailingAction != null) ...<Widget>[
                      const SizedBox(width: 8),
                      trailingAction,
                    ],
                  ],
                ),
              )
            : Row(
                children: <Widget>[
                  ...leadingItems,
                  const Spacer(),
                  ?trailingAction,
                ],
              ),
      ),
    );
  }
}

class ToolPendingCaptureBanner extends StatelessWidget {
  const ToolPendingCaptureBanner({super.key, required this.onApply});

  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    return DaBanner(
      message: '有待收集内容，加入草稿前不会覆盖现有输入。',
      tone: DaStatusTone.warning,
      icon: LucideIcons.inbox,
      trailing: ShadButton(
        size: ShadButtonSize.sm,
        onPressed: onApply,
        child: const Text('加入收集'),
      ),
    );
  }
}

class ToolErrorBanner extends StatelessWidget {
  const ToolErrorBanner({
    super.key,
    required this.message,
    this.showRetry = false,
    this.onRetry,
  });

  final String message;
  final bool showRetry;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return DaBanner(
      message: message,
      tone: DaStatusTone.danger,
      rounded: true,
      bordered: true,
      borderRadius: da.borderRadiusPanel,
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      trailing: showRetry
          ? ShadButton.outline(
              size: ShadButtonSize.sm,
              onPressed: onRetry,
              child: const Text('重试'),
            )
          : null,
    );
  }
}

class ToolWorkspaceSearchView extends StatelessWidget {
  const ToolWorkspaceSearchView({
    super.key,
    required this.queryController,
    required this.loading,
    required this.results,
    required this.onClearQuery,
    required this.onOpenDocument,
    this.onOpenDocumentWindow,
  });

  final TextEditingController queryController;
  final bool loading;
  final List<Map<String, dynamic>> results;
  final VoidCallback onClearQuery;
  final void Function(String documentId, String? blockId) onOpenDocument;
  final void Function(String documentId, String? blockId)? onOpenDocumentWindow;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final hasQuery = queryController.text.trim().isNotEmpty;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              ShadInput(
                key: const ValueKey('tool-search-input'),
                controller: queryController,
                decoration: ShadDecoration(
                  color: da.glass,
                  shadows: da.shadowGlass,
                  border: ShadBorder.all(
                    radius: da.borderRadiusFull,
                    color: da.rimFlat,
                    width: 0.5,
                  ),
                  focusedBorder: ShadBorder.all(
                    radius: da.borderRadiusFull,
                    color: da.amber,
                    width: 1,
                  ),
                ),
                leading: Icon(LucideIcons.search, size: 15, color: da.ink3),
                placeholder: const Text('搜索文章'),
                trailing: queryController.text.isEmpty
                    ? null
                    : Tooltip(
                        message: '清空搜索',
                        child: ShadButton.ghost(
                          height: 22,
                          width: 22,
                          padding: EdgeInsets.zero,
                          onPressed: onClearQuery,
                          child: Icon(LucideIcons.x, size: 13, color: da.ink2),
                        ),
                      ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: loading && results.isEmpty
                    ? SingleChildScrollView(
                        child: DaSkeleton(
                          enabled: true,
                          child: SettingsGroup(
                            children: <Widget>[
                              for (var i = 0; i < 4; i++)
                                const SettingsRow(
                                  title: '正在加载知识库文章标题',
                                  description: '正在读取文章摘要内容…',
                                ),
                            ],
                          ),
                        ),
                      )
                    : results.isEmpty
                    ? Align(
                        alignment: Alignment.topCenter,
                        child: DaGlassPanel(
                          radius: da.radiusPanel,
                          child: DaEmptyState(
                            icon: hasQuery
                                ? LucideIcons.search
                                : LucideIcons.fileText,
                            title: hasQuery ? '未找到匹配文章' : '还没有文章，写下第一个想法。',
                            description: hasQuery
                                ? '尝试更换关键词，或新建一篇文章。'
                                : '点击顶部“新建文章”即可开始记录。',
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        child: SettingsGroup(
                          margin: EdgeInsets.zero,
                          children: <Widget>[
                            for (final item in results)
                              SettingsRow(
                                leading: Icon(
                                  LucideIcons.fileText,
                                  size: 15,
                                  color: da.ink2,
                                ),
                                title: '${item['title'] ?? '未命名页面'}',
                                description: item['snippet'] is String
                                    ? item['snippet'] as String
                                    : null,
                                onTap: () {
                                  final id = item['documentId'] ?? item['id'];
                                  if (id is String) {
                                    onOpenDocument(
                                      id,
                                      item['sourceBlockId'] as String?,
                                    );
                                  }
                                },
                                trailing: onOpenDocumentWindow == null
                                    ? null
                                    : Tooltip(
                                        message: '新窗口打开',
                                        child: ShadButton.ghost(
                                          height: 28,
                                          width: 28,
                                          padding: EdgeInsets.zero,
                                          onPressed: () {
                                            final id =
                                                item['documentId'] ??
                                                item['id'];
                                            if (id is String) {
                                              onOpenDocumentWindow!(
                                                id,
                                                item['sourceBlockId']
                                                    as String?,
                                              );
                                            }
                                          },
                                          child: Icon(
                                            LucideIcons.externalLink,
                                            size: 14,
                                            color: da.ink2,
                                          ),
                                        ),
                                      ),
                              ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

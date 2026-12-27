import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import 'document_mobile_layout.dart';
import 'document_reference.dart';
import 'document_touch_tree_list.dart';
import 'document_tree_controller.dart';
import 'document_tree_move.dart';

enum _FoldablePaneTab { tree, recent }

/// Wide-foldable (`>= 720dp` touch, ~840x590dp) split-pane Documents workspace:
/// left `268dp` collapsible touch-native document pane + right full-height
/// document reader/editor (or calm empty state).
class FoldableDocumentsSplitPane extends StatefulWidget {
  const FoldableDocumentsSplitPane({
    super.key,
    required this.tree,
    required this.navigation,
    required this.selectedDocumentId,
    required this.creating,
    required this.collapsed,
    required this.focusMode,
    required this.onOpenDocument,
    required this.onCreate,
    required this.onMove,
    required this.onCopyLink,
    required this.onShare,
    required this.onTrashDocument,
    required this.rightPane,
  });

  final DocumentTreeController tree;
  final DocumentNavigationController navigation;
  final String? selectedDocumentId;
  final bool creating;
  final bool collapsed;
  final bool focusMode;
  final Future<void> Function(String id) onOpenDocument;
  final Future<void> Function(String? parentId) onCreate;
  final Future<void> Function(String id) onMove;
  final Future<void> Function(String id) onCopyLink;
  final Future<void> Function(DocumentTreeItem item) onShare;
  final Future<void> Function(DocumentTreeItem item) onTrashDocument;
  final Widget rightPane;

  @override
  State<FoldableDocumentsSplitPane> createState() =>
      _FoldableDocumentsSplitPaneState();
}

class _FoldableDocumentsSplitPaneState
    extends State<FoldableDocumentsSplitPane> {
  _FoldablePaneTab _tab = _FoldablePaneTab.tree;

  Future<void> _refreshAll() =>
      Future.wait([widget.tree.refresh(), widget.navigation.refresh()]);

  double _resolvePaneWidth(BuildContext context) {
    final hinge = verticalHingeBounds(context);
    if (hinge == null) return 268.0;
    // Keep the pane clear of the physical vertical crease if it would straddle.
    if (hinge.left >= 220 && hinge.left <= 310) {
      return (hinge.left - 12).clamp(220.0, 296.0);
    }
    return 268.0;
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final paneWidth = _resolvePaneWidth(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final fitsSplit =
            !constraints.hasBoundedWidth ||
            constraints.maxWidth >= paneWidth + 200;
        final showLeftPane =
            !widget.collapsed && !widget.focusMode && fitsSplit;
        return Row(
          key: const ValueKey('foldable-documents-split-pane'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DaPanelTransition(
              open: showLeftPane,
              child: SizedBox(
                key: const ValueKey('foldable-docs-left-pane'),
                width: paneWidth,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 6, 8),
                  child: DaGlassPanel.reading(
                    radius: da.radiusPanel,
                    child: Column(
                      children: [
                        SizedBox(
                          height: 46,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: DaSegmentedControl<_FoldablePaneTab>(
                                    value: _tab,
                                    compact: true,
                                    expand: true,
                                    semanticLabel: '文档栏切换',
                                    options: const [
                                      DaSegmentedOption(
                                        key: ValueKey('foldable-docs-tab-tree'),
                                        value: _FoldablePaneTab.tree,
                                        label: '目录',
                                      ),
                                      DaSegmentedOption(
                                        key: ValueKey(
                                          'foldable-docs-tab-recent',
                                        ),
                                        value: _FoldablePaneTab.recent,
                                        label: '最近',
                                      ),
                                    ],
                                    onChanged: (next) {
                                      setState(() => _tab = next);
                                      if (next == _FoldablePaneTab.recent &&
                                          !widget.navigation.loaded) {
                                        unawaited(widget.navigation.refresh());
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 4),
                                SizedBox(
                                  width: 40,
                                  height: 40,
                                  child: Tooltip(
                                    message: '新建文档',
                                    child: Semantics(
                                      button: true,
                                      label: '新建文档',
                                      child: DaPressFeedback(
                                        focusRadius:
                                            context.da.borderRadiusRibbon,
                                        key: const ValueKey(
                                          'foldable-docs-create-button',
                                        ),
                                        variant: DaPressVariant.capsule,
                                        enabled: !widget.creating,
                                        onTap: widget.creating
                                            ? null
                                            : () => unawaited(
                                                widget.onCreate(null),
                                              ),
                                        child: Center(
                                          child: Icon(
                                            LucideIcons.plus,
                                            size: 18,
                                            color: widget.creating
                                                ? da.ink3
                                                : da.ink,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Divider(
                          height: 0.5,
                          thickness: 0.5,
                          color: da.hairline,
                        ),
                        Expanded(
                          child: ListenableBuilder(
                            listenable: widget.navigation,
                            builder: (context, _) => switch (_tab) {
                              _FoldablePaneTab.tree => DocumentTouchTreeList(
                                tree: widget.tree,
                                selectedDocumentId: widget.selectedDocumentId,
                                creating: widget.creating,
                                favorites: widget.navigation.favorites,
                                wrapInPanel: false,
                                horizontalPadding: 6,
                                bottomPadding: 16,
                                onRefresh: _refreshAll,
                                onOpen: widget.onOpenDocument,
                                onCreate: widget.onCreate,
                                onMove: widget.onMove,
                                onCopyLink: widget.onCopyLink,
                                onShare: widget.onShare,
                                onTrash: widget.onTrashDocument,
                              ),
                              _FoldablePaneTab.recent => DocumentRecentList(
                                navigation: widget.navigation,
                                treeNodes: widget.tree.nodes,
                                selectedDocumentId: widget.selectedDocumentId,
                                wrapInPanel: false,
                                horizontalPadding: 6,
                                bottomPadding: 16,
                                onRefresh: widget.navigation.refresh,
                                onOpenDocument: (id) =>
                                    unawaited(widget.onOpenDocument(id)),
                              ),
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              builder: (context, progress, leftPane) {
                if (progress <= 0.001 && !showLeftPane) {
                  return const SizedBox.shrink();
                }
                final t = progress.clamp(0.0, 1.0);
                return IgnorePointer(
                  ignoring: !showLeftPane,
                  child: ExcludeSemantics(
                    excluding: !showLeftPane,
                    child: ExcludeFocus(
                      excluding: !showLeftPane,
                      child: ClipRect(
                        clipBehavior: Clip.hardEdge,
                        child: SizedBox(
                          width: paneWidth * t,
                          child: OverflowBox(
                            alignment: Alignment.centerRight,
                            minWidth: paneWidth,
                            maxWidth: paneWidth,
                            child: leftPane,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            Expanded(child: widget.rightPane),
          ],
        );
      },
    );
  }
}

/// Clean empty state rendered in the right pane of [FoldableDocumentsSplitPane]
/// when `documentId == null`.
class FoldableDocumentsEmptyPane extends StatelessWidget {
  const FoldableDocumentsEmptyPane({
    super.key,
    required this.navigation,
    required this.treeNodes,
    required this.treePaneOpen,
    required this.creating,
    required this.onToggleTreePane,
    required this.onOpenDocument,
    required this.onCreate,
  });

  final DocumentNavigationController navigation;
  final List<dynamic> treeNodes;
  final bool treePaneOpen;
  final bool creating;
  final VoidCallback onToggleTreePane;
  final ValueChanged<String> onOpenDocument;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final now = DateTime.now();

    return Column(
      key: const ValueKey('foldable-documents-empty-pane'),
      children: [
        SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                DaIconButton(
                  key: const ValueKey('foldable-toggle-tree-pane'),
                  tooltip: treePaneOpen ? '收起文档目录' : '展开文档目录',
                  icon: LucideIcons.panelLeft,
                  size: 40,
                  iconSize: 18,
                  selected: treePaneOpen,
                  onPressed: onToggleTreePane,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '文档',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: da.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 10, 10),
            child: DaReadingSheet(
              radius: da.radiusHeroPanel,
              child: ListenableBuilder(
                listenable: navigation,
                builder: (context, _) {
                  final recent = navigation.recent.take(5).toList();
                  return Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 24,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: Icon(
                                LucideIcons.bookOpen,
                                size: 32,
                                color: da.ink3,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '选择一篇文档开始阅读或写作',
                              textAlign: TextAlign.center,
                              style: da.uiTextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: da.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '从左侧目录打开页面，或直接新建一篇文档。',
                              textAlign: TextAlign.center,
                              style: da.uiTextStyle(
                                fontSize: 13.5,
                                color: da.ink2,
                              ),
                            ),
                            const SizedBox(height: 18),
                            Center(
                              child: DaPressFeedback(
                                focusRadius: context.da.borderRadiusRibbon,
                                key: const ValueKey(
                                  'foldable-empty-create-button',
                                ),
                                variant: DaPressVariant.capsule,
                                enabled: !creating,
                                onTap: creating ? null : onCreate,
                                child: DaAnimatedSurface(
                                  duration: DaMotion.fadeFastOf(context),
                                  curve: DaMotion.snappyCurve,
                                  decoration: BoxDecoration(
                                    color: creating ? da.well : da.action,
                                    borderRadius: da.borderRadiusControl,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 22,
                                    vertical: 11,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        LucideIcons.plus,
                                        size: 16,
                                        color: creating ? da.ink3 : da.onAction,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        '新建文档',
                                        style: da.uiTextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                          color: creating
                                              ? da.ink3
                                              : da.onAction,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (recent.isNotEmpty) ...[
                              const SizedBox(height: 24),
                              Text(
                                '最近文档',
                                style: da.uiTextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: da.ink2,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Container(
                                decoration: BoxDecoration(
                                  color: da.well.withValues(alpha: 0.55),
                                  borderRadius: da.borderRadiusTile,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (var i = 0; i < recent.length; i++) ...[
                                      DaPressFeedback(
                                        focusRadius:
                                            context.da.borderRadiusRibbon,
                                        variant: DaPressVariant.row,
                                        onTap: () => onOpenDocument(
                                          recent[i]['id'] as String,
                                        ),
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            minHeight: 48,
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 8,
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  LucideIcons.fileText,
                                                  size: 16,
                                                  color: da.ink2,
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        daNonEmptyString(
                                                              recent[i]['title'],
                                                            ) ??
                                                            '无标题',
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: da.uiTextStyle(
                                                          fontSize: 14,
                                                          color: da.ink,
                                                        ),
                                                      ),
                                                      Text(
                                                        documentLocationLabel(
                                                          treeNodes,
                                                          recent[i]['id']
                                                              as String,
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: da.uiTextStyle(
                                                          fontSize: 12,
                                                          color: da.ink2,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  formatDocumentRelativeTime(
                                                    recent[i]['visitedAt'] ??
                                                        recent[i]['updatedAt'],
                                                    now,
                                                  ),
                                                  style: da.tabularTextStyle(
                                                    fontSize: 12,
                                                    color: da.ink3,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (i < recent.length - 1)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            left: 40,
                                            right: 12,
                                          ),
                                          child: Divider(
                                            height: 0.5,
                                            thickness: 0.5,
                                            color: da.hairline,
                                          ),
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

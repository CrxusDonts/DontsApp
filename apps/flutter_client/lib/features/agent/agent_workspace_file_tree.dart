import 'dart:math' as math;

import 'package:flutter/foundation.dart';
// Shares Flutter Material primitives with the workspace.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show TreeSliverIndentationType;
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_soft_theme.dart';
import 'agent_workspace_data.dart';
import 'agent_status_tag.dart';

class AgentWorkspaceFileTree extends StatefulWidget {
  const AgentWorkspaceFileTree({
    super.key,
    required this.fileTreeScope,
    required this.files,
    required this.view,
    required this.selectedPath,
    required this.compact,
    required this.iconForItem,
    required this.onSelectFile,
    required this.onOpenMaterial,
  });

  final FocusScopeNode fileTreeScope;
  final Map<String, Map<String, dynamic>> files;
  final AgentWorkspaceData view;
  final String? selectedPath;
  final bool compact;
  final IconData Function(Map<String, dynamic>) iconForItem;
  final ValueChanged<String> onSelectFile;
  final ValueChanged<Map<String, dynamic>> onOpenMaterial;

  @override
  State<AgentWorkspaceFileTree> createState() => _AgentWorkspaceFileTreeState();
}

class _AgentWorkspaceFileTreeState extends State<AgentWorkspaceFileTree> {
  final _controller = TreeSliverController();
  final _expanded = <String>{};
  final _search = TextEditingController();
  final _collapsedMatches = <String>{};
  String _filter = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _filterChanged(String value) {
    setState(() {
      _filter = value.trim().toLowerCase();
      _collapsedMatches.clear();
      _nodes = _buildNodes();
    });
  }

  late List<TreeSliverNode<String>> _nodes;

  @override
  void initState() {
    super.initState();
    _revealSelected();
    _nodes = _buildNodes();
  }

  @override
  void didUpdateWidget(AgentWorkspaceFileTree oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reveal =
        oldWidget.selectedPath != widget.selectedPath && _revealSelected();
    if (reveal ||
        !setEquals(oldWidget.files.keys.toSet(), widget.files.keys.toSet())) {
      _nodes = _buildNodes();
    }
  }

  bool _revealSelected() {
    final path = widget.selectedPath;
    if (path == null) return false;
    var changed = false;
    for (var i = path.indexOf('/'); i >= 0; i = path.indexOf('/', i + 1)) {
      if (_expanded.add(path.substring(0, i + 1))) changed = true;
    }
    return changed;
  }

  List<TreeSliverNode<String>> _buildNodes() {
    final folders = <String, Set<String>>{'': {}};
    final leaves = <String, List<String>>{};
    for (final path in widget.files.keys) {
      if (!path.toLowerCase().contains(_filter)) continue;
      var parent = '';
      for (
        var i = path.indexOf('/');
        i >= 0 && i < path.length - 1;
        i = path.indexOf('/', i + 1)
      ) {
        final folder = path.substring(0, i + 1);
        folders[parent]!.add(folder);
        folders.putIfAbsent(folder, () => {});
        parent = folder;
      }
      (leaves[parent] ??= []).add(path);
    }
    if (_filter.isEmpty) _expanded.retainWhere(folders.containsKey);
    List<TreeSliverNode<String>> nodesIn(String parent) {
      final branches = folders[parent]!.toList()..sort();
      final files = leaves[parent] ?? [];
      files.sort();
      return [
        for (final folder in branches)
          TreeSliverNode(
            folder,
            children: nodesIn(folder),
            expanded: _filter.isEmpty
                ? _expanded.contains(folder)
                : !_collapsedMatches.contains(folder),
          ),
        for (final path in files) TreeSliverNode(path),
      ];
    }

    return nodesIn('');
  }

  String? _badge(Map<String, dynamic> file) {
    if (file['role'] == 'input') return '输入';
    final category = classifyWorkspaceOutput(
      file,
      taskId: widget.view.task['id'],
      deliveries: widget.view.deliveries,
    );
    final label = switch (category) {
      WorkspaceOutputCategory.delivered => '交付',
      WorkspaceOutputCategory.draft => '草稿',
      WorkspaceOutputCategory.file || WorkspaceOutputCategory.scratch => null,
    };
    final version = file['version'];
    return [?label, if (version is int) 'v$version'].join(' ');
  }

  Widget _row(BuildContext context, TreeSliverNode<Object?> node) {
    final da = context.da;
    final path = node.content! as String;
    final folder = node.children.isNotEmpty;
    final fullName = folder ? path.substring(0, path.length - 1) : path;
    final item = widget.files[path];
    final basename = fullName.split('/').last;
    final name = switch (folder && node.depth == 0 ? fullName : '') {
      'outputs' => '产出文件',
      'inputs' => '输入文件',
      'workspace' => '脚本与过程文件',
      _ => basename.isEmpty ? fullName : basename,
    };
    final selected = !folder && path == widget.selectedPath;
    final badge = folder ? null : _badge(item!);
    final nameStyle = da.uiTextStyle(
      fontSize: 12.5,
      color: da.fg,
      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
    );
    final icon = folder
        ? (node.isExpanded ? LucideIcons.folderOpen : LucideIcons.folder)
        : widget.iconForItem(item!);
    void activate() {
      if (folder) {
        _controller.toggleNode(node);
      } else {
        widget.onSelectFile(path);
      }
    }

    final row = LayoutBuilder(
      builder: (context, constraints) {
        final indent = math.min(
          (node.depth ?? 0) * 12.0,
          constraints.maxWidth * 0.25,
        );
        return Padding(
          padding: EdgeInsetsDirectional.only(start: 4 + indent, end: 4),
          child: Row(
            children: [
              SizedBox(
                width: 14,
                child: folder
                    ? Icon(
                        node.isExpanded
                            ? LucideIcons.chevronDown
                            : LucideIcons.chevronRight,
                        size: 13,
                        color: da.fgMuted,
                      )
                    : null,
              ),
              Icon(icon, size: 15, color: selected ? da.accentFg : da.fgMuted),
              const SizedBox(width: 6),
              Expanded(
                child: folder
                    ? Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: nameStyle,
                      )
                    : DaFileName(name, style: nameStyle),
              ),
              if (badge != null && badge.isNotEmpty) ...[
                const SizedBox(width: 4),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.25,
                  ),
                  child: AgentStatusTag(
                    label: badge,
                    tone: selected
                        ? DaStatusTone.primary
                        : DaStatusTone.neutral,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
    return Semantics(
      key: ValueKey('agent-file-${folder ? 'folder' : 'leaf'}-$fullName'),
      label: [
        if (folder) '文件夹 $name，$fullName' else path,
        if (badge != null && badge.isNotEmpty) badge,
      ].join('，'),
      button: true,
      expanded: folder ? node.isExpanded : null,
      selected: folder ? null : selected,
      onTap: activate,
      child: Tooltip(
        message: fullName,
        excludeFromSemantics: true,
        child: CallbackShortcuts(
          bindings: {
            if (folder) ...{
              const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                  _controller.expandNode(node),
              const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                  _controller.collapseNode(node),
            },
          },
          child: Ink(
            decoration: selected
                ? BoxDecoration(
                    color: da.accentSoft,
                    borderRadius: da.borderRadiusRibbon,
                  )
                : null,
            child: InkWell(
              borderRadius: da.borderRadiusRibbon,
              onTap: activate,
              excludeFromSemantics: true,
              child: Builder(
                builder: (inkContext) => Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) => Focus.of(inkContext).requestFocus(),
                  child: ExcludeSemantics(child: row),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final scale = MediaQuery.textScalerOf(context);
    final extent = math.max(widget.compact ? 48.0 : 34.0, scale.scale(14) + 16);
    return Material(
      color: widget.compact ? Colors.transparent : da.glassClear,
      child: Column(
        children: [
          if (widget.files.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
              child: TextField(
                key: const ValueKey('agent-workspace-file-search'),
                controller: _search,
                onChanged: _filterChanged,
                style: da.uiTextStyle(fontSize: 12.5),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '筛选文件',
                  prefixIcon: const Icon(LucideIcons.search, size: 14),
                  prefixIconConstraints: const BoxConstraints(minWidth: 28),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  suffixIconConstraints: const BoxConstraints(minWidth: 28),
                  suffixIcon: _filter.isEmpty
                      ? null
                      : AgentSoftIconButton(
                          tooltip: '清空文件筛选',
                          icon: LucideIcons.x,
                          size: 28,
                          onPressed: () {
                            _search.clear();
                            _filterChanged('');
                          },
                        ),
                ),
              ),
            ),
          Expanded(
            child: FocusScope(
              node: widget.fileTreeScope,
              child: CustomScrollView(
                primary: false,
                slivers: [
                  if (_nodes.isEmpty && _filter.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          '没有匹配的文件',
                          style: da.uiTextStyle(fontSize: 12, color: da.ink2),
                        ),
                      ),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.all(6),
                    sliver: TreeSliver<String>(
                      tree: _nodes,
                      controller: _controller,
                      indentation: TreeSliverIndentationType.none,
                      toggleAnimationStyle: DaMotion.isReduced(context)
                          ? AnimationStyle.noAnimation
                          : null,
                      treeRowExtentBuilder: (_, _) => extent,
                      onNodeToggle: (node) {
                        final path = node.content! as String;
                        if (_filter.isNotEmpty) {
                          if (node.isExpanded) {
                            _collapsedMatches.remove(path);
                          } else {
                            _collapsedMatches.add(path);
                          }
                        } else if (node.isExpanded) {
                          _expanded.add(path);
                        } else {
                          _expanded.remove(path);
                        }
                      },
                      treeNodeBuilder: (context, node, _) =>
                          _row(context, node),
                    ),
                  ),
                  if (widget.view.materials.isNotEmpty && _filter.isEmpty)
                    SliverList.list(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 8, 4),
                          child: Semantics(
                            header: true,
                            child: Text(
                              '参考来源',
                              style: da.uiTextStyle(
                                fontSize: 12,
                                color: da.fgMuted,
                              ),
                            ),
                          ),
                        ),
                        for (final material in widget.view.materials)
                          ListTile(
                            dense: true,
                            minTileHeight: extent,
                            minLeadingWidth: 16,
                            horizontalTitleGap: 6,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                            ),
                            leading: Icon(
                              LucideIcons.bookOpen,
                              size: 15,
                              color: da.fgMuted,
                            ),
                            title: Text(
                              '${material['title'] ?? '材料'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: da.uiTextStyle(fontSize: 12.5),
                            ),
                            onTap: () => widget.onOpenMaterial(material),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/responsive_layout.dart';
import '../../ui/core/ui_core.dart';
import 'agent_workspace_file_tree.dart';
import 'agent_protocol.dart';
import 'agent_workspace_data.dart';

/// Browses files and reference materials in the current workspace snapshot.
class AgentWorkspaceFiles extends StatelessWidget {
  const AgentWorkspaceFiles({
    super.key,
    required this.view,
    required this.selected,
    required this.selectedPath,
    required this.requestedPath,
    required this.browsingFiles,
    required this.fileTreeScope,
    required this.onBrowseFiles,
    required this.iconForItem,
    required this.buildAssetPreview,
    required this.onSelectFile,
    required this.onOpenMaterial,
  });

  final AgentWorkspaceData view;
  final bool browsingFiles;
  final FocusScopeNode fileTreeScope;
  final VoidCallback onBrowseFiles;
  final Map<String, dynamic>? selected;
  final String? selectedPath, requestedPath;
  final IconData Function(Map<String, dynamic>) iconForItem;
  final Widget Function(BuildContext, Map<String, dynamic>) buildAssetPreview;
  final ValueChanged<String> onSelectFile;
  final ValueChanged<Map<String, dynamic>> onOpenMaterial;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final selected = this.selected;
    final target = requestedPath;
    final files = {for (final file in view.files) workspaceFilePath(file): file}
      ..remove('');
    if (files.isEmpty && view.materials.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (view.sandbox.isNotEmpty) _sandboxStatusStrip(context, view),
          Expanded(
            child: DaEmptyState(
              icon: LucideIcons.fileCode,
              title: target == null ? '暂无文件' : '找不到工作区文件：$target',
            ),
          ),
        ],
      );
    }

    if (files.isEmpty && view.materials.isNotEmpty) {
      return FocusScope(
        node: fileTreeScope,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: <Widget>[
            if (view.sandbox.isNotEmpty) ...<Widget>[
              _sandboxStatusStrip(context, view, boxed: true),
              const SizedBox(height: 12),
            ],
            SettingsGroup(
              title: '参考来源',
              children: <Widget>[
                for (final material in view.materials)
                  SettingsRow(
                    leading: Icon(
                      LucideIcons.bookOpen,
                      size: 15,
                      color: da.fgMuted,
                    ),
                    title: '${material['title'] ?? '材料'}',
                    description:
                        '${agentMap(material['card'])['summary'] ?? '修订 ${material['revision'] ?? '—'}'}',
                    trailing: Icon(
                      LucideIcons.chevronRight,
                      size: 15,
                      color: da.fgFaint,
                    ),
                    onTap: () => onOpenMaterial(material),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    final preview = selected == null
        ? DaEmptyState(
            icon: LucideIcons.fileCode,
            title: target == null ? '暂无文件' : '找不到工作区文件：$target',
          )
        : selected['assetId'] is String
        ? buildAssetPreview(context, selected)
        : Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                '$selectedPath\n仅在沙箱临时目录中，尚未持久化为可下载文件。',
                textAlign: TextAlign.center,
                style: da.uiTextStyle(fontSize: 12.5, color: da.fgMuted),
              ),
            ),
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        final sideBySide =
            !isCompactViewport(context) && constraints.maxWidth >= 400;
        final tree = AgentWorkspaceFileTree(
          fileTreeScope: fileTreeScope,
          files: files,
          view: view,
          selectedPath: selectedPath,
          compact: !sideBySide,
          iconForItem: iconForItem,
          onSelectFile: onSelectFile,
          onOpenMaterial: onOpenMaterial,
        );
        if (sideBySide) {
          return Row(
            children: [
              SizedBox(
                width: (constraints.maxWidth * 0.38).clamp(148.0, 224.0),
                child: Column(
                  children: [
                    Expanded(child: tree),
                    if (view.sandbox.isNotEmpty)
                      _sandboxStatusStrip(context, view, topBorder: true),
                  ],
                ),
              ),
              VerticalDivider(width: 0.5, thickness: 0.5, color: da.hairline),
              Expanded(child: preview),
            ],
          );
        }

        final showTree = browsingFiles || requestedPath == null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (view.sandbox.isNotEmpty) _sandboxStatusStrip(context, view),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Visibility(
                    visible: showTree,
                    maintainState: true,
                    child: tree,
                  ),
                  if (!showTree)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            key: const ValueKey('agent-file-tree-back'),
                            onPressed: onBrowseFiles,
                            icon: const Icon(LucideIcons.folderTree, size: 16),
                            label: const Text('文件树'),
                          ),
                        ),
                        Expanded(child: preview),
                      ],
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class AgentWorkspaceTerminal extends StatelessWidget {
  const AgentWorkspaceTerminal({super.key, required this.view});

  final AgentWorkspaceData view;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    if (view.commands.isEmpty) {
      return const DaEmptyState(icon: LucideIcons.terminal, title: '暂无终端记录');
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        for (final command in view.commands)
          _TerminalCommandCard(
            command: command,
            initiallyExpanded: view.commands.length <= 2,
          ),
        if (view.sandbox.isNotEmpty) ...<Widget>[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '沙箱状态：${_sandboxStatusLabel(view.sandbox['status'])} · '
              '${view.sandbox['allowInternet'] == true ? '已允许联网' : '离线隔离'}',
              style: da.uiTextStyle(fontSize: 11.5, color: da.fgFaint),
            ),
          ),
        ],
      ],
    );
  }
}

Widget _sandboxStatusStrip(
  BuildContext context,
  AgentWorkspaceData view, {
  bool topBorder = false,
  bool boxed = false,
}) {
  final da = context.da;
  final status = _sandboxStatusLabel(view.sandbox['status']);
  final network = view.sandbox['allowInternet'] == true ? '允许联网' : '离线隔离';
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: boxed
        ? BoxDecoration(
            color: da.well.withValues(alpha: 0.45),
            borderRadius: da.borderRadiusTile,
            border: Border.all(color: da.hairline, width: 0.5),
          )
        : BoxDecoration(
            color: da.well.withValues(alpha: 0.35),
            border: topBorder
                ? Border(top: BorderSide(color: da.hairline, width: 0.5))
                : Border(bottom: BorderSide(color: da.hairline, width: 0.5)),
          ),
    child: Row(
      children: <Widget>[
        Icon(LucideIcons.terminal, size: 13, color: da.fgMuted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '沙箱 · $status · $network',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: da.uiTextStyle(fontSize: 11.5, color: da.fgMuted),
          ),
        ),
      ],
    ),
  );
}

String _sandboxStatusLabel(Object? raw) => switch (raw) {
  'ready' => '已就绪',
  'running' => '运行中',
  'idle' => '空闲',
  'starting' => '启动中',
  'stopped' => '已停止',
  'failed' || 'error' => '异常',
  _ => '未知',
};

class AgentWorkspaceItemPill extends StatefulWidget {
  const AgentWorkspaceItemPill({
    super.key,
    required this.icon,
    required this.label,
    this.badge,
    this.isFile = false,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String? badge;
  final bool isFile;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<AgentWorkspaceItemPill> createState() => _AgentWorkspaceItemPillState();
}

class _AgentWorkspaceItemPillState extends State<AgentWorkspaceItemPill> {
  double? _stripWidth;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final width = DaHorizontalStrip.widthOf(context);
    if (widget.selected && width != _stripWidth) _reveal();
    _stripWidth = width;
  }

  @override
  void didUpdateWidget(AgentWorkspaceItemPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected &&
        (!oldWidget.selected ||
            oldWidget.label != widget.label ||
            oldWidget.badge != widget.badge)) {
      _reveal();
    }
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.selected) return;
      final strip = Scrollable.maybeOf(context, axis: Axis.horizontal);
      final target = context.findRenderObject();
      if (strip != null && target != null) {
        strip.position.ensureVisible(target, alignment: 0.5);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final style = da.uiTextStyle(
      fontSize: 11.5,
      fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w400,
      color: widget.selected ? da.fg : da.ink2,
    );
    return Tooltip(
      message: widget.label,
      excludeFromSemantics: true,
      child: Semantics(
        selected: widget.selected,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 196),
          child: TextButton(
            onPressed: widget.onTap,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              minimumSize: const Size(0, 27),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: da.borderRadiusControl,
              ),
              backgroundColor: widget.selected ? da.segmentThumb : da.well,
              overlayColor: da.accentFg,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              children: [
                Icon(
                  widget.icon,
                  size: 12.5,
                  color: widget.selected ? da.accentFg : da.ink2,
                ),
                Flexible(
                  child: widget.isFile
                      ? DaFileName(widget.label, style: style)
                      : Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style,
                        ),
                ),
                if (widget.badge case final badge?)
                  Text(
                    badge,
                    style: da.monoTextStyle(
                      fontSize: 10,
                      color: widget.selected ? da.tintFg : da.ink2,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TerminalCommandCard extends StatefulWidget {
  const _TerminalCommandCard({
    required this.command,
    required this.initiallyExpanded,
  });

  final Map<String, dynamic> command;
  final bool initiallyExpanded;

  @override
  State<_TerminalCommandCard> createState() => _TerminalCommandCardState();
}

class _TerminalCommandCardState extends State<_TerminalCommandCard> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final command = widget.command;
    final state = command['state'];
    final exitCode = command['exitCode'];
    final stdout = '${command['stdout'] ?? ''}';
    final stderr = '${command['stderr'] ?? ''}';
    final hasOutput = stdout.isNotEmpty || stderr.isNotEmpty;
    final ok =
        exitCode == 0 ||
        (exitCode == null && const {'completed', 'succeeded'}.contains(state));
    final failed =
        (exitCode is int && exitCode != 0) ||
        const {'failed', 'timed_out'}.contains(state);
    final statusLabel =
        const {
          'running': '执行中',
          'completed': '已完成',
          'succeeded': '已完成',
          'failed': '失败',
          'cancelled': '已取消',
          'timed_out': '已超时',
          'queued': '排队中',
        }[state] ??
        '${state ?? '未知'}';
    final exitText = exitCode != null ? 'exit $exitCode' : statusLabel;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: da.codeBg,
        borderRadius: da.borderRadiusTile,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            onTap: hasOutput
                ? () => setState(() => _expanded = !_expanded)
                : null,
            child: Container(
              color: da.codeHead,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: <Widget>[
                  Text(
                    '\$',
                    style: da.monoTextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: da.codeMuted,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: SelectableText(
                      '${command['command'] ?? '命令'}',
                      style: da.monoTextStyle(fontSize: 12.5, color: da.codeFg),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: ok
                          ? da.success.withValues(alpha: 0.18)
                          : failed
                          ? da.danger.withValues(alpha: 0.2)
                          : da.codeBg,
                      borderRadius: da.borderRadiusFull,
                    ),
                    child: Text(
                      exitText,
                      style: da.monoTextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: ok
                            ? da.success
                            : failed
                            ? da.danger
                            : da.codeMuted,
                      ),
                    ),
                  ),
                  if (hasOutput) ...<Widget>[
                    const SizedBox(width: 6),
                    DaDisclosureChevron(
                      expanded: _expanded,
                      size: 14,
                      color: da.codeMuted,
                    ),
                  ],
                ],
              ),
            ),
          ),
          DaAnimatedDisclosure(
            expanded: _expanded && hasOutput,
            child: _expanded && hasOutput
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (stdout.isNotEmpty) ...<Widget>[
                          Text(
                            '标准输出',
                            style: da.uiTextStyle(
                              fontSize: 11,
                              color: da.codeMuted,
                            ),
                          ),
                          const SizedBox(height: 4),
                          SelectableText(
                            stdout,
                            style: da.monoTextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: da.codeFg,
                            ),
                          ),
                        ],
                        if (stderr.isNotEmpty) ...<Widget>[
                          if (stdout.isNotEmpty) const SizedBox(height: 10),
                          Text(
                            '标准错误',
                            style: da.uiTextStyle(
                              fontSize: 11,
                              color: da.danger,
                            ),
                          ),
                          const SizedBox(height: 4),
                          SelectableText(
                            stderr,
                            style: da.monoTextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: da.danger,
                            ),
                          ),
                        ],
                        if (command['truncated'] == true) ...<Widget>[
                          const SizedBox(height: 6),
                          Text(
                            '输出已截断',
                            style: da.uiTextStyle(
                              fontSize: 11,
                              color: da.codeMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

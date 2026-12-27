// Shares Flutter Material primitives with workspace widgets.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../ui/core/ui_core.dart';
import 'rich_block_schema.dart';
import 'rich_mindmap_canvas.dart';

/// Native interactive read-only mind map renderer for Flutter Agent conversations.
/// Uses pure Dart layout + [CustomPaint] cubic curves + [InteractiveViewer]
/// (no WebView, no BackdropFilter overlay).
class RichMindMapBlock extends StatefulWidget {
  const RichMindMapBlock({super.key, required this.data});

  final RichMindMapData data;

  @override
  State<RichMindMapBlock> createState() => _RichMindMapBlockState();
}

class _RichMindMapBlockState extends State<RichMindMapBlock> {
  final Set<String> _collapsedIds = <String>{};
  String? _selectedId;
  bool _noteDismissed = false;
  final TransformationController _transform = TransformationController();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  RichMindMapNode? _findNode(RichMindMapNode node, String id) {
    if (node.id == id) return node;
    for (final child in node.children) {
      final hit = _findNode(child, id);
      if (hit != null) return hit;
    }
    return null;
  }

  void _toggleCollapse(String nodeId) {
    setState(() {
      if (!_collapsedIds.remove(nodeId)) {
        _collapsedIds.add(nodeId);
      }
    });
  }

  void _selectNode(String nodeId) {
    setState(() {
      _selectedId = nodeId;
      _noteDismissed = false;
    });
  }

  void _zoomBy(double factor) {
    final currentScale = _transform.value.getMaxScaleOnAxis();
    final nextScale = (currentScale * factor).clamp(0.4, 2.0);
    final ratio = nextScale / currentScale;
    final matrix = Matrix4.copy(_transform.value);
    matrix.scaleByDouble(ratio, ratio, 1.0, 1.0);
    _transform.value = matrix;
  }

  void _resetZoom() {
    _transform.value = Matrix4.identity();
  }

  void _openFullscreen(BuildContext context) {
    final da = context.da;
    showDaDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: da.readingSurfaceSolid,
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(
          borderRadius: da.borderRadiusHeroPanel,
          side: BorderSide(color: da.hairline, width: 0.5),
        ),
        child: SizedBox(
          width: double.infinity,
          height: MediaQuery.sizeOf(dialogContext).height * 0.82,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: da.well.withValues(alpha: 0.55),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                  border: Border(
                    bottom: BorderSide(color: da.hairline, width: 0.5),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(LucideIcons.network, size: 15, color: da.accentFg),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.data.root.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: da.uiTextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: da.ink,
                        ),
                      ),
                    ),
                    Text(
                      '${widget.data.nodeCount} 个节点',
                      style: da.tabularTextStyle(
                        fontSize: 11.5,
                        color: da.ink2,
                      ),
                    ),
                    const SizedBox(width: 10),
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: Text(
                        '完成',
                        style: da.uiTextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: da.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: RichMindMapCanvasView(
                  data: widget.data,
                  collapsedIds: _collapsedIds,
                  selectedId: _selectedId,
                  onToggleCollapse: _toggleCollapse,
                  onSelectNode: _selectNode,
                  fullscreen: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final selectedNode = _selectedId == null
        ? null
        : _findNode(widget.data.root, _selectedId!);
    final showNote =
        selectedNode != null &&
        (selectedNode.note?.trim().isNotEmpty ?? false) &&
        !_noteDismissed;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          height: 280,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: RichMindMapCanvasView(
                  data: widget.data,
                  collapsedIds: _collapsedIds,
                  selectedId: _selectedId,
                  onToggleCollapse: _toggleCollapse,
                  onSelectNode: _selectNode,
                  controller: _transform,
                  fullscreen: false,
                ),
              ),
              Positioned(
                right: 10,
                bottom: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: da.readingSurfaceSolid.withValues(alpha: 0.94),
                    borderRadius: da.borderRadiusFull,
                    border: Border.all(color: da.hairline, width: 0.5),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _MiniCanvasButton(
                        tooltip: '缩小画布',
                        icon: LucideIcons.minus,
                        onPressed: () => _zoomBy(0.85),
                      ),
                      _MiniCanvasButton(
                        tooltip: '重置缩放',
                        icon: LucideIcons.scan,
                        onPressed: _resetZoom,
                      ),
                      _MiniCanvasButton(
                        tooltip: '放大画布',
                        icon: LucideIcons.plus,
                        onPressed: () => _zoomBy(1.15),
                      ),
                      Container(
                        width: 0.5,
                        height: 12,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        color: da.hairline,
                      ),
                      _MiniCanvasButton(
                        tooltip: '全屏查看思维导图',
                        icon: LucideIcons.maximize2,
                        onPressed: () => _openFullscreen(context),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (showNote)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: da.well.withValues(alpha: 0.5),
              border: Border(top: BorderSide(color: da.hairline, width: 0.5)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  constraints: const BoxConstraints(maxWidth: 140),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: da.accentSoft,
                    borderRadius: da.borderRadiusRibbon,
                  ),
                  child: Text(
                    selectedNode.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: da.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SelectableText(
                    selectedNode.note!,
                    style: da.uiTextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: da.ink2,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '关闭备注',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 24,
                    minHeight: 24,
                  ),
                  icon: Icon(LucideIcons.x, size: 13, color: da.ink3),
                  onPressed: () => setState(() => _noteDismissed = true),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MiniCanvasButton extends StatelessWidget {
  const _MiniCanvasButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
      icon: Icon(icon, size: 13, color: da.ink2),
    );
  }
}

import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../ui/core/ui_core.dart';
import 'agent_workspace_data.dart';
import 'agent_workspace_text.dart';

class AgentWorkspaceTable extends StatefulWidget {
  const AgentWorkspaceTable({
    super.key,
    required this.source,
    required this.tsv,
    this.showSource,
    this.onShowSourceChanged,
    this.framed = false,
  });

  final String source;
  final bool tsv;
  final bool? showSource;
  final ValueChanged<bool>? onShowSourceChanged;
  final bool framed;

  @override
  State<AgentWorkspaceTable> createState() => _AgentWorkspaceTableState();
}

class _AgentWorkspaceTableState extends State<AgentWorkspaceTable> {
  static const double _indexWidth = 44;
  static const double _cellWidth = 156;
  late WorkspaceDelimitedTable _table;
  bool _showSource = false;

  bool get _isShowingSource => widget.showSource ?? _showSource;

  void _setShowSource(bool value) {
    if (widget.onShowSourceChanged case final callback?) {
      callback(value);
    } else {
      setState(() => _showSource = value);
    }
  }

  @override
  void initState() {
    super.initState();
    _table = WorkspaceDelimitedTable.parse(widget.source, tsv: widget.tsv);
  }

  @override
  void didUpdateWidget(covariant AgentWorkspaceTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.source != oldWidget.source || widget.tsv != oldWidget.tsv) {
      _table = WorkspaceDelimitedTable.parse(widget.source, tsv: widget.tsv);
    }
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final controlled = widget.showSource != null;
    final format = _table.delimiter == '\t' ? 'TSV' : 'CSV';
    final summary =
        '${_table.rows.length} 行 · ${_table.headers.length} 列 · $format'
        '${_table.truncated ? '（已截断预览）' : ''}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: widget.framed
              ? const EdgeInsets.symmetric(horizontal: 12, vertical: 7)
              : const EdgeInsets.only(bottom: 8),
          decoration: widget.framed
              ? BoxDecoration(
                  color: da.well.withValues(alpha: 0.35),
                  border: Border(
                    bottom: BorderSide(color: da.hairline, width: 0.5),
                  ),
                )
              : null,
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              if (!controlled)
                AgentWorkspacePreviewMode(
                  label: '表格显示方式',
                  primary: '预览',
                  showSource: _isShowingSource,
                  onChanged: _setShowSource,
                ),
              Text(
                summary,
                style: da
                    .monoTextStyle(fontSize: 11.5, color: da.fgMuted)
                    .copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _isShowingSource
              ? AgentWorkspaceSource(
                  source: widget.source,
                  framed: widget.framed,
                )
              : _buildTable(),
        ),
        if (_table.truncated && !_isShowingSource)
          Container(
            padding: widget.framed
                ? const EdgeInsets.symmetric(horizontal: 12, vertical: 7)
                : const EdgeInsets.only(top: 8),
            decoration: widget.framed
                ? BoxDecoration(
                    color: da.well.withValues(alpha: 0.35),
                    border: Border(
                      top: BorderSide(color: da.hairline, width: 0.5),
                    ),
                  )
                : null,
            child: Text(
              '最多预览前 200 行、50 列和约 52 万字符。请下载查看完整数据。',
              style: da.uiTextStyle(fontSize: 11.5, color: da.fgMuted),
            ),
          ),
      ],
    );
  }

  Widget _buildTable() {
    if (_table.headers.isEmpty) return const Center(child: Text('表格内容为空。'));
    final da = context.da;
    final colCount = _table.headers.length;
    final naturalWidth = _indexWidth + colCount * _cellWidth;
    final content = LayoutBuilder(
      builder: (context, constraints) {
        final tableWidth = constraints.hasBoundedWidth
            ? math.max(constraints.maxWidth, naturalWidth)
            : naturalWidth;
        final cellWidth = colCount > 0
            ? (tableWidth - _indexWidth) / colCount
            : _cellWidth;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: tableWidth,
            height: constraints.maxHeight,
            child: Column(
              children: [
                ColoredBox(
                  color: da.well,
                  child: _row(
                    _table.headers,
                    cellWidth: cellWidth,
                    index: '#',
                    heading: true,
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: _table.rows.length,
                    itemBuilder: (_, index) => _row(
                      _table.rows[index],
                      cellWidth: cellWidth,
                      index: '${index + 1}',
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (widget.framed) {
      return ColoredBox(color: da.readingSurfaceSolid, child: content);
    }
    return Container(
      decoration: BoxDecoration(
        color: da.readingSurfaceSolid,
        borderRadius: da.borderRadiusTile,
        border: Border.all(color: da.hairline, width: 0.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }

  Widget _row(
    List<String> cells, {
    required double cellWidth,
    required String index,
    bool heading = false,
  }) => Row(
    children: [
      _cell(index, _indexWidth, heading: heading),
      for (var i = 0; i < _table.headers.length; i++)
        _cell(
          i < cells.length ? cells[i] : '',
          cellWidth,
          heading: heading,
          showRightBorder: i < _table.headers.length - 1,
        ),
    ],
  );

  Widget _cell(
    String value,
    double width, {
    required bool heading,
    bool showRightBorder = true,
  }) {
    final da = context.da;
    final singleLine = truncateWorkspaceText(
      value,
      320,
    ).replaceAll(RegExp(r'[\r\n]+'), ' ');
    final label = singleLine.length == value.length
        ? singleLine
        : '$singleLine…';
    return SizedBox(
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: da.hairline, width: 0.5),
            right: showRightBorder
                ? BorderSide(color: da.hairline, width: 0.5)
                : BorderSide.none,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Semantics(
            header: heading,
            child: SelectableText(
              label,
              maxLines: 1,
              style: da
                  .uiTextStyle(
                    fontSize: 12.5,
                    fontWeight: heading ? FontWeight.w600 : FontWeight.w400,
                    color: heading ? da.fg : da.fgMuted,
                  )
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ),
      ),
    );
  }
}

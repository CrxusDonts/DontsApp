// Shares Flutter Material primitives with workspace widgets.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../ui/core/ui_core.dart';
import 'rich_block_schema.dart';
import 'rich_chart_block.dart';
import 'rich_metrics_block.dart';
import 'rich_mindmap_block.dart';
import 'rich_tabs_block.dart';
import 'rich_timeline_block.dart';

/// Dispatches a `dontsapp-*` v1 JSON block into its Native Flutter widget,
/// handling streaming states and invalid JSON source fallback gracefully.
class RichBlockView extends StatelessWidget {
  const RichBlockView({
    super.key,
    required this.language,
    required this.source,
    this.streaming = false,
  });

  final String language;
  final String source;
  final bool streaming;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final parsed = parseRichBlock(language, source, streaming: streaming);

    return switch (parsed) {
      RichBlockParsedChart(:final data) => RichChartBlock(data: data),
      RichBlockParsedMetrics(:final data) => RichMetricsBlock(data: data),
      RichBlockParsedTimeline(:final data) => RichTimelineBlock(data: data),
      RichBlockParsedTabs(:final data) => RichTabsBlock(data: data),
      RichBlockParsedMindMap(:final data) => RichMindMapBlock(data: data),
      RichBlockParseFailure() when streaming => Row(
        children: <Widget>[
          DaSpinner(color: da.accentFg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '正在生成${richBlockKindLabel(language)}…',
              style: da.uiTextStyle(fontSize: 12.5, color: da.fgMuted),
            ),
          ),
        ],
      ),
      RichBlockParseFailure(:final error) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: da.warningTint,
              borderRadius: da.borderRadiusRibbon,
              border: Border.all(
                color: da.warning.withValues(alpha: 0.3),
                width: 0.5,
              ),
            ),
            child: Text(
              '无法按${richBlockKindLabel(language)}渲染：$error。${richBlockFormatHint(language)}',
              style: da.uiTextStyle(fontSize: 12, color: da.warning),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(
              source,
              style: da.monoTextStyle(
                fontSize: 12.5,
                height: 1.6,
                color: da.fg,
              ),
            ),
          ),
        ],
      ),
    };
  }
}

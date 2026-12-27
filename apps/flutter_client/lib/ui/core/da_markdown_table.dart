// Shares Flutter Material primitives with workspace markdown tables.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'da_responsive.dart';
import 'da_status.dart';
import 'da_table.dart';
import 'da_toast.dart';
import 'da_tokens.dart';

/// Serializes parsed [CustomTableRow] cells into GitHub-flavored Markdown.
String daMarkdownTableToMarkdown(List<CustomTableRow> rows) {
  if (rows.isEmpty) return '';
  String escapeCell(String raw) =>
      raw.trim().replaceAll('|', r'\|').replaceAll(RegExp(r'\r?\n'), ' ');
  final colCount = rows.fold<int>(
    0,
    (max, row) => row.fields.length > max ? row.fields.length : max,
  );
  if (colCount == 0) return '';
  final buffer = StringBuffer();
  String formatRow(CustomTableRow row) {
    final cells = List<String>.generate(
      colCount,
      (i) => i < row.fields.length ? escapeCell(row.fields[i].data) : '',
    );
    return '| ${cells.join(' | ')} |';
  }

  final first = rows.first;
  buffer.writeln(formatRow(first));
  final alignments = List<String>.generate(colCount, (i) {
    final align = i < first.fields.length
        ? first.fields[i].alignment
        : TextAlign.left;
    return switch (align) {
      TextAlign.center => ':---:',
      TextAlign.right => '---:',
      _ => '---',
    };
  });
  buffer.writeln('| ${alignments.join(' | ')} |');
  for (var i = 1; i < rows.length; i++) {
    buffer.writeln(formatRow(rows[i]));
  }
  return buffer.toString().trimRight();
}

/// Shared Native-styled Markdown table with proportional column sizing,
/// horizontal overflow scrolling, optional header toolbar, and cell alignment.
class DaMarkdownTable extends StatelessWidget {
  const DaMarkdownTable({
    super.key,
    required this.rows,
    required this.textStyle,
    required this.config,
    this.showHeader = false,
    this.copyButtonKey,
    this.onCopyMarkdown,
    this.margin = const EdgeInsets.symmetric(vertical: 10),
    this.borderRadius,
    this.boxShadow,
    this.headerRowColor,
    this.evenRowColor,
    this.cellTextStyle,
    this.headerTextStyle,
    this.useDollarSignsForLatex = false,
    this.html = true,
    this.inlineCodeStyle,
  });

  final List<CustomTableRow> rows;
  final TextStyle textStyle;
  final GptMarkdownConfig config;
  final bool showHeader;
  final Key? copyButtonKey;
  final Future<void> Function(String markdown)? onCopyMarkdown;
  final EdgeInsetsGeometry margin;
  final BorderRadius? borderRadius;
  final List<BoxShadow>? boxShadow;
  final Color? headerRowColor;
  final Color? evenRowColor;
  final TextStyle? cellTextStyle;
  final TextStyle? headerTextStyle;
  final bool useDollarSignsForLatex;
  final bool html;
  final InlineCodeStyle? inlineCodeStyle;

  Future<void> _handleCopy(BuildContext context) async {
    final md = daMarkdownTableToMarkdown(rows);
    if (onCopyMarkdown case final customCopy?) {
      await customCopy(md);
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: md));
      if (context.mounted) {
        showDaToast(context, '已复制表格 Markdown');
      }
    } on PlatformException {
      if (context.mounted) {
        showDaToast(context, '无法复制表格。', tone: DaStatusTone.warning);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    if (rows.isEmpty) return const SizedBox.shrink();
    final colCount = rows.fold<int>(
      0,
      (max, row) => row.fields.length > max ? row.fields.length : max,
    );
    if (colCount == 0) return const SizedBox.shrink();

    final resolvedCellStyle =
        cellTextStyle ??
        textStyle.copyWith(
          fontSize: (textStyle.fontSize ?? 14) - 0.5,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        );
    final resolvedHeaderStyle =
        headerTextStyle ??
        resolvedCellStyle.copyWith(fontWeight: FontWeight.w600, color: da.ink);
    final resolvedHeaderRowColor =
        headerRowColor ?? da.well.withValues(alpha: 0.65);
    final resolvedEvenRowColor =
        evenRowColor ?? da.well.withValues(alpha: 0.25);

    final table = DaScrollableTable(
      child: Table(
        textDirection: config.textDirection,
        defaultColumnWidth: const DaProportionalTableColumnWidth(),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder(
          horizontalInside: BorderSide(color: da.hairline, width: 0.5),
          verticalInside: BorderSide(
            color: da.hairline.withValues(alpha: 0.65),
            width: 0.5,
          ),
        ),
        children: <TableRow>[
          for (var r = 0; r < rows.length; r++)
            TableRow(
              decoration: rows[r].isHeader
                  ? BoxDecoration(color: resolvedHeaderRowColor)
                  : r.isEven
                  ? BoxDecoration(color: resolvedEvenRowColor)
                  : null,
              children: List<Widget>.generate(colCount, (c) {
                final field = c < rows[r].fields.length
                    ? rows[r].fields[c]
                    : null;
                final raw = field?.data.trim() ?? '';
                final cell = Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: raw.isEmpty
                      ? const SizedBox.shrink()
                      : GptMarkdown(
                          raw,
                          style: rows[r].isHeader
                              ? resolvedHeaderStyle
                              : resolvedCellStyle,
                          html: html,
                          useDollarSignsForLatex: useDollarSignsForLatex,
                          inlineCodeStyle: inlineCodeStyle,
                          inlineLinkBuilder: config.inlineLinkBuilder,
                          onLinkTap: config.onLinkTap,
                        ),
                );
                return switch (field?.alignment) {
                  TextAlign.center => Center(child: cell),
                  TextAlign.right => Align(
                    alignment: Alignment.centerRight,
                    child: cell,
                  ),
                  _ => cell,
                };
              }),
            ),
        ],
      ),
    );

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: da.readingSurfaceSolid,
        borderRadius: borderRadius ?? da.borderRadiusRibbon,
        border: Border.all(color: da.hairline, width: 0.5),
        boxShadow: boxShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: showHeader
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _DaMarkdownTableHeader(
                  bodyRows: rows.where((r) => !r.isHeader).length,
                  colCount: colCount,
                  copyButtonKey: copyButtonKey,
                  onCopy: () => _handleCopy(context),
                ),
                table,
              ],
            )
          : table,
    );
  }
}

class _DaMarkdownTableHeader extends StatelessWidget {
  const _DaMarkdownTableHeader({
    required this.bodyRows,
    required this.colCount,
    required this.copyButtonKey,
    required this.onCopy,
  });

  final int bodyRows;
  final int colCount;
  final Key? copyButtonKey;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final compact = isCompactViewport(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: da.well.withValues(alpha: 0.65),
        border: Border(bottom: BorderSide(color: da.hairline, width: 0.5)),
      ),
      child: Row(
        children: <Widget>[
          Icon(LucideIcons.table2, size: 13, color: da.ink2),
          const SizedBox(width: 6),
          Text(
            '表格',
            style: da.uiTextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: da.ink2,
            ),
          ),
          if (bodyRows > 0) ...<Widget>[
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                '$bodyRows 行 × $colCount 列',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: da
                    .uiTextStyle(fontSize: 11.5, color: da.ink3)
                    .copyWith(
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
              ),
            ),
          ],
          const Spacer(),
          Tooltip(
            message: '复制表格 Markdown',
            child: InkWell(
              key: copyButtonKey,
              borderRadius: da.borderRadiusControl,
              onTap: onCopy,
              child: Container(
                constraints: BoxConstraints(
                  minHeight: compact ? 36 : 24,
                  minWidth: compact ? 44 : 24,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(LucideIcons.copy, size: 12, color: da.ink2),
                      const SizedBox(width: 4),
                      Text(
                        '复制',
                        style: da.uiTextStyle(fontSize: 11.5, color: da.ink2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

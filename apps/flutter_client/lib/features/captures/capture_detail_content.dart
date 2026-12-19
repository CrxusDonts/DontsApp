// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

import 'capture_attachments.dart';
import 'capture_images.dart';
import 'capture_markdown.dart';
import 'capture_models.dart';
import 'capture_widgets.dart';

/// Raw note or quote text block rendered in [CaptureDetailPane].
class CaptureDetailRawBody extends StatelessWidget {
  const CaptureDetailRawBody({super.key, required this.card});

  final Map<String, dynamic> card;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final raw = '${card['rawText']}';
    final isQuote = card['kind'] == 'quote';
    final content = SelectableText(
      raw,
      style: da.uiTextStyle(
        fontSize: isQuote ? 14.5 : 14,
        height: isQuote ? 1.85 : 1.8,
        color: da.ink,
      ),
    );
    if (!isQuote) return content;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: da.well.withValues(alpha: 0.65),
        borderRadius: da.borderRadiusRibbon,
        border: Border(left: BorderSide(color: da.amber, width: 2.5)),
      ),
      child: content,
    );
  }
}

/// Selectable `GptMarkdown` reader container for webpage snapshots.
class CaptureDetailMarkdownReader extends StatelessWidget {
  const CaptureDetailMarkdownReader({
    super.key,
    required this.markdown,
    required this.onOpenLink,
    required this.onCopyCodeBlock,
  });

  final String markdown;
  final ValueChanged<Uri> onOpenLink;
  final ValueChanged<String> onCopyCodeBlock;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: da.well.withValues(alpha: 0.45),
        borderRadius: da.borderRadiusTile,
        border: Border.all(color: da.hairline, width: 0.5),
      ),
      child: SelectionArea(
        child: GptMarkdownTheme(
          gptThemeData: daGptMarkdownTheme(da),
          child: GptMarkdown(
            markdown,
            isStreaming: false,
            style: da.uiTextStyle(fontSize: 14, height: 1.8, color: da.ink),
            onLinkTap: (url, _) {
              if (captureHttpUri(url) case final uri?) {
                onOpenLink(uri);
              }
            },
            imageBuilder: (context, imageUrl, width, height) => Container(
              margin: const EdgeInsets.symmetric(vertical: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: da.well,
                borderRadius: da.borderRadiusRibbon,
                border: Border.all(color: da.hairline, width: 0.5),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.image, size: 13, color: da.ink2),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      imageUrl.isEmpty ? '图片' : imageUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: da.uiTextStyle(fontSize: 12, color: da.ink2),
                    ),
                  ),
                ],
              ),
            ),
            codeBuilder: (context, name, code, closed) => Container(
              margin: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: da.codeBg,
                borderRadius: da.borderRadiusRibbon,
                border: Border.all(color: da.codeHead),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    color: da.codeHead,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        Text(
                          name.isEmpty ? 'text' : name,
                          style: da.monoTextStyle(
                            fontSize: 11.5,
                            color: da.codeMuted,
                          ),
                        ),
                        const Spacer(),
                        MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: () => onCopyCodeBlock(code),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.copy,
                                  size: 12,
                                  color: da.codeMuted,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '复制',
                                  style: da.uiTextStyle(
                                    fontSize: 11.5,
                                    color: da.codeMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      code,
                      style: da.monoTextStyle(
                        fontSize: 12.5,
                        height: 1.55,
                        color: da.codeFg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            tableBuilder: (context, tableRows, textStyle, config) =>
                _CaptureMarkdownTable(
                  rows: tableRows,
                  textStyle: textStyle,
                  config: config,
                ),
          ),
        ),
      ),
    );
  }
}

class _CaptureMarkdownTable extends StatelessWidget {
  const _CaptureMarkdownTable({
    required this.rows,
    required this.textStyle,
    required this.config,
  });

  final List<CustomTableRow> rows;
  final TextStyle textStyle;
  final GptMarkdownConfig config;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    if (rows.isEmpty) return const SizedBox.shrink();
    final colCount = rows.fold<int>(
      0,
      (max, row) => row.fields.length > max ? row.fields.length : max,
    );
    if (colCount == 0) return const SizedBox.shrink();
    final cellStyle = textStyle.copyWith(
      fontSize: (textStyle.fontSize ?? 14) - 0.5,
      height: 1.6,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    final headerStyle = cellStyle.copyWith(
      fontWeight: FontWeight.w600,
      color: da.ink,
    );

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: da.readingSurfaceSolid,
        borderRadius: da.borderRadiusRibbon,
        border: Border.all(color: da.hairline, width: 0.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: DaScrollableTable(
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
                    ? BoxDecoration(color: da.well.withValues(alpha: 0.65))
                    : r.isEven
                    ? BoxDecoration(color: da.well.withValues(alpha: 0.25))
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
                            style: rows[r].isHeader ? headerStyle : cellStyle,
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
      ),
    );
  }
}

/// Link bookmark summary card when no readable snapshot exists.
class CaptureDetailBookmark extends StatelessWidget {
  const CaptureDetailBookmark({
    super.key,
    required this.title,
    required this.card,
    required this.source,
    required this.cover,
    required this.loadAsset,
    this.peekAsset,
    required this.onRetryAsset,
    required this.onOpenLink,
  });

  final Widget title;
  final Map<String, dynamic> card;
  final Uri? source;
  final CaptureImageAsset? cover;
  final CaptureImageLoader loadAsset;
  final CaptureImagePeek? peekAsset;
  final ValueChanged<String> onRetryAsset;
  final ValueChanged<Uri> onOpenLink;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final description = captureBookmarkDescription(card);
    return Container(
      key: const ValueKey('capture-bookmark'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: da.well.withValues(alpha: 0.45),
        borderRadius: da.borderRadiusTile,
        border: Border.all(color: da.hairline, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          if (description != null) ...[
            const SizedBox(height: 8),
            SelectableText(
              description,
              style: da.uiTextStyle(
                fontSize: 14,
                height: 1.6,
                color: da.fgMuted,
              ),
            ),
          ],
          if (cover != null) ...[
            const SizedBox(height: 10),
            CaptureAttachmentView(
              asset: cover!,
              label: '${captureDisplayTitle(card)} · 网页封面',
              loadAsset: loadAsset,
              peekAsset: peekAsset,
              onRetryAsset: onRetryAsset,
            ),
          ],
          if (source != null) ...[
            const SizedBox(height: 10),
            _openOriginalLinkButton(source!, onOpenLink),
          ],
        ],
      ),
    );
  }
}

/// Source URL bar / open original link action.
class CaptureDetailSourceBar extends StatelessWidget {
  const CaptureDetailSourceBar({
    super.key,
    required this.source,
    required this.rawSourceUrl,
    required this.showUrl,
    required this.onOpenLink,
  });

  final Uri? source;
  final String? rawSourceUrl;
  final bool showUrl;
  final ValueChanged<Uri> onOpenLink;

  @override
  Widget build(BuildContext context) {
    if (!showUrl && source != null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: _openOriginalLinkButton(source!, onOpenLink),
      );
    }
    final da = context.da;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: da.well.withValues(alpha: 0.45),
        borderRadius: da.borderRadiusTile,
        border: Border.all(color: da.hairline, width: 0.5),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.link2, size: 14, color: da.ink3),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              rawSourceUrl ?? source.toString(),
              style: da.uiTextStyle(fontSize: 12, height: 1.4, color: da.ink2),
            ),
          ),
          if (source != null) ...[
            const SizedBox(width: 8),
            _openOriginalLinkButton(source!, onOpenLink),
          ],
        ],
      ),
    );
  }
}

Widget _openOriginalLinkButton(Uri source, ValueChanged<Uri> onOpenLink) =>
    CaptureActionButton(
      label: '打开原链接',
      icon: LucideIcons.externalLink,
      compact: true,
      onPressed: () => onOpenLink(source),
    );

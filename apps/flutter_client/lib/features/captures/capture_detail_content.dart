// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:dontsapp_client/app/workspace_theme.dart';
import 'package:dontsapp_client/ui/core/ui_core.dart';

import 'capture_attachments.dart';
import 'capture_images.dart';
import 'capture_markdown.dart';
import 'capture_widgets.dart';

class CaptureNoteReader extends StatefulWidget {
  const CaptureNoteReader({
    super.key,
    required this.card,
    required this.onOpenLink,
    required this.onCopyCodeBlock,
  });

  final Map<String, dynamic> card;
  final ValueChanged<Uri> onOpenLink;
  final ValueChanged<String> onCopyCodeBlock;

  @override
  State<CaptureNoteReader> createState() => _CaptureNoteReaderState();
}

class _CaptureNoteReaderState extends State<CaptureNoteReader> {
  bool? _formatted;

  @override
  Widget build(BuildContext context) {
    final raw = widget.card['rawText'] as String;
    final original = CaptureDetailRawBody(card: widget.card);
    if (widget.card['kind'] != 'note') return original;
    final blocks = captureHasMarkdownBlocks(raw);
    if (!blocks &&
        !RegExp(
          r'(^#{1,6} |\*\*[^\n]+?\*\*|\]\(https?://)',
          multiLine: true,
        ).hasMatch(raw)) {
      return original;
    }
    final formatted = _formatted ?? blocks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DaSegmentedControl<bool>(
          semanticLabel: '正文显示方式',
          value: formatted,
          options: const [
            DaSegmentedOption(value: true, label: '排版阅读'),
            DaSegmentedOption(value: false, label: '原文'),
          ],
          onChanged: (value) => setState(() => _formatted = value),
        ),
        const SizedBox(height: 12),
        if (formatted)
          CaptureDetailMarkdownReader(
            markdown: raw,
            onOpenLink: widget.onOpenLink,
            onCopyCodeBlock: widget.onCopyCodeBlock,
          )
        else
          original,
      ],
    );
  }
}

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
        border: Border(left: BorderSide(color: da.accentFg, width: 2.5)),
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
              if (daParseSafeExternalUri(url) case final uri?) {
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
            codeBuilder: (context, name, code, closed) => DaCodeBlock(
              language: name,
              code: code,
              borderColor: da.codeHead,
              borderWidth: 1,
              headerPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 6,
              ),
              codeTextStyle: da.monoTextStyle(
                fontSize: 12.5,
                height: 1.55,
                color: da.codeFg,
              ),
              onCopy: onCopyCodeBlock,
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
    final cellStyle = textStyle.copyWith(
      fontSize: (textStyle.fontSize ?? 14) - 0.5,
      height: 1.6,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    return DaMarkdownTable(
      rows: rows,
      textStyle: textStyle,
      config: config,
      cellTextStyle: cellStyle,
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

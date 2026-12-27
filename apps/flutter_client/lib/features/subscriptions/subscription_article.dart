import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/workspace_theme.dart';
import '../../ui/core/ui_core.dart';
import 'subscription_article_blocks.dart';
import 'subscription_entry_list.dart';
import 'subscription_models.dart';

class SubscriptionArticle extends StatefulWidget {
  const SubscriptionArticle({
    super.key,
    required this.detail,
    required this.extracted,
    required this.extracting,
    required this.serif,
    required this.wide,
    required this.availableWidth,
    required this.inlineLink,
    required this.onToggleContent,
    required this.onOpenLink,
    this.next,
    this.loadingNext = false,
    this.nextPageError,
    this.onNext,
  });

  final SubscriptionDetail detail;
  final bool extracted, extracting, serif, wide, inlineLink;
  final double availableWidth;
  final VoidCallback onToggleContent;
  final ValueChanged<Uri> onOpenLink;
  final SubscriptionEntry? next;
  final bool loadingNext;
  final String? nextPageError;
  final VoidCallback? onNext;

  @override
  State<SubscriptionArticle> createState() => _SubscriptionArticleState();
}

class _SubscriptionArticleState extends State<SubscriptionArticle> {
  double _scrollProgress = 0;
  late final _selectionFocus = FocusNode(debugLabel: '订阅正文')
    ..addListener(_syncFocusRing);
  final _keyboardFocus = ValueNotifier(false);
  bool _usingPointer = false;

  void _syncFocusRing() {
    _keyboardFocus.value = _selectionFocus.hasPrimaryFocus && !_usingPointer;
    if (!_selectionFocus.hasFocus) _usingPointer = false;
  }

  void _startSelection(PointerDownEvent event) {
    _usingPointer = true;
    _keyboardFocus.value = false;
    // Pointer-down may focus a link or scroll the article without selecting.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_selectionFocus.hasFocus) _usingPointer = false;
    });
  }

  @override
  void dispose() {
    _selectionFocus.dispose();
    _keyboardFocus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant SubscriptionArticle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.detail.entry.id != widget.detail.entry.id) {
      _scrollProgress = 0;
    }
  }

  GptMarkdownThemeData _markdownTheme(DaTokens da) {
    TextStyle heading(
      double fontSize,
      double height, {
      double? letterSpacing,
      FontWeight fontWeight = FontWeight.w700,
      Color? color,
    }) {
      final base = widget.serif
          ? da.serifTextStyle(
              fontSize: fontSize,
              height: height,
              letterSpacing: letterSpacing,
              color: color ?? da.ink,
            )
          : da.uiTextStyle(
              fontSize: fontSize,
              height: height,
              letterSpacing: letterSpacing,
              color: color ?? da.ink,
            );
      return base.copyWith(fontWeight: fontWeight);
    }

    return daGptMarkdownTheme(da).copyWith(
      h1: heading(24, 1.3, letterSpacing: -0.3),
      h2: heading(20, 1.35, letterSpacing: -0.2),
      h3: heading(17.5, 1.4, fontWeight: FontWeight.w600),
      h4: heading(16, 1.45, fontWeight: FontWeight.w600),
      h5: heading(15, 1.45, fontWeight: FontWeight.w600),
      h6: heading(14, 1.45, fontWeight: FontWeight.w600, color: da.ink2),
    );
  }

  bool _handleScroll(ScrollNotification event) {
    if (event.depth != 0 || event is! ScrollUpdateNotification) return false;
    final max = event.metrics.maxScrollExtent;
    final next = max <= 16 ? 0.0 : (event.metrics.pixels / max).clamp(0.0, 1.0);
    if ((next - _scrollProgress).abs() >= 0.01) {
      setState(() => _scrollProgress = next);
    }
    return false;
  }

  Widget _imagePill(DaTokens da, String alt) {
    final trimmed = alt.trim();
    final label = trimmed.isEmpty ? '[图片]' : '[图片：$trimmed]';
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: da.well,
        borderRadius: da.borderRadiusRibbon,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.image, size: 13, color: da.ink2),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: da.uiTextStyle(fontSize: 13, color: da.ink2),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final detail = widget.detail;
    final entry = detail.entry;
    final body = widget.extracted
        ? detail.extractedMarkdown ?? ''
        : detail.markdown;
    final margin = widget.availableWidth < 480 ? 20.0 : 32.0;
    final proseWidth = widget.wide ? 930.0 : 690.0;
    final inlinePadding = math.max(
      margin,
      (widget.availableWidth - proseWidth) / 2,
    );
    final description = widget.extracted
        ? '已提取正文'
        : switch (detail.kind) {
            SubscriptionContentKind.body => null,
            SubscriptionContentKind.summary => '来源摘要',
            SubscriptionContentKind.link => '此来源仅提供原文链接',
          };
    final titleSize = widget.availableWidth < 480 ? 24.0 : 32.0;
    final style = widget.serif
        ? da.serifTextStyle(fontSize: 16, height: 1.85)
        : da.uiTextStyle(fontSize: 16, height: 1.85);
    final minutes = body.trim().isEmpty
        ? null
        : estimateSubscriptionReadingMinutes(body);
    final article = SelectionArea(
      focusNode: _selectionFocus,
      child: GptMarkdownTheme(
        gptThemeData: _markdownTheme(da),
        child: Column(
          children: [
            if (_scrollProgress > 0.01)
              SizedBox(
                height: 2,
                child: LinearProgressIndicator(
                  value: _scrollProgress,
                  backgroundColor: da.hairline.withValues(alpha: 0.4),
                  color: da.accentFg,
                ),
              ),
            Expanded(
              child: NotificationListener<ScrollNotification>(
                onNotification: _handleScroll,
                child: CustomScrollView(
                  key: PageStorageKey((entry.id, widget.extracted)),
                  primary: false,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        inlinePadding,
                        widget.availableWidth < 480 ? 24 : 40,
                        inlinePadding,
                        24,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    [
                                      entry.sourceTitle,
                                      ?entry.author,
                                      subscriptionTime(entry, full: true),
                                      if (minutes != null) '约 $minutes 分钟',
                                    ].join(' · '),
                                    style: da.uiTextStyle(
                                      fontSize: 13,
                                      height: 1.45,
                                      color: da.ink2,
                                    ),
                                  ),
                                ),
                                if (widget.inlineLink && entry.url != null)
                                  IconButton(
                                    style: IconButton.styleFrom(
                                      padding: EdgeInsets.zero,
                                      minimumSize: const Size.square(28),
                                      maximumSize: const Size.square(28),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () =>
                                        widget.onOpenLink(entry.url!),
                                    tooltip: '打开原文',
                                    icon: Icon(
                                      LucideIcons.externalLink,
                                      size: 15,
                                      color: da.ink2,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Semantics(
                              header: true,
                              child: Text(
                                entry.title,
                                style:
                                    (widget.serif
                                            ? da.serifTextStyle(
                                                fontSize: titleSize,
                                                height: 1.27,
                                              )
                                            : da.uiTextStyle(
                                                fontSize: titleSize,
                                                height: 1.27,
                                              ))
                                        .copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (description != null) ...[
                              const SizedBox(height: 16),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: da.well,
                                  borderRadius: da.borderRadiusRibbon,
                                ),
                                child: Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      description,
                                      style: da.uiTextStyle(
                                        fontSize: 13,
                                        color: da.ink2,
                                      ),
                                    ),
                                    if (entry.url != null)
                                      daButton(
                                        variant: ShadButtonVariant.outline,
                                        size: ShadButtonSize.sm,
                                        onPressed: widget.extracting
                                            ? null
                                            : widget.onToggleContent,
                                        child: DaBusyLabel(
                                          busy: widget.extracting,
                                          label: widget.extracted
                                              ? '切回订阅内容'
                                              : '提取正文',
                                          busyLabel: '正在提取…',
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (body.isNotEmpty)
                      SliverPadding(
                        padding: EdgeInsets.symmetric(
                          horizontal: inlinePadding,
                        ),
                        sliver: SliverGptMarkdown(
                          body,
                          config: GptMarkdownConfig(
                            style: style,
                            html: false,
                            inlinePatterns: [
                              InlinePattern(
                                pattern: RegExp(
                                  r'!\[([^\[\]]*)\]\(([^\s)]+)(?:\s+"[^"]*")?\)',
                                ),
                                builder: (context, match, _) => WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: _imagePill(da, match.group(1) ?? ''),
                                ),
                              ),
                            ],
                            imageBuilder: (context, _, _, _) =>
                                _imagePill(da, ''),
                            codeBuilder: (context, name, code, closed) =>
                                SubscriptionCodeBlock(
                                  language: name,
                                  code: code,
                                ),
                            tableBuilder: (context, rows, textStyle, config) =>
                                SubscriptionMarkdownTable(
                                  rows: rows,
                                  textStyle: textStyle,
                                  config: config,
                                ),
                            blockQuoteBuilder: (context, content, quoteStyle) =>
                                Container(
                                  margin: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: da.well.withValues(alpha: 0.6),
                                    borderRadius: da.borderRadiusRibbon,
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Container(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      12,
                                      16,
                                      12,
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border(
                                        left: BorderSide(
                                          color: da.accentFg,
                                          width: 3,
                                        ),
                                      ),
                                    ),
                                    child: DefaultTextStyle.merge(
                                      style: TextStyle(color: da.ink2),
                                      child: content,
                                    ),
                                  ),
                                ),
                            onLinkTap: (url, _) {
                              if (subscriptionHttpUri(url) case final uri?) {
                                widget.onOpenLink(uri);
                              }
                            },
                          ),
                        ),
                      ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        inlinePadding,
                        24,
                        inlinePadding,
                        40,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: widget.onNext == null && !widget.loadingNext
                            ? const SizedBox.shrink()
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Container(height: 0.5, color: da.hairline),
                                  const SizedBox(height: 16),
                                  if (widget.nextPageError
                                      case final error?) ...[
                                    DaBanner(
                                      message: error,
                                      tone: DaStatusTone.danger,
                                      rounded: true,
                                      bordered: true,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                  ],
                                  DaSingleRowPanel(
                                    icon: widget.loadingNext
                                        ? null
                                        : LucideIcons.arrowRight,
                                    title:
                                        widget.next?.title ??
                                        (widget.loadingNext
                                            ? '正在加载下一篇…'
                                            : widget.nextPageError != null
                                            ? '重试加载下一篇'
                                            : '下一篇'),
                                    subtitle: widget.loadingNext
                                        ? '正在加载下一篇…'
                                        : widget.nextPageError != null
                                        ? '点击重试加载下一篇'
                                        : widget.next != null
                                        ? '下一篇 · ${widget.next!.sourceTitle}'
                                        : null,
                                    trailing: widget.loadingNext
                                        ? DaSpinner(
                                            size: 16,
                                            color: da.accentFg,
                                          )
                                        : null,
                                    showChevron: !widget.loadingNext,
                                    onTap: widget.onNext,
                                  ),
                                ],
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
    );
    return ValueListenableBuilder(
      valueListenable: _keyboardFocus,
      builder: (context, focused, child) => DaFocusRing(
        radius: da.borderRadiusPanel,
        focused: focused,
        child: child!,
      ),
      child: Listener(onPointerDown: _startSelection, child: article),
    );
  }
}

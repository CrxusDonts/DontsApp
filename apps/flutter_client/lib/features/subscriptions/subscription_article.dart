import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/workspace_theme.dart';
import '../../ui/core/ui_core.dart';
import 'subscription_entry_list.dart';
import 'subscription_models.dart';

class SubscriptionArticle extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final da = context.da;
    final entry = detail.entry;
    final body = extracted ? detail.extractedMarkdown ?? '' : detail.markdown;
    final margin = availableWidth < 480 ? 20.0 : 32.0;
    final proseWidth = wide ? 930.0 : 690.0;
    final inlinePadding = math.max(margin, (availableWidth - proseWidth) / 2);
    final description = extracted
        ? '已提取正文'
        : switch (detail.kind) {
            SubscriptionContentKind.body => null,
            SubscriptionContentKind.summary => '来源摘要',
            SubscriptionContentKind.link => '此来源仅提供原文链接',
          };
    final titleSize = availableWidth < 480 ? 25.0 : 32.0;
    final style = serif
        ? da.serifTextStyle(fontSize: 16, height: 1.85)
        : da.uiTextStyle(fontSize: 16, height: 1.85);
    return SelectionArea(
      child: GptMarkdownTheme(
        gptThemeData: daGptMarkdownTheme(da),
        child: CustomScrollView(
          key: PageStorageKey((entry.id, extracted)),
          primary: false,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                inlinePadding,
                availableWidth < 480 ? 23 : 46,
                inlinePadding,
                26,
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
                            ].join(' · '),
                            style: da.uiTextStyle(
                              fontSize: 13,
                              height: 1.45,
                              color: da.ink2,
                            ),
                          ),
                        ),
                        if (inlineLink && entry.url != null)
                          IconButton(
                            style: IconButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size.square(28),
                              maximumSize: const Size.square(28),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => onOpenLink(entry.url!),
                            tooltip: '打开原文',
                            icon: Icon(
                              LucideIcons.externalLink,
                              size: 15,
                              color: da.ink2,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 13),
                    Semantics(
                      header: true,
                      child: Text(
                        entry.title,
                        style:
                            (serif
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
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: da.well,
                          borderRadius: da.borderRadiusRibbon,
                        ),
                        child: Wrap(
                          spacing: 10,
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
                              TextButton(
                                onPressed: extracting ? null : onToggleContent,
                                child: Text(
                                  extracting
                                      ? '正在提取…'
                                      : extracted
                                      ? '切回订阅内容'
                                      : '提取正文',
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
                padding: EdgeInsets.symmetric(horizontal: inlinePadding),
                sliver: SliverGptMarkdown(
                  body,
                  config: GptMarkdownConfig(
                    style: style,
                    html: false,
                    imageBuilder: (context, _, _, _) => Text(
                      '[图片]',
                      style: da.uiTextStyle(fontSize: 13, color: da.ink2),
                    ),
                    onLinkTap: (url, _) {
                      if (subscriptionHttpUri(url) case final uri?) {
                        onOpenLink(uri);
                      }
                    },
                  ),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                inlinePadding,
                26,
                inlinePadding,
                40,
              ),
              sliver: SliverToBoxAdapter(
                child: onNext == null && !loadingNext
                    ? const SizedBox.shrink()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Divider(height: 22),
                          if (nextPageError case final error?)
                            Semantics(liveRegion: true, child: Text(error)),
                          TextButton(
                            onPressed: onNext,
                            style: TextButton.styleFrom(
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        loadingNext
                                            ? '正在加载下一篇…'
                                            : nextPageError != null
                                            ? '重试加载下一篇'
                                            : '下一篇',
                                        style: da.uiTextStyle(
                                          fontSize: 12,
                                          color: da.ink2,
                                        ),
                                      ),
                                      if (next case final article?) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          article.title,
                                          style: da.uiTextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                const Icon(LucideIcons.chevronRight, size: 18),
                              ],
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
  }
}

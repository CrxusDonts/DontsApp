// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/workspace_theme.dart';
import '../../ui/core/ui_core.dart';
import 'agent_citations.dart';
import 'agent_inline_ref.dart';
import 'agent_interactive_card.dart';
import 'agent_interactive_model.dart';
import 'agent_protocol.dart';
import 'rich_blocks/rich_blocks.dart';

export 'agent_inline_ref.dart' show AgentInlineRef, AgentInlineRefKind;

/// Validates and launches an external HTTP(S) (or optional `mailto:`) link.
Future<bool> launchSafeExternalLink(
  String? href, {
  bool allowMailto = false,
}) async {
  final uri = daParseSafeExternalUri(href, allowMailto: allowMailto);
  if (uri == null) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on Exception {
    return false;
  }
}

/// Native Markdown renderer powered by [GptMarkdown] with LaTeX,
/// custom rich/code blocks (charts, metrics, timelines, tabs, prose soft-wrap,
/// and copy button), GitHub-style alert callouts, and safe external links.
class AgentMarkdownView extends StatelessWidget {
  const AgentMarkdownView({
    super.key,
    required this.data,
    this.isStreaming = false,
    this.interactiveAnswer = false,
    this.compact = false,
    this.muted = false,
    this.allowMailto = false,
    this.onLinkLaunchFailed,
    this.usedSources = const [],
    this.onShowMaterial,
    this.onOpenInlineRef,
    this.resolveInlineRefOutput,
  });

  final String data;
  final bool isStreaming;
  final bool interactiveAnswer;
  final bool compact;
  final bool muted;
  final bool allowMailto;
  final VoidCallback? onLinkLaunchFailed;
  final List<Map<String, dynamic>> usedSources;
  final ValueChanged<Map<String, dynamic>>? onShowMaterial;
  final ValueChanged<AgentInlineRef>? onOpenInlineRef;
  final Map<String, dynamic>? Function(String taskId, String outputId)?
  resolveInlineRefOutput;

  @override
  Widget build(BuildContext context) {
    final answer = interactiveAnswer
        ? splitAgentInteractiveAnswer(data, streaming: isStreaming)
        : (markdown: data, model: null);
    final raw = answer.markdown;
    final da = context.da;
    final textColor = muted ? da.fgMuted : da.fg;
    final bodyStyle = muted
        ? da.uiTextStyle(fontSize: 13, height: 1.58, color: textColor)
        : da.uiTextStyle(fontSize: 14, height: 1.65, color: textColor);
    final animateBlocks = isStreaming && DaMotion.shouldAnimateAmbient(context);
    final hasMaterialLinks =
        usedSources.isNotEmpty || raw.contains(agentMaterialLinkPrefix);
    final hasInlineRefLinks = raw.toLowerCase().contains(agentInlineRefPrefix);
    final hasCustomInlineLinks = hasMaterialLinks || hasInlineRefLinks;
    final sourceById = hasMaterialLinks
        ? <String, Map<String, dynamic>>{
            for (final source in usedSources)
              if (agentMap(source['material'])['id'] case final String id
                  when id.isNotEmpty)
                id: source,
          }
        : const <String, Map<String, dynamic>>{};
    final citationNumbers = hasMaterialLinks
        ? buildAgentCitationNumbers(raw, usedSources)
        : const <String, int>{};
    final displayData = hasMaterialLinks && usedSources.isNotEmpty
        ? normalizeAgentCitationMarkdown(
            raw,
            usedSources,
            stripTrailingReferenceSection: !isStreaming,
          )
        : raw;

    final markdown = GptMarkdownTheme(
      gptThemeData: daGptMarkdownTheme(da),
      child: GptMarkdown(
        displayData,
        isStreaming: isStreaming,
        blockAnimation: animateBlocks
            ? GptMarkdownBlockAnimation.fadeIn
            : GptMarkdownBlockAnimation.none,
        blockAnimationDuration: DaMotion.fadeOverlayOf(context),
        useDollarSignsForLatex: true,
        style: bodyStyle,
        inlineCodeStyle: InlineCodeStyle(
          fontFamily: da.fontMono,
          fontFamilyFallback: da.fontMonoFallback,
          color: da.ink,
          backgroundColor: da.well,
          borderColor: Colors.transparent,
          borderRadius: Radius.circular(da.radiusRibbon),
        ),
        inlineLinkBuilder: hasCustomInlineLinks
            ? (details) {
                if (details.url.startsWith(agentMaterialLinkPrefix)) {
                  final id = details.url
                      .substring(agentMaterialLinkPrefix.length)
                      .trim();
                  final source = sourceById[id];
                  final number = citationNumbers[id];
                  if (source != null && number != null) {
                    return WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: AgentInlineCitationChip(
                        key: ValueKey('agent-inline-citation-$id'),
                        number: number,
                        source: source,
                        onTap: onShowMaterial == null
                            ? null
                            : () => onShowMaterial!(source),
                      ),
                    );
                  }
                  return WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    child: Text(
                      '${details.label}（来源未核实）',
                      style: details.style.copyWith(
                        color: da.fgMuted,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  );
                }
                if (isAgentInlineRefUrl(details.url)) {
                  final ref = parseAgentInlineRef(details.url);
                  if (ref != null) {
                    final outputMeta = ref.kind == AgentInlineRefKind.output
                        ? resolveInlineRefOutput?.call(
                            ref.taskId!,
                            ref.outputId!,
                          )
                        : null;
                    return WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: AgentInlineRefChip(
                        ref: ref,
                        label: details.label,
                        outputMeta: outputMeta,
                        textStyle: details.style,
                        onTap: onOpenInlineRef == null
                            ? null
                            : () => onOpenInlineRef!(ref),
                      ),
                    );
                  }
                  return WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    child: Text(
                      details.label,
                      style: details.style.copyWith(
                        color: textColor,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  );
                }
                return details.defaultSpan();
              }
            : null,
        onLinkTap: (url, _) async {
          if (url.startsWith(agentMaterialLinkPrefix)) {
            final id = url.substring(agentMaterialLinkPrefix.length).trim();
            final source = sourceById[id];
            if (source != null) onShowMaterial?.call(source);
            return;
          }
          if (isAgentInlineRefUrl(url)) {
            final ref = parseAgentInlineRef(url);
            if (ref != null) onOpenInlineRef?.call(ref);
            return;
          }
          final opened = await launchSafeExternalLink(
            url,
            allowMailto: allowMailto,
          );
          if (!opened) onLinkLaunchFailed?.call();
        },
        imageBuilder: (context, imageUrl, width, height) => Text(
          '[图片]',
          style: da.uiTextStyle(fontSize: 12.5, color: da.fgMuted),
        ),
        alertBuilder: (context, details) => AgentCalloutCard(
          kind: switch (details.type) {
            MarkdownAlertType.tip ||
            MarkdownAlertType.important => AgentCalloutKind.tip,
            MarkdownAlertType.warning ||
            MarkdownAlertType.caution => AgentCalloutKind.warning,
            MarkdownAlertType.note => AgentCalloutKind.note,
          },
          child: details.content,
        ),
        codeBuilder: (context, name, code, closed) => AgentRichCodeBlock(
          language: name,
          code: code,
          closed: closed,
          streaming: isStreaming,
        ),
        tableBuilder: (context, tableRows, textStyle, config) =>
            _AgentMarkdownTable(
              rows: tableRows,
              textStyle: textStyle,
              config: config,
            ),
      ),
    );
    if (!isStreaming && answer.model == null) return markdown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (raw.isNotEmpty) markdown,
        if (answer.model case final model?) AgentInteractiveCard(model: model),
        if (isStreaming) ...[
          const SizedBox(height: 6),
          Semantics(
            label: '正在生成回答',
            liveRegion: true,
            child: DaBreathingDot(
              color: da.accentFg,
              size: 10,
              breathing: true,
            ),
          ),
        ],
      ],
    );
  }
}

class _AgentMarkdownTable extends StatelessWidget {
  const _AgentMarkdownTable({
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
    return DaMarkdownTable(
      rows: rows,
      textStyle: textStyle,
      config: config,
      showHeader: true,
      copyButtonKey: const ValueKey('agent-markdown-table-copy'),
      margin: const EdgeInsets.symmetric(vertical: 8),
      borderRadius: da.borderRadiusTile,
      boxShadow: da.shadowGlass,
      headerRowColor: da.well.withValues(alpha: 0.45),
      evenRowColor: da.well.withValues(alpha: 0.22),
      useDollarSignsForLatex: true,
      inlineCodeStyle: InlineCodeStyle(
        fontFamily: da.fontMono,
        fontFamilyFallback: da.fontMonoFallback,
        color: da.ink,
        backgroundColor: da.well,
        borderColor: Colors.transparent,
        borderRadius: Radius.circular(da.radiusRibbon),
      ),
    );
  }
}

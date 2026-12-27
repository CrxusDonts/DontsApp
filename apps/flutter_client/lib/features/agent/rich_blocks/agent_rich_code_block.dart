// Shares Flutter Material primitives with workspace widgets.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:val_highlight/val_highlight.dart' show ValTheme;

import '../../../ui/core/ui_core.dart';
import 'inline_widget_block.dart';
import 'mermaid_block.dart';
import 'rich_block_schema.dart';
import 'rich_block_view.dart';

const Set<String> _defaultWrapLanguages = <String>{
  '',
  'markdown',
  'md',
  'text',
  'txt',
  'plaintext',
  'plain',
  'prompt',
};

/// Semantic alert variants supported in both Agent Chat and Document Callout blocks.
enum AgentCalloutKind { note, tip, warning }

class AgentCalloutAlert {
  const AgentCalloutAlert({required this.kind, required this.body});

  final AgentCalloutKind kind;
  final String body;
}

final RegExp _alertPrefixPattern = RegExp(
  r'^\s*\[!(NOTE|TIP|WARNING|IMPORTANT|CAUTION)\](?:\s+|$)',
  caseSensitive: false,
);

/// Parses a GitHub-style blockquote alert marker (`[!NOTE]`, `[!TIP]`,
/// `[!WARNING]`, `[!IMPORTANT]`, `[!CAUTION]`) from [rawText], returning `null`
/// for ordinary blockquotes.
AgentCalloutAlert? parseCalloutAlert(String rawText) {
  final match = _alertPrefixPattern.firstMatch(rawText);
  if (match == null) return null;
  final marker = match.group(1)!.toUpperCase();
  final kind = switch (marker) {
    'TIP' || 'IMPORTANT' => AgentCalloutKind.tip,
    'WARNING' || 'CAUTION' => AgentCalloutKind.warning,
    _ => AgentCalloutKind.note,
  };
  final body = rawText.substring(match.end).trimLeft();
  return AgentCalloutAlert(kind: kind, body: body);
}

/// Native callout card aligned with Web `MarkdownBlockquote` and Document
/// `callout` blocks.
class AgentCalloutCard extends StatelessWidget {
  const AgentCalloutCard({super.key, required this.kind, this.body, this.child})
    : assert(body != null || child != null);

  final AgentCalloutKind kind;
  final String? body;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final (label, icon, accentColor, bgColor, borderColor) = switch (kind) {
      AgentCalloutKind.warning => (
        '注意',
        LucideIcons.triangleAlert,
        da.warning,
        da.warningTint,
        da.warning.withValues(alpha: 0.35),
      ),
      AgentCalloutKind.tip => (
        '建议',
        LucideIcons.sparkles,
        da.accentFg,
        da.accentSoft,
        da.accentFg.withValues(alpha: 0.28),
      ),
      AgentCalloutKind.note => (
        '说明',
        LucideIcons.info,
        da.fgMuted,
        da.well.withValues(alpha: 0.65),
        da.hairline,
      ),
    };
    final bodyStyle = da.uiTextStyle(
      fontSize: 13.5,
      height: 1.65,
      color: da.fg,
    );
    final trimmedBody = body?.trim();

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: da.borderRadiusTile,
        border: Border.all(color: borderColor, width: 0.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 14, 12),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: accentColor, width: 2.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 14, color: accentColor),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: da.uiTextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: accentColor,
                  ),
                ),
              ],
            ),
            if (child != null) ...<Widget>[
              const SizedBox(height: 6),
              DefaultTextStyle.merge(style: bodyStyle, child: child!),
            ] else if (trimmedBody != null &&
                trimmedBody.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              SelectableText(trimmedBody, style: bodyStyle),
            ],
          ],
        ),
      ),
    );
  }
}

/// Builds the Native Light/Dark [ValTheme] mapped 1:1 from [DaTokens] syntax
/// colors so code blocks stay WCAG AA readable across both themes.
ValTheme nativeCodeSyntaxTheme(DaTokens da) => daCodeSyntaxTheme(da);

const Set<String> _richJsonBackedLanguages = <String>{
  'dontsapp-chart',
  'dontsapp-metrics',
  'dontsapp-timeline',
  'dontsapp-tabs',
  'dontsapp-mindmap',
};

/// Native fenced-code and structured visual block widget matching Web's
/// `MarkdownCodeBlock`:
/// - `dontsapp-chart` / `dontsapp-metrics` / `dontsapp-timeline` / `dontsapp-tabs`
///   render interactive native views with `视图 / 源码` toggle and streaming fallback.
/// - Prose blocks (`markdown`, `md`, `text`, `txt`, empty, etc.) use calm reading
///   surfaces and soft-wrap by default.
/// - Programming code blocks use Light/Dark theme-adaptive Native surfaces
///   (`codeBg` / `codeHead`) with `val_highlight` syntax highlighting,
///   horizontal scroll by default, and an interactive `自动换行` toggle.
class AgentRichCodeBlock extends StatefulWidget {
  const AgentRichCodeBlock({
    super.key,
    required this.language,
    required this.code,
    this.closed = true,
    this.streaming = false,
  });

  final String language;
  final String code;
  final bool closed;
  final bool streaming;

  @override
  State<AgentRichCodeBlock> createState() => _AgentRichCodeBlockState();
}

class _AgentRichCodeBlockState extends State<AgentRichCodeBlock> {
  late bool _wrapped;
  bool _userToggledWrap = false;
  bool _showSource = false;

  String get _normalizedLang => widget.language.trim().toLowerCase();
  bool get _isWidget => _normalizedLang == 'dontsapp-widget';
  bool get _isRichBlock => isDontsAppRichBlockLanguage(_normalizedLang);
  bool get _isMermaid => _normalizedLang == 'mermaid';
  bool get _isVisualBlock => _isRichBlock || _isMermaid;
  bool get _isProse => _defaultWrapLanguages.contains(_normalizedLang);
  bool get _isStreamingIncomplete => !widget.closed || widget.streaming;

  @override
  void initState() {
    super.initState();
    _wrapped = _isProse;
  }

  @override
  void didUpdateWidget(covariant AgentRichCodeBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.language != widget.language && !_userToggledWrap) {
      _wrapped = _isProse;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isWidget) {
      return AgentInlineWidgetBlock(
        code: widget.code,
        isStreaming: _isStreamingIncomplete,
      );
    }
    final da = context.da;
    final headerLabel = _isMermaid
        ? 'Mermaid 图表'
        : _isRichBlock
        ? richBlockKindLabel(_normalizedLang)
        : (_normalizedLang.isEmpty ? '纯文本' : widget.language.trim());
    final headerIcon = _isMermaid
        ? LucideIcons.gitBranch
        : _normalizedLang == 'dontsapp-mindmap'
        ? LucideIcons.network
        : _isRichBlock
        ? LucideIcons.layoutGrid
        : (_isProse ? LucideIcons.fileText : LucideIcons.code2);

    final isCodeSurface = !_isVisualBlock && !_isProse;
    final customBody = !_showSource && _isMermaid
        ? Padding(
            padding: const EdgeInsets.all(14),
            child: RichMermaidBlock(
              source: widget.code,
              streaming: _isStreamingIncomplete,
            ),
          )
        : !_showSource && _isRichBlock
        ? Padding(
            padding: const EdgeInsets.all(14),
            child: RichBlockView(
              language: _normalizedLang,
              source: widget.code,
              streaming: _isStreamingIncomplete,
            ),
          )
        : null;

    return DaCodeBlock(
      language: widget.language,
      code: widget.code,
      headerLabel: headerLabel,
      headerIcon: headerIcon,
      headerActions: <Widget>[
        if (_isVisualBlock)
          DaCodeBlockHeaderButton(
            icon: _showSource ? LucideIcons.eye : LucideIcons.code2,
            label: _showSource ? '视图' : '源码',
            active: _showSource,
            codeSurface: false,
            onTap: () => setState(() => _showSource = !_showSource),
          )
        else
          DaCodeBlockHeaderButton(
            icon: LucideIcons.wrapText,
            label: '自动换行',
            active: _wrapped,
            codeSurface: isCodeSurface,
            onTap: () => setState(() {
              _userToggledWrap = true;
              _wrapped = !_wrapped;
            }),
          ),
      ],
      customBody: customBody,
      highlightEnabled:
          !_isProse &&
          !_isStreamingIncomplete &&
          (!_isVisualBlock || _showSource),
      jsonBackedLanguages: _richJsonBackedLanguages,
      wrapped: _wrapped && !_isVisualBlock,
      selectable: true,
      isCodeSurface: isCodeSurface,
      bodySurfaceColor: _isVisualBlock ? da.codeBg : null,
      borderRadius: da.borderRadiusTile,
      boxShadow: _isVisualBlock ? da.shadowGlass : null,
      margin: const EdgeInsets.symmetric(vertical: 10),
      headerPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      bodyPadding: const EdgeInsets.all(14),
      codeTextStyle: _isProse && !_isVisualBlock
          ? da.uiTextStyle(fontSize: 13.5, height: 1.72, color: da.fg)
          : da.monoTextStyle(fontSize: 13, height: 1.68, color: da.codeFg),
      copyFeedback: DaCodeBlockCopyFeedback.inline,
    );
  }
}

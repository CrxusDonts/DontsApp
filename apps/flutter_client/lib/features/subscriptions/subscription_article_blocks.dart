import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:val_highlight/advanced.dart';
import 'package:val_highlight/languages/all.dart';

import '../../ui/core/ui_core.dart';

final _syntaxLanguages = allLanguagesRegistry();

typedef _CodeHighlight = ({String label, HighlightResult? tokens});

Future<_CodeHighlight> _highlightSubscriptionCode(String code, String hint) {
  final input = (code: code, hint: hint.trim().toLowerCase());
  if (code.length >= 4096 && code.length <= 120000) {
    return compute(
      _runHighlight,
      input,
      debugLabel: 'Subscription code syntax',
    );
  }
  return Future.value(_runHighlight(input));
}

_CodeHighlight _runHighlight(({String code, String hint}) input) {
  final raw = input.hint;
  if (raw.isEmpty || const {'txt', 'text', 'plain', 'plaintext'}.contains(raw)) {
    return (label: raw.isEmpty ? 'text' : raw, tokens: null);
  }
  final alias = switch (raw) {
    'sh' || 'shell' || 'zsh' => 'bash',
    'svg' || 'htm' || 'vue' || 'svelte' => 'html',
    'proto' => 'protobuf',
    'python3' => 'python',
    'ts' => 'typescript',
    'js' => 'javascript',
    'docker' => 'dockerfile',
    _ => raw,
  };
  final grammar = _syntaxLanguages.lookup(alias);
  if (grammar == null || input.code.isEmpty || input.code.length > 120000) {
    return (label: raw, tokens: null);
  }
  try {
    final result = Highlighter(
      registry: _syntaxLanguages,
    ).highlight(input.code, language: grammar);
    return (label: raw, tokens: result.tokenCount <= 20000 ? result : null);
  } on Exception {
    return (label: raw, tokens: null);
  }
}

ValTheme _subscriptionCodeTheme(DaTokens da) {
  final isDark = da.brightness == Brightness.dark;
  return ValTheme(
    name: isDark ? 'sub-dark' : 'sub-light',
    dark: isDark,
    root: Style(color: da.codeFg.toARGB32(), background: da.codeBg.toARGB32()),
    styles: <String, Style>{
      Scopes.comment: Style(color: da.codeMuted.toARGB32(), italic: true),
      Scopes.commentDoc: Style(color: da.codeMuted.toARGB32(), italic: true),
      Scopes.quote: Style(color: da.codeMuted.toARGB32(), italic: true),
      Scopes.operator: Style(color: da.codeMuted.toARGB32()),
      Scopes.punctuation: Style(color: da.codeMuted.toARGB32()),
      Scopes.keyword: Style(color: da.codeKeyword.toARGB32()),
      Scopes.tag: Style(color: da.codeKeyword.toARGB32()),
      Scopes.variableLanguage: Style(
        color: da.codeKeyword.toARGB32(),
        italic: true,
      ),
      Scopes.string: Style(color: da.codeString.toARGB32()),
      Scopes.stringEscape: Style(color: da.codeNumber.toARGB32()),
      Scopes.regexp: Style(color: da.codeString.toARGB32()),
      Scopes.code: Style(color: da.codeString.toARGB32()),
      Scopes.number: Style(color: da.codeNumber.toARGB32()),
      Scopes.literal: Style(color: da.codeNumber.toARGB32()),
      Scopes.function: Style(color: da.codeFunction.toARGB32()),
      Scopes.heading: Style(color: da.codeFunction.toARGB32(), bold: true),
      Scopes.link: Style(color: da.codeFunction.toARGB32(), underline: true),
      Scopes.type: Style(color: da.codeType.toARGB32()),
      Scopes.typeBuiltin: Style(color: da.codeType.toARGB32()),
      Scopes.meta: Style(color: da.codeType.toARGB32()),
      Scopes.property: Style(color: da.codeProperty.toARGB32()),
      Scopes.attribute: Style(color: da.codeProperty.toARGB32()),
      Scopes.variable: Style(color: da.codeProperty.toARGB32()),
      Scopes.interpolation: Style(color: da.codeFg.toARGB32()),
      Scopes.emphasis: const Style(italic: true),
      Scopes.strong: const Style(bold: true),
      Scopes.invalid: Style(color: da.danger.toARGB32(), underline: true),
    },
  );
}

TextStyle _tokenTextStyle(Style style) => TextStyle(
  color: style.color == null ? null : Color(style.color!),
  backgroundColor: style.background == null ? null : Color(style.background!),
  fontWeight: style.bold == true ? FontWeight.bold : null,
  fontStyle: style.italic == true ? FontStyle.italic : null,
  decoration: style.underline == true
      ? TextDecoration.underline
      : style.strikethrough == true
      ? TextDecoration.lineThrough
      : null,
);

/// Fenced code block for subscription articles with `val_highlight` and copy toast.
class SubscriptionCodeBlock extends StatefulWidget {
  const SubscriptionCodeBlock({
    super.key,
    required this.language,
    required this.code,
  });

  final String language;
  final String code;

  @override
  State<SubscriptionCodeBlock> createState() => _SubscriptionCodeBlockState();
}

class _SubscriptionCodeBlockState extends State<SubscriptionCodeBlock> {
  late Future<_CodeHighlight> _highlight = _highlightSubscriptionCode(
    widget.code,
    widget.language,
  );

  @override
  void didUpdateWidget(covariant SubscriptionCodeBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.code != widget.code || oldWidget.language != widget.language) {
      _highlight = _highlightSubscriptionCode(widget.code, widget.language);
    }
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.code));
      if (!mounted) return;
      showDaToast(context, '已复制代码', tone: DaStatusTone.success);
    } on PlatformException {
      if (!mounted) return;
      showDaToast(context, '无法写入剪贴板，请重试。', tone: DaStatusTone.warning);
    }
  }

  List<TextSpan> _buildSpans(HighlightResult result, DaTokens da) {
    final theme = _subscriptionCodeTheme(da);
    final styles = theme.resolve(result.scopes).map(_tokenTextStyle).toList();
    return [
      for (var i = 0; i < result.tokenCount; i++)
        TextSpan(
          text: widget.code.substring(result.tokenStart(i), result.tokenEnd(i)),
          style: styles[result.tokenStack(i)],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final label = widget.language.trim().isEmpty
        ? 'text'
        : widget.language.trim();
    final codeStyle = da.monoTextStyle(
      fontSize: 13,
      height: 1.6,
      color: da.codeFg,
    );
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: da.codeBg,
        borderRadius: da.borderRadiusRibbon,
        border: Border.all(color: da.hairline, width: 0.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: da.codeHead,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Text(
                  label,
                  style: da.monoTextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: da.codeMuted,
                  ),
                ),
                const Spacer(),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _copy,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.copy, size: 12, color: da.codeMuted),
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
            child: FutureBuilder<_CodeHighlight>(
              key: ObjectKey(_highlight),
              future: _highlight,
              builder: (context, snapshot) {
                final tokens = snapshot.data?.tokens;
                if (tokens == null) {
                  return Text(widget.code, style: codeStyle);
                }
                return Text.rich(
                  TextSpan(style: codeStyle, children: _buildSpans(tokens, da)),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Hairline-bordered rounded markdown table for subscription articles.
class SubscriptionMarkdownTable extends StatelessWidget {
  const SubscriptionMarkdownTable({
    super.key,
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
      fontSize: (textStyle.fontSize ?? 16) - 1.5,
      height: 1.55,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    final headerStyle = cellStyle.copyWith(
      fontWeight: FontWeight.w600,
      color: da.ink,
    );

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: da.readingSurfaceSolid,
        borderRadius: da.borderRadiusRibbon,
        border: Border.all(color: da.hairline, width: 0.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          textDirection: config.textDirection,
          defaultColumnWidth: const IntrinsicColumnWidth(),
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          border: TableBorder(
            horizontalInside: BorderSide(color: da.hairline, width: 0.5),
            verticalInside: BorderSide(
              color: da.hairline.withValues(alpha: 0.65),
              width: 0.5,
            ),
          ),
          children: [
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
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: raw.isEmpty
                        ? const SizedBox.shrink()
                        : GptMarkdown(
                            raw,
                            style: rows[r].isHeader ? headerStyle : cellStyle,
                            html: false,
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

/// 160ms directional fade-and-slide transition for J/K article navigation.
class SubscriptionArticleTransition extends StatefulWidget {
  const SubscriptionArticleTransition({
    super.key,
    required this.id,
    required this.index,
    required this.child,
  });

  final String? id;
  final int index;
  final Widget child;

  @override
  State<SubscriptionArticleTransition> createState() =>
      _SubscriptionArticleTransitionState();
}

class _SubscriptionArticleTransitionState
    extends State<SubscriptionArticleTransition>
    with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    duration: DaMotion.crossFade,
    value: 1,
  );
  late final _progress = _turn.drive(CurveTween(curve: DaMotion.curve));
  bool _backwards = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (DaMotion.isReduced(context)) _turn.value = 1;
  }

  @override
  void didUpdateWidget(covariant SubscriptionArticleTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.id == oldWidget.id) return;
    if (widget.id == null || oldWidget.id == null) {
      _turn.value = 1;
      return;
    }
    if (_turn.isAnimating) return;
    _backwards =
        widget.index >= 0 &&
        oldWidget.index >= 0 &&
        widget.index < oldWidget.index;
    if (DaMotion.isReduced(context)) {
      _turn.value = 1;
    } else {
      _turn.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyed = KeyedSubtree(key: ValueKey(widget.id), child: widget.child);
    if (_turn.isCompleted) return keyed;
    return ClipRect(
      child: FadeTransition(
        opacity: _progress.drive(Tween<double>(begin: 0.68, end: 1)),
        child: SlideTransition(
          position: _progress.drive(
            Tween(
              begin: Offset(_backwards ? -0.02 : 0.02, 0),
              end: Offset.zero,
            ),
          ),
          child: keyed,
        ),
      ),
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:val_highlight/advanced.dart';
import 'package:val_highlight/languages/all.dart';

import 'da_tokens.dart';

/// Syntax highlighting output containing a resolved language label and optional
/// [HighlightResult] tokens (`null` for plain text, oversized, or unknown code).
typedef DaSyntaxHighlight = ({String label, HighlightResult? tokens});

/// Maximum source length (UTF-16 code units) highlighted with `val_highlight`.
const int kDaSyntaxMaxSourceLength = 120000;

/// Maximum token count accepted from `val_highlight` before falling back to
/// plain text.
const int kDaSyntaxMaxTokenCount = 20000;

const _mermaidGrammar = Grammar(
  name: 'mermaid',
  rules: [
    TokenRule(r'%%[^\n]*', scope: Scopes.comment),
    QuotedString('"'),
    QuotedString("'"),
    TokenRule(r'(?:--+|==+|\.\.+)[>|x)o]?|<--+|\|', scope: Scopes.operator),
    TokenRule(r'\b\d+(?:\.\d+)?\b', scope: Scopes.number),
    KeywordRule({
      Scopes.keyword: [
        'graph',
        'flowchart',
        'sequenceDiagram',
        'classDiagram',
        'stateDiagram',
        'erDiagram',
        'gantt',
        'pie',
        'journey',
        'gitGraph',
        'mindmap',
        'timeline',
        'quadrantChart',
        'requirementDiagram',
        'architecture',
        'block',
        'packet',
        'xychart',
        'sankey',
        'kanban',
        'radar',
        'subgraph',
        'end',
        'direction',
        'participant',
        'actor',
        'activate',
        'deactivate',
        'autonumber',
        'loop',
        'alt',
        'else',
        'opt',
        'par',
        'and',
        'rect',
        'note',
        'Note',
        'over',
        'right',
        'left',
        'of',
        'as',
        'title',
        'section',
        'class',
        'classDef',
        'style',
        'linkStyle',
        'click',
        'accTitle',
        'accDescr',
      ],
      Scopes.literal: ['TB', 'TD', 'BT', 'LR', 'RL', 'true', 'false'],
    }),
  ],
);

const _consoleGrammar = Grammar(
  name: 'console',
  aliases: ['shellsession', 'shell-session'],
  rules: [
    RegionRule(
      begin: r'^\s{0,3}[/~\w.\[\]()@-]*[>%$#] ?',
      end: r'$',
      beginScope: Scopes.meta,
      embed: bashLanguage,
    ),
  ],
);

const _httpGrammar = Grammar(
  name: 'http',
  rules: [
    TokenRule(
      r'^(?:GET|HEAD|POST|PUT|PATCH|DELETE|CONNECT|OPTIONS|TRACE)\b',
      scope: Scopes.keyword,
    ),
    TokenRule(r'HTTP/\d(?:\.\d)?', scope: Scopes.meta),
    TokenRule(r'\b\d{3}\b', scope: Scopes.number),
    TokenRule(r'^[\w-]+(?=:)', scope: Scopes.attribute),
  ],
);

const Set<String> _plainTextNames = <String>{
  'txt',
  'text',
  'plain',
  'plaintext',
};

/// Shared `val_highlight` grammar registry augmented with Mermaid, HTTP, and
/// console-session grammars.
final LanguageRegistry daSyntaxLanguageRegistry = allLanguagesRegistry()
  ..add(_mermaidGrammar)
  ..add(_httpGrammar)
  ..add(_consoleGrammar);

/// Normalizes common fenced-code language aliases to canonical grammar names.
String daNormalizeSyntaxLanguageAlias(String language) =>
    switch (language.trim().toLowerCase()) {
      'sh' || 'shell' || 'zsh' => 'bash',
      'svg' || 'htm' || 'vue' || 'svelte' => 'html',
      'proto' => 'protobuf',
      'python3' => 'python',
      'ts' => 'typescript',
      'js' => 'javascript',
      'docker' => 'dockerfile',
      final other => other,
    };

/// Resolves a [Grammar] for [hint] or [fileName], optionally remapping custom
/// JSON-backed languages (such as `dontsapp-*` blocks) via [jsonBackedLanguages].
Grammar? daLookupSyntaxGrammar({
  String fileName = '',
  String hint = '',
  Set<String> jsonBackedLanguages = const <String>{},
}) {
  final trimmedHint = hint.trim().toLowerCase();
  final base = fileName.split('/').last;
  final suffix = base.lastIndexOf('.');
  final extension = suffix > 0 ? base.substring(suffix + 1) : base;
  final name = trimmedHint.isEmpty ? extension.toLowerCase() : trimmedHint;
  if (name.isEmpty || _plainTextNames.contains(name)) return null;
  if (jsonBackedLanguages.contains(name)) {
    return daSyntaxLanguageRegistry.lookup('json');
  }
  final alias = daNormalizeSyntaxLanguageAlias(name);
  return daSyntaxLanguageRegistry.lookup(alias) ??
      (trimmedHint.isEmpty && fileName.isNotEmpty
          ? daSyntaxLanguageRegistry.forFileName(fileName)
          : null);
}

/// Highlights [source] for fenced code blocks using `val_highlight`, running on
/// a background isolate when [source] is at least 4 KiB.
Future<DaSyntaxHighlight> daHighlightCode(
  String source, {
  String language = '',
  Set<String> jsonBackedLanguages = const <String>{},
}) {
  final normalized = language.trim().toLowerCase();
  final label = normalized.isEmpty ? 'text' : language.trim();
  if (source.isEmpty ||
      source.length > kDaSyntaxMaxSourceLength ||
      normalized.isEmpty ||
      _plainTextNames.contains(normalized)) {
    return Future<DaSyntaxHighlight>.value((label: label, tokens: null));
  }
  final input = (
    source: source,
    label: label,
    language: normalized,
    jsonBacked: jsonBackedLanguages.contains(normalized),
  );
  if (source.length >= 4096) {
    return compute(
      _runHighlightCode,
      input,
      debugLabel: 'DaCodeBlock syntax highlight',
    );
  }
  return Future<DaSyntaxHighlight>.value(_runHighlightCode(input));
}

DaSyntaxHighlight _runHighlightCode(
  ({String source, String label, String language, bool jsonBacked}) input,
) {
  final grammar = daLookupSyntaxGrammar(
    hint: input.language,
    jsonBackedLanguages: input.jsonBacked
        ? <String>{input.language}
        : const <String>{},
  );
  if (grammar == null) return (label: input.label, tokens: null);
  try {
    final result = Highlighter(
      registry: daSyntaxLanguageRegistry,
    ).highlight(input.source, language: grammar);
    return (
      label: input.label,
      tokens: result.tokenCount <= kDaSyntaxMaxTokenCount ? result : null,
    );
  } on Exception {
    return (label: input.label, tokens: null);
  }
}

/// Builds the Native Light/Dark [ValTheme] mapped 1:1 from [DaTokens] syntax
/// colors so code blocks stay WCAG AA readable across both themes.
ValTheme daCodeSyntaxTheme(DaTokens da) {
  final isDark = da.brightness == Brightness.dark;
  return ValTheme(
    name: isDark ? 'dontsapp-native-dark' : 'dontsapp-native-light',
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
      Scopes.addition: Style(
        color: da.codeFg.toARGB32(),
        background: da.successTint.toARGB32(),
      ),
      Scopes.deletion: Style(
        color: da.codeFg.toARGB32(),
        background: da.dangerTint.toARGB32(),
      ),
      Scopes.invalid: Style(color: da.danger.toARGB32(), underline: true),
    },
  );
}

/// Converts a `val_highlight` [Style] to a Flutter [TextStyle].
TextStyle daSyntaxTokenTextStyle(Style style) => TextStyle(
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

/// Resolves highlighted [TextSpan] slices for [code] using [result] and [theme].
List<TextSpan> daBuildSyntaxSpans(
  String code,
  HighlightResult result,
  ValTheme theme,
) {
  final styles = theme.resolve(result.scopes).map(daSyntaxTokenTextStyle).toList();
  return <TextSpan>[
    for (var i = 0; i < result.tokenCount; i++)
      TextSpan(
        text: code.substring(result.tokenStart(i), result.tokenEnd(i)),
        style: styles[result.tokenStack(i)],
      ),
  ];
}

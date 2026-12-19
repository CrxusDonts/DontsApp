import 'package:flutter/foundation.dart';
import 'package:val_highlight/advanced.dart';

import '../../ui/core/da_syntax_highlight.dart';

typedef WorkspaceSyntax = DaSyntaxHighlight;

const _products = <String, String>{
  'dontsapp-chart': '图表',
  'dontsapp-metrics': '指标卡',
  'dontsapp-timeline': '时间线',
  'dontsapp-tabs': '分栏视图',
};

/// Highlight only a declared language or recognized filename, preserving offsets
/// into the original source. The cap matches the editor's code-preview contract.
Future<WorkspaceSyntax> workspaceSyntax(
  String source,
  String fileName,
  String? hint,
) {
  final input = (source: source, fileName: fileName, hint: hint);
  if (source.length >= 4096 && source.length <= kDaSyntaxMaxSourceLength) {
    return compute(_highlight, input, debugLabel: 'Agent artifact syntax');
  }
  return Future.value(_highlight(input));
}

WorkspaceSyntax _highlight(
  ({String source, String fileName, String? hint}) input,
) {
  final fileName = input.fileName;
  final source = input.source;
  final base = fileName.split('/').last;
  final suffix = base.lastIndexOf('.');
  final hint = input.hint?.trim() ?? '';
  final extension = suffix > 0 ? base.substring(suffix + 1) : base;
  final name = (hint.isEmpty ? extension : hint).toLowerCase();
  final extra = _products[name];
  final grammar = daLookupSyntaxGrammar(
    fileName: fileName,
    hint: hint,
    jsonBackedLanguages: _products.keys.toSet(),
  );
  if ((hint.isEmpty && suffix <= 0 && grammar == null) ||
      name.isEmpty ||
      const {'txt', 'text', 'plain', 'plaintext'}.contains(name)) {
    return (label: '纯文本', tokens: null);
  }
  if (grammar == null) return (label: '$name（未启用高亮）', tokens: null);
  final label = extra ?? _languageLabel(grammar.name);
  if (source.isEmpty ||
      source.length > kDaSyntaxMaxSourceLength ||
      fileName.length > 1024) {
    return (label: label, tokens: null);
  }
  try {
    final result = Highlighter(
      registry: daSyntaxLanguageRegistry,
    ).highlight(source, language: grammar);
    return (
      label: label,
      tokens: result.tokenCount <= kDaSyntaxMaxTokenCount ? result : null,
    );
  } on Exception {
    return (label: label, tokens: null);
  }
}

String _languageLabel(String language) => switch (language) {
  'typescript' => 'TypeScript',
  'tsx' => 'TSX',
  'javascript' => 'JavaScript',
  'jsx' => 'JSX',
  'csharp' => 'C#',
  'cpp' => 'C++',
  'objectivec' => 'Objective-C',
  'json' => 'JSON',
  'yaml' => 'YAML',
  'ini' || 'toml' => 'INI / TOML',
  'groovy' => 'Groovy / Gradle',
  'graphql' => 'GraphQL',
  'protobuf' => 'Protocol Buffers',
  'bash' => 'Shell / Bash',
  'powershell' => 'PowerShell',
  'html' || 'xml' => 'HTML / XML',
  'css' => 'CSS',
  'scss' => 'SCSS',
  'sql' => 'SQL',
  'php' => 'PHP',
  'diff' => 'Diff / Patch',
  'console' => '终端会话',
  'http' => 'HTTP',
  _ => language[0].toUpperCase() + language.substring(1),
};

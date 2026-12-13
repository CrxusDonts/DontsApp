import 'dart:convert';

enum AgentInteractiveTone { done, next, idle, redo }

typedef AgentInteractiveState = ({String text, AgentInteractiveTone tone});
typedef AgentInteractivePath = ({
  String label,
  List<AgentInteractiveState> states,
});
typedef AgentInteractiveBar = ({String label, num value});
typedef AgentInteractiveOption = ({
  String label,
  String summary,
  String reason,
  List<AgentInteractivePath> paths,
  List<AgentInteractiveBar> bars,
});

class AgentInteractiveModel {
  AgentInteractiveModel._(
    this.title,
    this.prompt,
    this.steps,
    this.unit,
    this.options,
  );

  final String title, prompt;
  final List<String> steps;
  final String? unit;
  final List<AgentInteractiveOption> options;

  double get maximum => options
      .expand((option) => option.bars)
      .fold(0.0, (max, bar) => bar.value > max ? bar.value.toDouble() : max);

  static AgentInteractiveModel? parse(String raw) {
    final input = raw.trim();
    if (input.length > 32768 || utf8.encode(input).length > 32768) return null;
    try {
      final root = _object(jsonDecode(input));
      _validateKeys(root, {
        'version',
        'title',
        'prompt',
        'steps',
        'unit',
        'options',
      });
      if (root['version'] != 1) return null;
      final title = _text(root['title'], 60);
      final prompt = _text(root['prompt'], 80);
      final flow = root.containsKey('steps');
      if (flow == root.containsKey('unit')) return null;
      final steps = flow
          ? _array(root['steps'], 2, 5).map((v) => _text(v, 16)).toList()
          : const <String>[];
      if (steps.toSet().length != steps.length) return null;
      final unit = flow ? null : _text(root['unit'], 12);
      final options = [
        for (final item in _array(root['options'], 2, 6))
          _option(_object(item), steps.length),
      ];
      if (options.map((option) => option.label).toSet().length !=
          options.length) {
        return null;
      }
      final expected = _labels(options.first);
      if (expected.toSet().length != expected.length ||
          !options.skip(1).any((option) => _differs(options.first, option))) {
        return null;
      }
      if (options.skip(1).any((option) {
        final labels = _labels(option);
        return labels.length != expected.length ||
            labels.indexed.any((pair) => pair.$2 != expected[pair.$1]);
      })) {
        return null;
      }
      return AgentInteractiveModel._(title, prompt, steps, unit, options);
    } on FormatException {
      return null;
    } on StackOverflowError {
      return null;
    }
  }
}

List<String> _labels(AgentInteractiveOption option) => [
  ...option.paths.map((path) => path.label),
  ...option.bars.map((bar) => bar.label),
];

AgentInteractiveOption _option(Map<String, dynamic> input, int steps) {
  _validateKeys(input, {'label', 'summary', 'reason', 'paths', 'bars'});
  final flow = steps > 0;
  if (flow ? input.containsKey('bars') : input.containsKey('paths')) {
    throw const FormatException();
  }
  return (
    label: _text(input['label'], 24),
    summary: _text(input['summary'], 100),
    reason: _text(input['reason'], 240),
    paths: flow
        ? _array(input['paths'], 1, 3).map(_object).map((path) {
            _validateKeys(path, {'label', 'states'});
            return (
              label: _text(path['label'], 24),
              states: _array(path['states'], steps, steps).map(_object).map((
                state,
              ) {
                _validateKeys(state, {'text', 'tone'});
                return (
                  text: _text(state['text'], 16),
                  tone: AgentInteractiveTone.values.firstWhere(
                    (tone) => tone.name == state['tone'],
                    orElse: () => throw const FormatException(),
                  ),
                );
              }).toList(),
            );
          }).toList()
        : const [],
    bars: flow
        ? const []
        : _array(input['bars'], 1, 6).map(_object).map((bar) {
            _validateKeys(bar, {'label', 'value'});
            final value = bar['value'];
            if (value is! num || !value.isFinite || value < 0) {
              throw const FormatException();
            }
            return (label: _text(bar['label'], 24), value: value);
          }).toList(),
  );
}

bool _differs(AgentInteractiveOption a, AgentInteractiveOption b) {
  final statesA = a.paths.expand((path) => path.states).toList();
  final statesB = b.paths.expand((path) => path.states).toList();
  final barsA = a.bars.map((bar) => bar.value).toList();
  final barsB = b.bars.map((bar) => bar.value).toList();
  if (statesA.length != statesB.length || barsA.length != barsB.length) {
    return true;
  }
  return statesA.indexed.any((pair) => pair.$2 != statesB[pair.$1]) ||
      barsA.indexed.any((pair) => pair.$2 != barsB[pair.$1]);
}

void _validateKeys(Map<String, dynamic> data, Set<String> allowed) {
  if (data.keys.any((key) => !allowed.contains(key))) {
    throw const FormatException();
  }
}

Map<String, dynamic> _object(Object? value) {
  if (value is Map<String, dynamic>) return value;
  throw const FormatException();
}

List<dynamic> _array(Object? value, int min, int max) {
  if (value is List && value.length >= min && value.length <= max) return value;
  throw const FormatException();
}

final _control = RegExp(r'[\u0000-\u001f\u007f-\u009f\u2028\u2029]');

String _text(Object? value, int max) {
  if (value is String &&
      !_control.hasMatch(value) &&
      value.trim().isNotEmpty &&
      value.trim().runes.length <= max) {
    return value.trim();
  }
  throw const FormatException();
}

final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})([^\r\n]*)\r?$', multiLine: true);
const _interactiveLanguage = 'dontsapp-interactive';

/// Removes the private answer payload before Markdown rendering and copying.
/// Honors existing Markdown fences so examples containing the marker stay safe.
({String markdown, AgentInteractiveModel? model}) splitAgentInteractiveAnswer(
  String data, {
  bool streaming = false,
  bool stripRuntimeSource = false,
}) {
  if (!stripRuntimeSource && !data.toLowerCase().contains('dontsapp-inter')) {
    return (markdown: data, model: null);
  }
  String? opening;
  int? payloadStart;
  int? hiddenFrom;
  final prose = StringBuffer();
  var copiedThrough = 0;
  AgentInteractiveModel? model;
  for (final match in _fence.allMatches(data)) {
    final marker = match[1]!;
    final info = match[2]!.trim();
    final active = opening;
    if (active != null) {
      if (marker[0] != active[0] ||
          marker.length < active.length ||
          info.isNotEmpty) {
        continue;
      }
      opening = null;
      if (hiddenFrom case final start?) {
        prose.write(data.substring(copiedThrough, start));
        copiedThrough = match.end;
        if (!streaming &&
            payloadStart != null &&
            marker == '```' &&
            data.substring(match.end).trim().isEmpty) {
          model = AgentInteractiveModel.parse(
            data.substring(payloadStart, match.start),
          );
        }
        hiddenFrom = null;
        payloadStart = null;
      }
      continue;
    }
    opening = marker;
    final language = info.split(RegExp(r'\s+')).first.toLowerCase();
    if (language == _interactiveLanguage ||
        (language.startsWith('dontsapp-inter') &&
            _interactiveLanguage.startsWith(language))) {
      hiddenFrom = match.start;
      if (marker == '```' && info.toLowerCase() == _interactiveLanguage) {
        payloadStart = match.end;
      }
    } else if (stripRuntimeSource &&
        const {'dontsapp-widget', 'dontsapp-html'}.contains(info)) {
      hiddenFrom = match.start;
    }
  }
  if (hiddenFrom == null && copiedThrough == 0) {
    return (markdown: data, model: null);
  }
  prose.write(data.substring(copiedThrough, hiddenFrom ?? data.length));
  return (markdown: prose.toString().trim(), model: model);
}

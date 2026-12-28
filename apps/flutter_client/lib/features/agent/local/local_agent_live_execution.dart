import 'local_agent_process.dart';
import 'local_agent_report.dart';

/// Holds live in-flight execution state (steps, effects, thinking summary,
/// elapsed timing, and auto-compaction markers) for an active local turn.
class LocalLiveExecution {
  String? activity;
  final steps = <LocalToolResult>[];
  final _effectsById = <String, LocalToolResult>{};
  List<LocalToolResult> get effects =>
      List<LocalToolResult>.unmodifiable(_effectsById.values);
  final thinking = StringBuffer();
  bool thinkingActive = false;
  int? startedAt;
  int? activeMillis;

  int? get elapsedMillis {
    if (activeMillis != null) return activeMillis;
    if (startedAt == null) return null;
    final delta = DateTime.now().millisecondsSinceEpoch - startedAt!;
    return delta < 0 ? 0 : delta;
  }

  bool isAutoCompacting(bool running) =>
      running &&
      (activity == 'context_compaction' ||
          steps.any(
            (step) =>
                step.tool == 'context_compaction' &&
                step.outcome == LocalToolOutcome.running,
          ));

  List<LocalToolResult> get completedCompactions => steps
      .where(
        (step) =>
            step.tool == 'context_compaction' &&
            step.outcome == LocalToolOutcome.completed,
      )
      .toList(growable: false);

  void start() {
    clear();
    startedAt = DateTime.now().millisecondsSinceEpoch;
  }

  void clear() {
    activity = null;
    steps.clear();
    _effectsById.clear();
    thinking.clear();
    thinkingActive = false;
    startedAt = null;
    activeMillis = null;
  }

  void restore(LocalPayload data, String? activeMode) {
    clear();
    if (data['activity'] case final String action when action.isNotEmpty) {
      activity = action;
      thinkingActive = action == 'thinking';
    }
    if (data['thinkingSummary'] case final String summary
        when summary.isNotEmpty) {
      thinking.write(summary);
    }
    if (data['startedAt'] case final num started) {
      startedAt = started.toInt();
    }
    if (data['activeMillis'] case final num active) {
      activeMillis = active.toInt();
    }
    if (data['steps'] case final List rawSteps) {
      for (final raw in rawSteps.cast<LocalPayload>()) {
        steps.add(parseLocalStep(raw));
      }
    }
    if (data['effects'] case final List rawEffects) {
      for (final (index, raw) in rawEffects.cast<LocalPayload>().indexed) {
        final key = raw['id'] as String? ?? 'effect-$index';
        _effectsById[key] = parseLocalEffect(raw, activeMode);
      }
    }
  }

  void onActivity(String action) {
    activity = action;
    thinkingActive = action == 'thinking';
  }

  void onThinking(String chunk) {
    if (chunk.isEmpty) return;
    thinking.write(chunk);
    thinkingActive = true;
    activity = 'thinking';
  }

  void onStep(LocalPayload event) {
    final step = parseLocalStep(event);
    final index = event['index'] is num
        ? (event['index'] as num).toInt()
        : steps.length;
    if (index >= 0 && index < steps.length) {
      steps[index] = step;
    } else {
      steps.add(step);
    }
    thinkingActive = false;
  }

  void onEffect(LocalPayload raw, String? activeMode) {
    final key = raw['id'] as String? ?? 'effect-${_effectsById.length}';
    _effectsById[key] = parseLocalEffect(raw, activeMode);
    thinkingActive = false;
  }

  void onApproval(LocalPayload raw, String? activeMode) {
    final key = raw['approvalId'] as String? ?? 'effect-${_effectsById.length}';
    _effectsById[key] = parseLocalEffect(
      {
        ...raw,
        'id': key,
        'state': 'awaiting_approval',
      },
      raw['commandMode'] as String? ?? activeMode,
    );
    thinkingActive = false;
  }

  void onAnswerDelta() {
    thinkingActive = false;
    activity = null;
  }
}

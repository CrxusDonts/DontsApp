import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

import '../../data/api_client.dart';
import 'agent_protocol.dart';
import 'agent_slash_commands.dart';

enum QuickMode { mention, skill }

class QuickTrigger {
  const QuickTrigger(this.mode, this.start, this.end, this.query);
  final QuickMode mode;
  final int start, end;
  final String query;
  String get key => '${mode.name}:$start';
}

QuickTrigger? detectAgentQuickTrigger(TextEditingValue value) {
  final selection = value.selection;
  if (!selection.isValid ||
      !selection.isCollapsed ||
      (value.composing.isValid && !value.composing.isCollapsed)) {
    return null;
  }
  final caret = selection.extentOffset;
  if (caret < 0 || caret > value.text.length) return null;
  final before = value.text.substring(0, caret);
  for (final entry in [
    (QuickMode.skill, RegExp(r'(^|[^A-Za-z0-9._/:-])/([^\s/\n]{0,60})$')),
    (QuickMode.mention, RegExp(r'(^|[^A-Za-z0-9._-])@([^@\r\n\t]{0,60})$')),
  ]) {
    final match = entry.$2.firstMatch(before);
    if (match != null) {
      return QuickTrigger(
        entry.$1,
        match.start + (match.group(1)?.length ?? 0),
        caret,
        match.group(2) ?? '',
      );
    }
  }
  return null;
}

TextEditingValue removeAgentQuickToken(
  TextEditingValue value,
  QuickTrigger trigger,
) {
  if (trigger.start < 0 ||
      trigger.end > value.text.length ||
      trigger.start > trigger.end) {
    return value;
  }
  final before = value.text.substring(0, trigger.start);
  var after = value.text.substring(trigger.end);
  if (before.endsWith(' ') && after.startsWith(' ')) after = after.substring(1);
  return TextEditingValue(
    text: before + after,
    selection: TextSelection.collapsed(offset: before.length),
  );
}

class AgentConversationGroup {
  const AgentConversationGroup(this.label, this.items);
  final String label;
  final List<Map<String, dynamic>> items;
}

/// API timestamps may include an offset while the local store uses UTC. Sort
/// by the instant rather than the display string, with a stable tie breaker.
List<Map<String, dynamic>> orderedAgentConversations(
  Iterable<Map<String, dynamic>> entries, {
  int Function(Map<String, dynamic>)? priority,
}) {
  final sorted =
      [
        for (final row in entries)
          (
            row: row,
            priority: priority?.call(row) ?? 0,
            time:
                DateTime.tryParse('${row['updatedAt'] ?? ''}')
                    ?.microsecondsSinceEpoch ??
                0,
          ),
      ]..sort((a, b) {
        final order = a.priority.compareTo(b.priority);
        if (order != 0) return order;
        final recent = b.time.compareTo(a.time);
        return recent != 0
            ? recent
            : '${a.row['id']}'.compareTo('${b.row['id']}');
      });
  return [for (final item in sorted) item.row];
}

List<AgentConversationGroup> groupAgentConversations(
  Iterable<Map<String, dynamic>> entries,
  DateTime now,
) {
  final midnight = DateTime(now.year, now.month, now.day);
  final buckets = List.generate(4, (_) => <Map<String, dynamic>>[]);
  for (final entry in entries) {
    final time = DateTime.tryParse('${entry['updatedAt'] ?? ''}')?.toLocal();
    final index = time == null
        ? 3
        : !time.isBefore(midnight)
        ? 0
        : !time.isBefore(DateTime(now.year, now.month, now.day - 1))
        ? 1
        : !time.isBefore(DateTime(now.year, now.month, now.day - 6))
        ? 2
        : 3;
    buckets[index].add(entry);
  }
  const labels = ['今天', '昨天', '过去 7 天', '更早'];
  return [
    for (var i = 0; i < 4; i++)
      if (buckets[i].isNotEmpty)
        AgentConversationGroup(
          labels[i],
          orderedAgentConversations(buckets[i]),
        ),
  ];
}

typedef AgentCompactCommandState = ({bool enabled, String? disabledReason});

class QuickItem {
  const QuickItem(
    this.kind,
    this.id,
    this.title,
    this.description, {
    this.badge,
    this.disabled = false,
    this.insertText,
  });
  final String kind, id, title, description;
  final String? badge;
  final bool disabled;
  final String? insertText;
}

class AgentSkillCache {
  AgentSkillCache(this.api, {this.owner});
  final ApiClient api;
  final Object? Function()? owner;
  Object? _scope;
  bool _hasScope = false;
  List<Map<String, dynamic>>? _items;
  DateTime? _expires;
  Future<List<Map<String, dynamic>>>? _pending;
  int _generation = 0;

  void invalidate() {
    _generation++;
    _items = null;
    _expires = null;
    _pending = null;
  }

  Future<List<Map<String, dynamic>>> list() async {
    final scope = owner?.call();
    if (owner != null && scope == null) throw StateError('用户会话不可用');
    if (!_hasScope || _scope != scope) {
      invalidate();
      _scope = scope;
      _hasScope = true;
    }
    if (_items != null && DateTime.now().isBefore(_expires!)) return _items!;
    if (_pending != null) return _pending!;
    final generation = _generation;
    final future = () async {
      final result = agentList(
        await api.get('/api/v1/agent/skills', query: {'enabled': true}),
      );
      if (generation != _generation || (owner != null && owner!() != scope)) {
        throw StateError('用户会话已变化');
      }
      _items = result;
      _expires = DateTime.now().add(const Duration(seconds: 60));
      return result;
    }();
    _pending = future;
    try {
      return await future;
    } finally {
      if (identical(_pending, future)) _pending = null;
    }
  }
}

class AgentQuickMenu extends ChangeNotifier {
  AgentQuickMenu(
    this.api,
    this.input, {
    this.canTrigger,
    this.compactState,
    this.canAttach,
    AgentSkillCache? skillCache,
  }) : skillCache = skillCache ?? AgentSkillCache(api) {
    input.addListener(_changed);
    _changed();
  }
  final ApiClient api;
  final TextEditingController input;
  final bool Function()? canTrigger;
  final AgentCompactCommandState Function()? compactState;
  final bool Function(QuickItem)? canAttach;
  bool disabled(QuickItem item) =>
      item.disabled ||
      (item.kind != 'command' && canAttach?.call(item) == false);

  KeyEventResult handleKey(
    KeyEvent event,
    ValueChanged<QuickItem> select,
    ValueChanged<String> notice,
  ) {
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      dismiss();
      return KeyEventResult.handled;
    }
    if (keys.isShiftPressed ||
        keys.isAltPressed ||
        keys.isControlPressed ||
        keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      move(key == LogicalKeyboardKey.arrowDown ? 1 : -1);
      return KeyEventResult.handled;
    }
    if (key != LogicalKeyboardKey.enter &&
        key != LogicalKeyboardKey.numpadEnter &&
        key != LogicalKeyboardKey.tab) {
      return KeyEventResult.ignored;
    }
    if (items.isEmpty) {
      return key == LogicalKeyboardKey.tab
          ? KeyEventResult.ignored
          : KeyEventResult.handled;
    }
    final chosen = items[active];
    if (!disabled(chosen)) {
      select(chosen);
    } else if (key != LogicalKeyboardKey.tab) {
      notice(
        chosen.kind == 'command'
            ? chosen.description
            : chosen.kind == 'skill'
            ? '最多挂载 5 个技能。'
            : '最多挂载 5 个页面或收集卡片。',
      );
      if (chosen.kind != 'command') dismiss();
    }
    return KeyEventResult.handled;
  }

  final AgentSkillCache skillCache;
  QuickTrigger? trigger;
  List<QuickItem> items = [];
  int active = 0;
  bool loading = false;
  String? error, skillError, _dismissed;
  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  List<QuickItem> _matchingCommands(QuickTrigger request) {
    if (request.mode != QuickMode.skill) return const <QuickItem>[];
    if (!isAgentSlashCommandAtStart(input.text, request.start)) {
      return const <QuickItem>[];
    }
    final matched = matchAgentSlashCommands(request.query);
    if (matched.isEmpty) return const <QuickItem>[];
    final compact =
        compactState?.call() ?? (enabled: true, disabledReason: null);
    return <QuickItem>[
      for (final spec in matched)
        QuickItem(
          'command',
          spec.id,
          spec.title,
          spec.id == agentCompactSlashCommand.id && !compact.enabled
              ? (compact.disabledReason ?? '当前暂不可压缩上下文')
              : spec.description,
          badge: spec.id == agentCompactSlashCommand.id && !compact.enabled
              ? null
              : spec.argumentHint,
          disabled: spec.id == agentCompactSlashCommand.id && !compact.enabled,
          insertText: spec.insertText,
        ),
    ];
  }

  int _firstSelectableIndex(List<QuickItem> list) {
    final idx = list.indexWhere((item) => !disabled(item));
    return idx >= 0 ? idx : 0;
  }

  void refreshCommands() {
    final current = trigger;
    if (current == null || current.mode != QuickMode.skill) return;
    final commands = _matchingCommands(current);
    final nonCommands = items.where((item) => item.kind != 'command').toList();
    final next = <QuickItem>[...commands, ...nonCommands];
    var changed = next.length != items.length;
    if (!changed) {
      for (var i = 0; i < next.length; i++) {
        final a = next[i], b = items[i];
        if (a.kind != b.kind ||
            a.id != b.id ||
            a.disabled != b.disabled ||
            a.description != b.description ||
            a.badge != b.badge) {
          changed = true;
          break;
        }
      }
    }
    if (!changed) return;
    items = next;
    if (active >= items.length ||
        (items.isNotEmpty && disabled(items[active]))) {
      active = _firstSelectableIndex(items);
    }
    _notify();
  }

  void _changed() {
    final next = canTrigger?.call() == false
        ? null
        : detectAgentQuickTrigger(input.value);
    if (_dismissed != null && next?.key != _dismissed) _dismissed = null;
    if (next == null || next.key == _dismissed) {
      if (trigger != null || loading) {
        trigger = null;
        items = [];
        loading = false;
        error = null;
        skillError = null;
        _timer?.cancel();
        _generation++;
        _notify();
      }
      return;
    }
    if (trigger?.key == next.key &&
        trigger?.query == next.query &&
        trigger?.end == next.end) {
      return;
    }
    trigger = next;
    final commands = _matchingCommands(next);
    items = commands;
    active = _firstSelectableIndex(commands);
    loading = true;
    error = null;
    skillError = null;
    _timer?.cancel();
    final generation = ++_generation;
    _timer = Timer(
      const Duration(milliseconds: 100),
      () => _search(next, generation),
    );
    _notify();
  }

  Future<void> _search(QuickTrigger request, int generation) async {
    try {
      final List<QuickItem> found;
      if (request.mode == QuickMode.skill) {
        final commands = _matchingCommands(request);
        List<Map<String, dynamic>> all;
        try {
          all = await skillCache.list();
        } catch (e) {
          if (_disposed || generation != _generation) return;
          if (commands.isNotEmpty) {
            items = commands;
            active = _firstSelectableIndex(commands);
            error = null;
            skillError = '$e';
            loading = false;
            _notify();
            return;
          }
          rethrow;
        }
        final q = request.query.toLowerCase();
        int score(Map<String, dynamic> item) {
          final name = '${item['name'] ?? ''}'.toLowerCase(),
              desc = '${item['description'] ?? ''}'.toLowerCase();
          if (q.isEmpty) return 1;
          if (name.startsWith(q)) return 100;
          if (name.contains(q)) return 80;
          var i = 0;
          for (final rune in name.runes) {
            if (i < q.length && String.fromCharCode(rune) == q[i]) i++;
          }
          if (i == q.length) return 60;
          return desc.contains(q) ? 40 : 0;
        }

        final ranked =
            all
                .map((s) => (item: s, score: score(s)))
                .where((e) => e.score > 0)
                .toList()
              ..sort((a, b) => b.score.compareTo(a.score));
        found = <QuickItem>[
          ...commands,
          for (final entry in ranked)
            if (entry.item['id'] is String)
              QuickItem(
                'skill',
                '${entry.item['id']}',
                '${entry.item['name']}',
                '${entry.item['description'] ?? ''}',
              ),
        ];
      } else {
        Future<List<Map<String, dynamic>>> pages() async {
          if (request.query.isEmpty) {
            return agentList(
              await api.get('/api/v1/documents', query: {'limit': 6}),
            );
          }
          return agentList(
            await api.get(
              '/api/v1/agent/context-documents',
              query: {'q': request.query},
            ),
          );
        }

        Future<List<Map<String, dynamic>>> captures() async => agentList(
          agentMap(
            await api.get(
              '/api/v1/captures',
              query: {
                'view': 'all',
                'limit': 20,
                if (request.query.isNotEmpty) 'q': request.query,
              },
            ),
          )['items'],
        );
        final results = await Future.wait([
          pages().then(
            (v) => (v, true),
            onError: (_) => (<Map<String, dynamic>>[], false),
          ),
          captures().then(
            (v) => (v, true),
            onError: (_) => (<Map<String, dynamic>>[], false),
          ),
        ]);
        if (!results[0].$2 && !results[1].$2) throw StateError('未能读取上下文列表。');
        found = [
          for (final p in results[0].$1.take(6))
            if (p['id'] is String)
              QuickItem(
                'document',
                '${p['id']}',
                '${p['title'] ?? '未命名'}',
                '${p['snippet'] ?? ''}',
              ),
          for (final c in results[1].$1.take(4))
            if (c['id'] is String)
              QuickItem(
                'capture',
                '${c['id']}',
                '${c['displayTitle'] ?? '未命名'}',
                '${agentMap(c['enrichment'])['summary'] ?? agentMap(c['snapshot'])['description'] ?? c['rawText'] ?? ''}',
              ),
        ];
      }
      if (_disposed || generation != _generation) return;
      items = found;
      active = _firstSelectableIndex(found);
      loading = false;
      skillError = null;
      _notify();
    } catch (e) {
      if (_disposed || generation != _generation) return;
      error = '$e';
      loading = false;
      _notify();
    }
  }

  void move(int delta) {
    if (items.isEmpty) return;
    if (items.every(disabled)) return;
    var next = active;
    for (var step = 0; step < items.length; step++) {
      next = (next + delta) % items.length;
      if (!disabled(items[next])) break;
    }
    active = next;
    _notify();
  }

  void dismiss() {
    final current = trigger;
    if (current == null) return;
    _dismissed = current.key;
    trigger = null;
    items = [];
    loading = false;
    error = null;
    skillError = null;
    _timer?.cancel();
    _generation++;
    _notify();
  }

  void consume() {
    final current = trigger;
    if (current == null) return;
    _dismissed = current.key;
    trigger = null;
    items = [];
    loading = false;
    error = null;
    skillError = null;
    _timer?.cancel();
    _generation++;
    input.value = removeAgentQuickToken(input.value, current);
    _notify();
  }

  void completeCommand(String replacement) {
    final current = trigger;
    if (current == null) return;
    _dismissed = current.key;
    trigger = null;
    items = [];
    loading = false;
    error = null;
    skillError = null;
    _timer?.cancel();
    _generation++;
    input.value = replaceAgentQuickToken(input.value, current, replacement);
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _generation++;
    input.removeListener(_changed);
    super.dispose();
  }
}

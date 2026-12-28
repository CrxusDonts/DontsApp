import '../../../ui/core/da_formatters.dart';
import '../agent_execution_tool_meta.dart';
import 'local_agent_models.dart';
import 'local_agent_process.dart';
import 'local_agent_storage.dart';

String localToolLabel(String action) {
  final tool = action.startsWith('preparing:')
      ? action.substring('preparing:'.length)
      : action;
  return switch (tool) {
    'model' => '正在处理',
    'thinking' => '正在思考',
    'context_compaction' => '自动压缩上下文',
    'list_files' => '查看目录',
    'search_files' => '搜索文件',
    'read_file' => '读取文件',
    'write_file' => '写入文件',
    'edit_file' => '修改文件',
    'show_interactive' => '生成交互演示',
    'execute' => '执行命令',
    'memory' => '管理本机记忆',
    'mcp_discover' => '读取外部工具目录',
    'mcp_call' => '查询外部服务',
    'delegate_tasks' => '委派只读子任务',
    _ => agentExecutionToolLabel(tool),
  };
}

String localActivityPhrase(String action) {
  if (action == 'model') return '正在处理';
  if (action == 'thinking') return '正在思考';
  if (action == 'context_compaction') return '正在自动压缩上下文';
  if (action.startsWith('preparing:')) {
    return '正在准备：${localToolLabel(action)}';
  }
  final label = localToolLabel(action);
  return label.startsWith('正在') ? label : '正在$label';
}

enum LocalToolOutcome {
  completed('已完成'),
  success('已成功'),
  failed('已失败'),
  running('执行中'),
  awaiting('待确认'),
  denied('已拒绝'),
  expired('已失效'),
  unknown('结果待核实');

  const LocalToolOutcome(this.label);
  final String label;
}

/// An extra grant belongs to one Shell command. Approvals and saved receipts
/// must interpret it identically. Git and runtime grants are mutually exclusive.
enum LocalShellAccess {
  standard(null),
  git('Git 只读查询'),
  java('Java/JDK 命令', 'java'),
  node('Node.js 命令', 'node'),
  invalid('命令权限未知');

  const LocalShellAccess(this.label, [this.runtime]);
  final String? label;
  final String? runtime;

  static LocalShellAccess read(LocalPayload data, Object? mode) {
    final execute = data['tool'] == 'execute';
    if (execute && mode != 'shell') return invalid;
    return switch ((data['gitRead'] ?? false, data['runtime'])) {
      (false, null) => standard,
      _ when !execute => invalid,
      (true, null) => git,
      (false, 'java') => java,
      (false, 'node') => node,
      _ => invalid,
    };
  }
}

typedef LocalToolResult = ({
  String tool,
  LocalShellAccess shellAccess,
  String? commandCode,
  String? path,
  LocalToolOutcome outcome,
  String? diagnostic,
  int? durationMs,
});

extension LocalToolPermission on LocalToolResult {
  bool get gitRead => shellAccess == LocalShellAccess.git;
  String? get runtime => shellAccess.runtime;
}

LocalToolResult parseLocalStep(LocalPayload step) => (
  tool: step['tool'] as String,
  shellAccess: LocalShellAccess.standard,
  commandCode: null,
  path: step['path'] as String?,
  diagnostic: null,
  durationMs: step['durationMs'] is num
      ? (step['durationMs'] as num).toInt()
      : null,
  outcome: switch (step['status']) {
    'completed' => LocalToolOutcome.completed,
    'running' => LocalToolOutcome.running,
    'failed' => LocalToolOutcome.failed,
    _ => LocalToolOutcome.unknown,
  },
);

LocalToolResult parseLocalEffect(LocalPayload effect, String? commandMode) {
  final command = effect['tool'] == 'execute' ? effect['command'] : null;
  return (
    tool: effect['tool'] as String,
    shellAccess: LocalShellAccess.read(effect, commandMode),
    commandCode: command is LocalPayload ? command['code'] as String? : null,
    path: effect['path'] as String?,
    diagnostic: _formatCommandDiagnostic(command),
    durationMs: null,
    outcome: switch (effect['state']) {
      'awaiting_approval' => LocalToolOutcome.awaiting,
      'expired' => LocalToolOutcome.expired,
      'denied' => LocalToolOutcome.denied,
      'running' => LocalToolOutcome.running,
      'resolved' => switch (effect['status']) {
        'success' => LocalToolOutcome.success,
        'failed' => LocalToolOutcome.failed,
        _ => LocalToolOutcome.unknown,
      },
      _ => LocalToolOutcome.unknown,
    },
  );
}

String? _formatCommandDiagnostic(Object? value) {
  if (value is! LocalPayload) return null;
  final reason = switch (value['code']) {
    'workspace_changed' => '项目或文件已变化',
    'command_timeout' => '执行超时',
    'command_git_unavailable' || 'command_runtime_unavailable' =>
      LocalAgentFailure(value['code'] as String).message,
    'path_denied' => '项目路径不可用',
    _ => null,
  };
  final items = [
    if (value['exitCode'] case final int code) '退出码 $code',
    ?reason,
  ];
  return items.isEmpty ? null : items.join(' · ');
}

class LocalChildReport {
  LocalChildReport(LocalPayload data, this.operationId)
    : id = data['childId'] as String,
      taskId = data['taskId'] as String,
      ordinal = data['ordinal'] as int,
      title = data['title'] as String,
      status = data['status'] as String,
      reporting = data['reporting'] as bool,
      errorCode = data['errorCode'] as String?,
      usage = LocalTurnReport._usage(data),
      reads = (data['steps'] as List)
          .cast<LocalPayload>()
          .map(parseLocalStep)
          .toList(growable: false);

  final String id;
  final String operationId;
  final String taskId;
  final int ordinal;
  final String title;
  final String status;
  final bool reporting;
  final String? errorCode;
  final String usage;
  final List<LocalToolResult> reads;

  bool get running => !reporting && status == 'running';
  bool get active => running || reporting;
  String get label => reporting
      ? '汇报中'
      : switch (status) {
          'running' => '进行中',
          'succeeded' => '已完成',
          'cancelled' => '已停止',
          'failed' => switch (errorCode) {
            'budget_exhausted' => '本轮额度已用尽',
            'timeout' || 'model_gate_timeout' => '超时',
            'max_iterations' => '已达步骤上限',
            'empty_result' => '未返回结果',
            'model_error' => '模型请求失败',
            _ => '失败',
          },
          _ => '待核实',
        };
}

/// Parses only structured execution receipts. Assistant prose, file contents,
/// command output and approval previews cannot establish a tool result.
class LocalTurnReport {
  LocalTurnReport(LocalPayload data, {this.thinkingSummary})
    : operationId = data['operationId'] as String,
      status = data['status'] as String,
      code = data['code'] as String?,
      access = LocalAccess.values.byName(data['access'] as String),
      commandMode = data['commandMode'] as String?,
      startedAt = data['startedAt'] is num
          ? (data['startedAt'] as num).toInt()
          : null,
      finishedAt = data['finishedAt'] is num
          ? (data['finishedAt'] as num).toInt()
          : null,
      activeMillis = data['activeMillis'] is num
          ? (data['activeMillis'] as num).toInt()
          : null,
      children = (data['children'] as List)
          .cast<LocalPayload>()
          .map(
            (child) => LocalChildReport(child, data['operationId'] as String),
          )
          .toList(growable: false),
      usage = _usage(data) {
    model = [
      if (data['model'] case final value?) readLocalModel(value).modelName,
      access.label,
      if (commandMode == 'shell') '隔离 Shell（/bin/sh）',
    ].join(' · ');

    // Preserve exact chronological order for the inline timeline while keeping
    // distinct-outcome aggregation in `reads` for the history summary sheet.
    for (final step in (data['steps'] as List).cast<LocalPayload>()) {
      final result = parseLocalStep(step);
      orderedSteps.add(result);
      final aggregateKey = (
        tool: result.tool,
        shellAccess: result.shellAccess,
        commandCode: result.commandCode,
        path: result.path,
        outcome: result.outcome,
        diagnostic: result.diagnostic,
        durationMs: null,
      );
      reads[aggregateKey] = (reads[aggregateKey] ?? 0) + 1;
    }
    for (final effect in (data['effects'] as List).cast<LocalPayload>()) {
      effects.add(parseLocalEffect(effect, commandMode));
    }
  }

  final String operationId;
  final String status;
  final String? code;
  final LocalAccess access;
  final String? commandMode;
  final int? startedAt;
  final int? finishedAt;
  final int? activeMillis;
  final String? thinkingSummary;
  final String usage;
  late final String model;
  final List<LocalChildReport> children;
  void updateChild(LocalChildReport child) {
    final index = children.indexWhere((item) => item.id == child.id);
    if (index >= 0 && children[index].active) children[index] = child;
  }

  final orderedSteps = <LocalToolResult>[];
  final reads = <LocalToolResult, int>{};
  final effects = <LocalToolResult>[];

  List<LocalToolResult> get completedCompactions => orderedSteps
      .where(
        (step) =>
            step.tool == 'context_compaction' &&
            step.outcome == LocalToolOutcome.completed,
      )
      .toList(growable: false);

  int get totalStepCount => orderedSteps.length + effects.length;

  bool get unusedWriteScope =>
      status == 'completed' &&
      effects.isEmpty &&
      children.isEmpty &&
      (access == LocalAccess.edit || access == LocalAccess.execute);

  bool get hasTimeline =>
      totalStepCount > 0 ||
      children.isNotEmpty ||
      (thinkingSummary?.trim().isNotEmpty ?? false) ||
      activeMillis != null ||
      unusedWriteScope ||
      status != 'completed';

  static String _usage(LocalPayload data) {
    final details = <String>[];
    if (data case {'requests': final int requests, 'settled': final int settled}
        when requests > 0) {
      details.add('模型请求已结算 $settled/$requests 次');
    }
    if (data['usage'] case {
      'inputTokens': final int input,
      'outputTokens': final int output,
      'cachedTokens': final int cached,
    }) {
      details.add('输入 ${daFormatCompactTokens(input)}');
      details.add('输出 ${daFormatCompactTokens(output)}');
      if (cached > 0) details.add('命中缓存 ${daFormatCompactTokens(cached)}');
    }
    return details.join(' · ');
  }

  bool get checkShellFiles =>
      commandMode == 'shell' &&
      effects.any((result) {
        if (result.tool != 'execute' || result.gitRead) return false;
        if (result.outcome == LocalToolOutcome.unknown) return true;
        // Runtime discovery fails before the Shell process starts.
        if (result.runtime != null &&
            result.commandCode == 'command_runtime_unavailable') {
          return false;
        }
        return result.outcome == LocalToolOutcome.failed;
      });

  bool get needsReview =>
      children.any((child) => child.status == 'failed') ||
      effects.any(
        (result) =>
            result.outcome == LocalToolOutcome.failed ||
            result.outcome == LocalToolOutcome.unknown,
      );

  /// Structured receipt for actual side effects or delegated sub-tasks.
  String? get receiptSummary {
    if (status == 'running' || status == 'awaiting_approval') return null;
    final groups = <String, Map<String, int>>{};
    var hasWithheld = false;
    for (final action in effects) {
      if (action.outcome == LocalToolOutcome.awaiting) return '本轮操作结果待核实';
      final withheld =
          action.outcome == LocalToolOutcome.denied ||
          action.outcome == LocalToolOutcome.expired;
      if (withheld) {
        if (!action.gitRead &&
            action.runtime == null &&
            action.tool != 'mcp_discover' &&
            action.tool != 'mcp_call') {
          continue;
        }
        hasWithheld = true;
      }
      final result = switch (action.outcome) {
        LocalToolOutcome.denied ||
        LocalToolOutcome.expired => action.tool == 'execute' ? '未执行' : '未发送',
        LocalToolOutcome.success => '成功',
        LocalToolOutcome.failed => '失败',
        _ => '待核实',
      };
      final kind = switch (action.tool) {
        'execute' => action.shellAccess.label ?? 'Shell 命令',
        'memory' => '本机记忆',
        'mcp_discover' => '外部目录',
        'mcp_call' => '外部查询',
        'write_file' || 'edit_file' => '文件操作',
        _ => '其他操作',
      };
      final counts = groups.putIfAbsent(kind, () => {});
      counts[result] = (counts[result] ?? 0) + 1;
    }
    final succeeded = children
        .where((child) => child.status == 'succeeded')
        .length;
    final delegated = children.isEmpty
        ? null
        : children.any((child) => child.running)
        ? '后台子任务运行中 · 已完成 $succeeded/${children.length} 项'
        : children.any((child) => child.reporting)
        ? '后台子任务汇报中 · 已完成 $succeeded/${children.length} 项'
        : '子任务完成 $succeeded/${children.length} 项';
    if (groups.isNotEmpty) {
      final labels = <String>[];
      for (final group in groups.entries) {
        final counts = group.value.entries.map(
          (entry) => '${entry.value} 次${entry.key}',
        );
        labels.add('${group.key} ${counts.join('、')}');
      }
      if (checkShellFiles) labels.add('请核对项目文件');
      if (delegated != null) labels.add(delegated);
      if (!hasWithheld) labels.insert(0, '已批准');
      return labels.join(' · ');
    }
    return delegated;
  }

  /// A successful discovery only confirms catalog access. Denied and expired
  /// approvals never send the query, while interrupted calls stay unverified.
  String? get summary {
    if (receiptSummary case final receipt?) return receipt;
    if (!unusedWriteScope) return null;
    return '本轮未执行文件修改或命令';
  }
}

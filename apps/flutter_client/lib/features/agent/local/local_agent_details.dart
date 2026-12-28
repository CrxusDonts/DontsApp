// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../ui/core/ui_core.dart';
import '../agent_execution_tool_meta.dart';
import '../agent_task_execution_status.dart';
import '../agent_ui_kit.dart';
import 'local_agent_controller.dart';
import 'local_agent_process.dart';
import 'local_agent_report.dart';

/// Local data and tool settings must disappear with their account, even
/// if an overlay is still above the workspace when authentication expires.
Future<T?> whileLocalAgentOpen<T>(
  LocalAgentController controller,
  Future<T?> Function(ValueChanged<BuildContext> track) show,
) async {
  if (controller.closed) return null;
  ModalRoute<dynamic>? route;
  void closeOnLogout() {
    final shown = route;
    if (controller.closed && shown != null && shown.isActive) {
      shown.navigator?.removeRoute(shown);
    }
  }

  controller.addListener(closeOnLogout);
  try {
    return await show((context) {
      route = ModalRoute.of(context);
      if (controller.closed) {
        WidgetsBinding.instance.addPostFrameCallback((_) => closeOnLogout());
      }
    });
  } finally {
    controller.removeListener(closeOnLogout);
  }
}

Future<void> showLocalAgentSheet(
  BuildContext context,
  LocalAgentController controller, {
  required String title,
  required Widget child,
}) => whileLocalAgentOpen<void>(
  controller,
  (track) => showAgentAdaptiveSheet<void>(
    context: context,
    title: title,
    scrollable: true,
    builder: (sheet) {
      track(sheet);
      return controller.closed ? const SizedBox.shrink() : child;
    },
  ),
);

/// A quiet independent receipt pill below the relevant answer when actual
/// side effects or delegated sub-tasks occurred. Its text always comes from
/// the desktop execution record, never from the answer itself.
class LocalExecutionNote extends StatelessWidget {
  const LocalExecutionNote({
    super.key,
    required this.controller,
    required this.report,
  });

  final LocalAgentController controller;
  final LocalTurnReport report;

  @override
  Widget build(BuildContext context) {
    final summary = report.receiptSummary;
    if (summary == null) return const SizedBox.shrink();
    final da = context.da;
    final warning = report.needsReview;
    final color = warning ? da.warning : da.fgMuted;
    final bg = warning ? da.warningTint : da.subtle.withValues(alpha: 0.72);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        liveRegion: true,
        button: controller.available,
        label: summary,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            key: ValueKey('local-receipt-${report.operationId}'),
            borderRadius: BorderRadius.circular(999),
            onTap: controller.available
                ? () {
                    if (controller.current.latest == report) {
                      showLocalExecutionHistory(context, controller);
                    }
                  }
                : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: warning
                      ? da.warning.withValues(alpha: 0.35)
                      : da.hairline,
                  width: 0.5,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    warning ? LucideIcons.circleAlert : LucideIcons.history,
                    size: 12.5,
                    color: color,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      summary,
                      style: da.uiTextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: color,
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(LucideIcons.chevronRight, size: 12.5, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showLocalExecutionHistory(
  BuildContext context,
  LocalAgentController vm,
) => showLocalAgentSheet(
  context,
  vm,
  title: '本机执行记录',
  child: _History(controller: vm),
);

class _History extends StatefulWidget {
  const _History({required this.controller});
  final LocalAgentController controller;

  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  final _turns = <LocalTurnReport>[];
  String? _before;
  bool _loading = true;
  String? _failure;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failure = null;
    });
    try {
      final page = await widget.controller.executionHistory(
        beforeOperationId: _before,
      );
      if (!mounted) return;
      _turns.addAll(page.turns.reversed);
      _before = page.beforeOperationId;
    } catch (error) {
      _failure = error is LocalAgentFailure ? error.message : '无法读取执行记录。';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loading && _failure == null && _turns.isEmpty && _before == null) {
      return const DaEmptyState(title: '暂无已结束的任务');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < _turns.length; i++) ...[
          if (i > 0) Divider(color: context.da.hairline),
          _TurnDetails(
            turn: _turns[i],
            number: _before == null ? _turns.length - i : null,
          ),
        ],
        if (_failure case final failure?) DaBanner(message: failure),
        if (_loading)
          const Center(child: DaSpinner())
        else if (_before != null || _failure != null)
          TextButton(
            onPressed: _load,
            child: Text(_failure == null ? '查看更早的执行记录' : '重试'),
          ),
      ],
    );
  }
}

class _TurnDetails extends StatelessWidget {
  const _TurnDetails({required this.turn, required this.number});
  final LocalTurnReport turn;
  final int? number;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final status = switch (turn.status) {
      'cancelled' => '已停止',
      'awaiting_approval' => '待确认',
      _ => agentExecutionStatusLabel(turn.status),
    };
    final duration = formatAgentTaskExecutionDuration(turn.activeMillis);
    final heading = [
      if (number != null) '第 $number 轮',
      status,
      ?duration,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            heading,
            style: da.uiTextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
          if (turn.model.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                turn.model,
                style: da.uiTextStyle(fontSize: 12.5, color: da.fgMuted),
              ),
            ),
          if (turn.code case final code?)
            Text(
              LocalAgentFailure(code).message,
              style: da.uiTextStyle(fontSize: 13, color: da.fgMuted),
            ),
          for (final read in turn.reads.entries)
            _Step(result: read.key, count: read.value),
          for (final effect in turn.effects) _Step(result: effect),
          if (turn.checkShellFiles)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Shell 命令可能已改动项目文件。退出码非零、停止或超时都不会回滚，请先核对文件再重试。',
                style: da.uiTextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: da.accentFg,
                ),
              ),
            ),
          if (turn.children.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '只读子任务 · 用量已计入本轮合计',
              style: da.uiTextStyle(fontWeight: FontWeight.w500, fontSize: 13),
            ),
            for (final child in turn.children)
              Padding(
                padding: const EdgeInsets.only(left: 10, top: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${child.ordinal}. ${child.title} · ${child.label}'),
                    for (final step in child.reads) _Step(result: step),
                    if (child.usage.isNotEmpty)
                      Text(
                        child.usage,
                        style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
                      ),
                  ],
                ),
              ),
          ],
          if (turn.usage.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                turn.usage,
                style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
              ),
            ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.result, this.count = 1});
  final LocalToolResult result;
  final int count;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final icon = switch (result.tool) {
      'execute' when result.gitRead => LucideIcons.gitBranch,
      'execute' => LucideIcons.terminal,
      'mcp_discover' || 'mcp_call' => LucideIcons.plug,
      'memory' => LucideIcons.brain,
      'list_files' => LucideIcons.folderOpen,
      'search_files' => LucideIcons.search,
      _ => agentExecutionToolIcon({'name': result.tool}),
    };
    final label = [
      result.shellAccess.label ?? localToolLabel(result.tool),
      if (result.path case final path? when path.isNotEmpty && path != '.')
        path,
      if (count > 1) '$count 次',
      ?result.diagnostic,
    ].join(' · ');
    final review =
        result.outcome == LocalToolOutcome.failed ||
        result.outcome == LocalToolOutcome.unknown;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(label, style: da.uiTextStyle(fontSize: 13)),
          ),
          const SizedBox(width: 8),
          Text(
            result.outcome.label,
            style: da.uiTextStyle(
              fontSize: 13,
              color: review ? da.accentFg : da.ink2,
            ),
          ),
        ],
      ),
    );
  }
}

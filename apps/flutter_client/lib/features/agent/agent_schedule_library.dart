import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../app/workspace_shell.dart';
import '../../data/api_client.dart';
import '../../platform/window_chrome.dart';
import '../../ui/core/ui_core.dart';
import 'agent_soft_theme.dart';
import 'agent_location.dart';
import 'agent_conversation_schedules.dart';
import 'agent_protocol.dart';
import 'agent_schedule_switch.dart';
import 'agent_schedule_time.dart';

class AgentScheduleLibrary extends StatefulWidget {
  const AgentScheduleLibrary({
    super.key,
    required this.api,
    required this.location,
    required this.reloadToken,
    required this.onNavigate,
  });
  final ApiClient api;
  final AgentLocation location;
  final int reloadToken;
  final ValueChanged<AgentLocation> onNavigate;
  @override
  State<AgentScheduleLibrary> createState() => _AgentScheduleLibraryState();
}

typedef _ScheduleLocationCache = ({
  List<Map<String, dynamic>> rows,
  int page,
  int total,
});

class _AgentScheduleLibraryState extends State<AgentScheduleLibrary>
    with WidgetsBindingObserver {
  static const pageSize = 20;
  static const _maxCachedLocations = 8;
  final Map<AgentLocation, _ScheduleLocationCache> _cache =
      <AgentLocation, _ScheduleLocationCache>{};
  int page = 1, total = 0, request = 0;
  List<Map<String, dynamic>> rows = [];
  bool loading = false;
  bool backgroundRefresh = false;
  final _changing = <String>{};
  String? error;
  Timer? timer;
  AgentLocation _lastRunsLocation = agentLocation(AgentView.runs);
  bool get runs => widget.location.view == AgentView.runs;

  void _rememberLocation(
    AgentLocation location, {
    required List<Map<String, dynamic>> rows,
    required int page,
    required int total,
  }) {
    _cache.remove(location);
    _cache[location] = (rows: rows, page: page, total: total);
    while (_cache.length > _maxCachedLocations) {
      _cache.remove(_cache.keys.first);
    }
  }

  @override
  void initState() {
    super.initState();
    if (runs) _lastRunsLocation = widget.location;
    WidgetsBinding.instance.addObserver(this);
    _load();
    timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          !loading) {
        _load(background: true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load(background: true);
  }

  @override
  void didUpdateWidget(AgentScheduleLibrary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.api != oldWidget.api) {
      _cache.clear();
      _changing.clear();
      _lastRunsLocation = runs
          ? widget.location
          : agentLocation(AgentView.runs);
      rows = [];
      page = 1;
      total = 0;
      _load();
    } else if (widget.location != oldWidget.location) {
      if (runs) _lastRunsLocation = widget.location;
      final cached = _cache.remove(widget.location);
      if (cached != null) {
        _cache[widget.location] = cached;
        page = cached.page;
        rows = cached.rows;
        total = cached.total;
        error = null;
        _load(background: true);
      } else {
        page = 1;
        rows = [];
        total = 0;
        error = null;
        _load();
      }
    } else if (oldWidget.reloadToken != widget.reloadToken) {
      _load(background: rows.isNotEmpty);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load({int? targetPage, bool background = false}) async {
    final targetLocation = widget.location;
    final id = ++request, desired = targetPage ?? page;
    setState(() {
      loading = true;
      backgroundRefresh = background;
      error = null;
    });
    try {
      final result = agentMap(
        await widget.api.get(
          '/api/v1/agent/schedules${targetLocation.view == AgentView.runs ? '/runs' : ''}',
          query: {
            'page': desired,
            'pageSize': pageSize,
            'scheduleId': ?targetLocation.schedule,
          },
        ),
      );
      if (!mounted || request != id || widget.location != targetLocation) {
        return;
      }
      final count = result['total'] as int;
      final last = (count / pageSize).ceil();
      if (desired > 1 && desired > last) {
        await _load(targetPage: last < 1 ? 1 : last, background: background);
        return;
      }
      final nextRows = agentList(result['items']);
      _rememberLocation(
        targetLocation,
        rows: nextRows,
        page: desired,
        total: count,
      );
      setState(() {
        rows = nextRows;
        total = count;
        page = desired;
      });
    } catch (_) {
      if (mounted && request == id) setState(() => error = '读取定时任务失败，请重试。');
    } finally {
      if (mounted && request == id) setState(() => loading = false);
    }
  }

  Future<void> _toggle(Map<String, dynamic> row) async {
    final id = row['id'] as String;
    final api = widget.api;
    if (runs || !_changing.add(id)) return;
    setState(() {});
    try {
      final updated = await changeAgentSchedule(
        api: api,
        path: agentSchedulesPath(row['conversationId'] as String),
        id: id,
        version: row['version'] as int,
        action: row['status'] == 'active' ? 'pause' : 'resume',
      );
      if (!mounted || api != widget.api) return;
      // 更新原始目录缓存，避免慢回执覆盖已切换的记录页或较新的版本。
      final plans = _cache[agentLocation(AgentView.schedules)]?.rows;
      if (plans == null) return;
      final index = plans.indexWhere((plan) => plan['id'] == id);
      if (index >= 0 &&
          (plans[index]['version'] as int) <= (updated['version'] as int)) {
        plans[index] = {...plans[index], 'pauseReason': null, ...updated};
      }
    } catch (failure) {
      if (!mounted || api != widget.api) return;
      showKbToast(
        context,
        failure is ApiException && failure.statusCode == 409
            ? '计划已更新，请核对最新状态。'
            : '未能更新定时任务，请核对状态后重试。',
        tone: KbStatusTone.danger,
      );
    } finally {
      if (mounted && widget.api == api) {
        setState(() => _changing.remove(id));
        if (runs) {
          _cache.remove(agentLocation(AgentView.schedules));
        } else if (!loading || backgroundRefresh) {
          await _load(background: true);
        }
      }
    }
  }

  String _date(Object? raw) {
    final time = DateTime.tryParse('$raw');
    return time == null ? '—' : localScheduleInstant(time);
  }

  String _runStatus(Object? value) => switch (value) {
    'completed' => '已完成',
    'running' => '运行中',
    'queued' => '排队中',
    'cancelled' => '已取消',
    'failed' => '失败',
    'blocked' => '受阻',
    'waiting_confirmation' => '等待确认',
    'stopping' => '正在停止',
    _ => '${value ?? '—'}',
  };

  void _open(Map<String, dynamic> row, String field) {
    if (row['conversationId'] case final String conversation) {
      widget.onNavigate(
        agentLocation(
          AgentView.conversation,
          conversation: conversation,
          task: row[field] as String?,
        ),
      );
    }
  }

  Widget _buildTabPane(
    BuildContext context, {
    required bool forRuns,
    required bool compact,
  }) {
    final kb = context.kb;
    final active = runs == forRuns;
    final targetLocation = forRuns
        ? (active ? widget.location : _lastRunsLocation)
        : agentLocation(AgentView.schedules);
    final cached = _cache[targetLocation];
    final tabRows = active
        ? rows
        : (cached?.rows ?? const <Map<String, dynamic>>[]);
    final tabLoading = active && loading;
    final tabError = active ? error : null;

    return ExcludeFocus(
      excluding: !active,
      child: tabRows.isEmpty
          ? Center(
              child: tabLoading
                  ? KbSpinner(
                      size: 24,
                      label: forRuns ? '正在读取运行记录' : '正在读取定时计划',
                    )
                  : Text(
                      tabError != null
                          ? ''
                          : forRuns
                          ? '暂无运行记录'
                          : '暂无定时计划',
                    ),
            )
          : ListView.separated(
              key: PageStorageKey(targetLocation),
              padding: EdgeInsets.fromLTRB(16, 14, 16, compact ? 108 : 20),
              itemCount: tabRows.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final row = tabRows[index];
                final cron = row['cron'] as String?;
                final occurrence = row['type'] == 'cron' && cron != null
                    ? ScheduleCron.parse(cron).describe(cron)
                    : '单次执行';
                return AgentSoftPanel(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            forRuns
                                ? LucideIcons.history
                                : LucideIcons.calendarClock,
                            size: 16,
                            color: kb.ink2,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${row['instruction']}',
                              style: kb.uiTextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (!forRuns) ...[
                            const SizedBox(width: 8),
                            AgentScheduleSwitch(
                              row: row,
                              busy: _changing.contains(row['id']),
                              onToggle:
                                  active && (!loading || backgroundRefresh)
                                  ? () => _toggle(row)
                                  : null,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${forRuns ? _runStatus(row['status']) : agentScheduleStatusLabel(row['status'] as String)} · ${forRuns ? _date(row['scheduledFor']) : '$occurrence · ${row['timeZone']}'}',
                        style: kb.tabularTextStyle(
                          fontSize: 12.5,
                          color: kb.ink2,
                        ),
                      ),
                      if (!forRuns && row['pauseReason'] == 'conversation_full')
                        Text(
                          '会话已满，请到新会话安排。',
                          style: kb.uiTextStyle(
                            fontSize: 12,
                            color: kb.warning,
                          ),
                        ),
                      if (!forRuns &&
                          row['status'] == 'active' &&
                          row['nextRunAt'] != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '下次运行 ${_date(row['nextRunAt'])}',
                            style: kb.tabularTextStyle(
                              fontSize: 12.5,
                              color: kb.ink2,
                            ),
                          ),
                        ),
                      if (forRuns && row['resultSummary'] is String)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            row['resultSummary'] as String,
                            style: kb.uiTextStyle(
                              fontSize: 13.5,
                              color: kb.ink,
                            ),
                          ),
                        ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 4,
                        children: [
                          TextButton.icon(
                            icon: Icon(
                              LucideIcons.messagesSquare,
                              size: 14,
                              color: kb.ink2,
                            ),
                            onPressed: () => _open(row, 'createdByTaskId'),
                            label: Text('${row['conversationTitle'] ?? '原对话'}'),
                          ),
                          if (forRuns)
                            TextButton(
                              onPressed: () => _open(row, 'taskId'),
                              child: const Text('查看本次任务'),
                            )
                          else
                            TextButton(
                              onPressed: () => widget.onNavigate(
                                agentLocation(
                                  AgentView.runs,
                                  schedule: row['id'] as String,
                                ),
                              ),
                              child: const Text('查看运行记录'),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kb = context.kb;
    final sidebarCollapsed = WorkspaceSidebarChromeScope.isCollapsedOf(context);
    final drawer = WorkspaceMobileDrawerScope.maybeOf(context);
    final compact = drawer?.isCompact == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compact || sidebarCollapsed)
          WindowDragArea(
            child: Container(
              height: kMacTitlebarHeight + 4,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  const WorkspaceMobileDrawerButton(),
                  if (sidebarCollapsed) ...const [
                    MacTrafficLightSpacer(),
                    SizedBox(width: 48),
                  ],
                  if (compact)
                    AgentSoftIconButton(
                      tooltip: '返回 Agent',
                      icon: LucideIcons.arrowLeft,
                      size: 38,
                      iconSize: 17,
                      onPressed: () =>
                          widget.onNavigate(agentLocation(AgentView.home)),
                    ),
                  const SizedBox(width: 8),
                  Text(
                    '定时任务',
                    style: kb.uiTextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: kb.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 768),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 16, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '定时任务',
                            style: kb.uiTextStyle(
                              fontSize: compact ? 34 : 28,
                              fontWeight: FontWeight.w500,
                              height: 1.18,
                              color: kb.ink,
                            ),
                          ),
                        ),
                        if (loading && !backgroundRefresh && rows.isNotEmpty)
                          const KbSpinner(label: '正在刷新定时任务')
                        else
                          AgentSoftIconButton(
                            tooltip: '刷新定时任务',
                            icon: LucideIcons.refreshCw,
                            size: 38,
                            onPressed: loading ? null : _load,
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        KbSegmentedControl<bool>(
                          value: runs,
                          expand: compact,
                          options: const [
                            KbSegmentedOption(
                              value: false,
                              label: '所有计划',
                              icon: LucideIcons.calendarClock,
                            ),
                            KbSegmentedOption(
                              value: true,
                              label: '运行记录',
                              icon: LucideIcons.history,
                            ),
                          ],
                          onChanged: (next) => widget.onNavigate(
                            agentLocation(
                              next ? AgentView.runs : AgentView.schedules,
                            ),
                          ),
                        ),
                        if (widget.location.schedule != null)
                          InputChip(
                            label: const Text('所选计划'),
                            deleteButtonTooltipMessage: '移除计划筛选',
                            onDeleted: () => widget.onNavigate(
                              agentLocation(AgentView.runs),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (error != null)
                    TextButton(onPressed: _load, child: Text(error!)),
                  Expanded(
                    child: KbAnimatedIndexedStack(
                      index: runs ? 1 : 0,
                      children: <Widget>[
                        _buildTabPane(
                          context,
                          forRuns: false,
                          compact: compact,
                        ),
                        _buildTabPane(context, forRuns: true, compact: compact),
                      ],
                    ),
                  ),
                  if (total > pageSize)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            tooltip: '上一页',
                            onPressed: page > 1 && !loading
                                ? () => _load(targetPage: page - 1)
                                : null,
                            icon: const Icon(LucideIcons.chevronLeft),
                          ),
                          Text(
                            '$page / ${(total / pageSize).ceil()}',
                            style: kb.tabularTextStyle(
                              fontSize: 13,
                              color: kb.ink2,
                            ),
                          ),
                          IconButton(
                            tooltip: '下一页',
                            onPressed: page * pageSize < total && !loading
                                ? () => _load(targetPage: page + 1)
                                : null,
                            icon: const Icon(LucideIcons.chevronRight),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

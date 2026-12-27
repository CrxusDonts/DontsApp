import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../ui/core/ui_core.dart';
import 'agent_controller.dart';
import 'agent_mcp_connection_form.dart';
import 'agent_protocol.dart';
import 'agent_soft_theme.dart';

class AgentMcpAccessCard extends StatefulWidget {
  const AgentMcpAccessCard({
    super.key,
    required this.controller,
    required this.proposal,
    this.initialDetail,
  });

  final AgentController controller;
  final Map<String, dynamic> proposal;
  final Map<String, dynamic>? initialDetail;

  @override
  State<AgentMcpAccessCard> createState() => _AgentMcpAccessCardState();
}

class _AgentMcpAccessCardState extends State<AgentMcpAccessCard> {
  final _resource = TextEditingController();
  List<Map<String, dynamic>> _connections = [];
  Map<String, dynamic> _detail = {};
  String? _selected, _error;
  bool _busy = true;
  late final bool Function() _session;

  Map<String, dynamic> get _proposal => _detail['proposal'] is Map
      ? agentMap(_detail['proposal'])
      : widget.proposal;
  Map<String, dynamic> get _request => agentMap(_detail['mcpAccess']);
  String get _id => widget.proposal['id'] as String;
  bool get _github => _request['service'] == 'github';
  bool get _unknown => widget.controller.hasPendingDecision(_id);

  @override
  void initState() {
    super.initState();
    _session = widget.controller.api.sessionGuard();
    unawaited(_load(widget.initialDetail));
  }

  @override
  void didUpdateWidget(covariant AgentMcpAccessCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.proposal['status'] != oldWidget.proposal['status'] ||
        widget.proposal['digest'] != oldWidget.proposal['digest']) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _resource.dispose();
    super.dispose();
  }

  Future<void> _load([Map<String, dynamic>? initial]) async {
    try {
      final detail = initial ?? await widget.controller.proposal(_id);
      if (!mounted || !_session()) return;
      final proposal = agentMap(detail['proposal']);
      if (proposal['id'] != _id || proposal['kind'] != 'mcp_access') {
        throw StateError('授权申请已变更。');
      }
      setState(() => _detail = detail);
      if (proposal['status'] != 'pending') return;
      final suggestion = _request['suggestedResource'];
      if (_resource.text.isEmpty &&
          suggestion is String &&
          suggestion != 'connection') {
        _resource.text = suggestion;
      }
      await _refreshConnections();
    } catch (_) {
      if (mounted && _session()) setState(() => _error = '无法读取授权申请，请重新读取。');
    } finally {
      if (mounted && _session()) setState(() => _busy = false);
    }
  }

  Future<void> _refreshConnections([String? preferred]) async {
    final rows =
        agentList(await widget.controller.api.get(agentMcpConnectionsPath))
            .where(
              (row) =>
                  row['revokedAt'] == null &&
                  (!_github || row['profile'] == 'github'),
            )
            .toList();
    if (!mounted || !_session()) return;
    setState(() {
      _connections = rows;
      final id = preferred ?? _selected;
      _selected = rows.any((row) => row['id'] == id)
          ? id
          : (rows.where(agentMcpConnectionReady).firstOrNull?['id'] ??
                    rows.firstOrNull?['id'])
                as String?;
    });
  }

  Future<void> _connect([Map<String, dynamic>? existing]) async {
    if (_busy || !_session()) return;
    setState(() => _busy = true);
    try {
      final ready = await showAgentMcpConnectionForm(
        context,
        widget.controller.api,
        service: _github ? 'github' : null,
        existing: existing,
      );
      if (!mounted || !_session()) return;
      await _refreshConnections(ready?['id'] as String?);
    } catch (_) {
      if (mounted && _session()) setState(() => _error = '无法读取连接，请重试。');
    } finally {
      if (mounted && _session()) setState(() => _busy = false);
    }
  }

  Future<void> _decide(String action, {String? resource}) async {
    if (_busy || !_session()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (action == 'check') {
        await widget.controller.checkDecision(_proposal);
      } else if (action == 'retry') {
        await widget.controller.retryDecision(_proposal);
      } else {
        await widget.controller.decide(
          _proposal,
          action,
          connectionId: action == 'authorize-mcp' ? _selected : null,
          resource: resource,
        );
      }
      if (!mounted || !_session()) return;
      if (_unknown) setState(() => _error = '结果尚未确认，请检查或重试原决定。');
      await _load();
    } catch (_) {
      if (mounted && _session()) setState(() => _error = '无法核实授权决定。');
    } finally {
      if (mounted && _session()) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _proposal['status'];
    final pending = state == 'pending';
    final connection = _connections
        .where((row) => row['id'] == _selected)
        .firstOrNull;
    final ready = connection != null && agentMcpConnectionReady(connection);
    final repository = connection?['profile'] == 'github';
    final validRepository =
        RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9-]{0,38}/[a-zA-Z0-9_.-]{1,100}$')
            .hasMatch(_resource.text.trim()) &&
        !_resource.text.trim().endsWith('/.') &&
        !_resource.text.trim().endsWith('/..');
    final canApprove =
        _request.isNotEmpty && ready && (!repository || validRepository);
    final da = context.da;
    final approved = state == 'applied';
    return AgentSoftPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 12,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: approved ? da.successTint : da.well,
                  borderRadius: da.borderRadiusRibbon,
                ),
                child: Icon(
                  approved ? LucideIcons.check : LucideIcons.shieldCheck,
                  size: 17,
                  color: approved ? da.success : da.ink2,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      '批准连接访问',
                      style: da.uiTextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (_request['reason'] case final String reason)
                      Text(
                        reason,
                        style: da.uiTextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: da.ink2,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (!pending)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                switch (state) {
                  'applied' => '已授权，原任务继续执行。',
                  'rejected' => '已拒绝，原任务继续执行。',
                  'unknown' => '授权结果尚未确认，请检查原决定。',
                  _ => '此授权申请已失效。',
                },
                style: da.uiTextStyle(
                  fontSize: 13,
                  color: approved ? da.success : da.ink2,
                ),
              ),
            ),
          if (pending && _request.isNotEmpty) ...[
            if (_connections.isNotEmpty) ...[
              const SizedBox(height: 10),
              DaSelect<String>(
                key: ValueKey(_selected),
                label: '服务连接',
                value: _selected,
                enabled: !_busy && !_unknown,
                options: <DaSelectOption<String>>[
                  for (final row in _connections)
                    DaSelectOption<String>(
                      value: row['id'] as String,
                      label: '${row['name']}',
                    ),
                ],
                onChanged: _busy || _unknown
                    ? null
                    : (id) => setState(() => _selected = id),
              ),
              const SizedBox(height: 10),
            ],
            if (connection == null || !ready) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [
                  if (connection != null)
                    daButton(
                      variant: ShadButtonVariant.outline,
                      size: ShadButtonSize.sm,
                      onPressed: _busy || _unknown
                          ? null
                          : () => _connect(connection),
                      child: const Text('继续连接'),
                    ),
                  daButton(
                    variant: ShadButtonVariant.outline,
                    size: ShadButtonSize.sm,
                    onPressed: _busy || _unknown ? null : () => _connect(),
                    child: const Text('添加连接'),
                  ),
                ],
              ),
            ],
            if (ready) ...[
              if (repository)
                DaLabeledField(
                  label: '仓库 owner/repo',
                  child: TextField(
                    style: Theme.of(context).textTheme.bodyMedium,
                    controller: _resource,
                    enabled: !_busy && !_unknown,
                    onChanged: (_) => setState(() {}),
                  ),
                )
              else
                const Text('授权范围：整个连接'),
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: da.well,
                  borderRadius: da.borderRadiusRibbon,
                ),
                child: Row(
                  spacing: 10,
                  children: [
                    Icon(LucideIcons.lockKeyhole, size: 15, color: da.ink2),
                    Expanded(
                      child: Text(
                        '授权持续有效，可在「连接与授权」中撤销。默认模式下，外部写入仍需单独确认。自动执行模式可直接执行授权范围内的写入。',
                        style: da.uiTextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: da.ink2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 6,
              runSpacing: 4,
              children: [
                if (!_unknown) ...[
                  daButton(
                    variant: ShadButtonVariant.ghost,
                    size: ShadButtonSize.sm,
                    onPressed: _busy ? null : () => _decide('reject'),
                    child: const Text('拒绝'),
                  ),
                  daButton(
                    size: ShadButtonSize.sm,
                    onPressed: _busy || !canApprove
                        ? null
                        : () => _decide(
                            'authorize-mcp',
                            resource: repository
                                ? _resource.text.trim()
                                : 'connection',
                          ),
                    child: const Text('授权并继续'),
                  ),
                ] else ...[
                  daButton(
                    variant: ShadButtonVariant.outline,
                    size: ShadButtonSize.sm,
                    onPressed: _busy ? null : () => _decide('check'),
                    child: const Text('检查结果'),
                  ),
                  daButton(
                    variant: ShadButtonVariant.outline,
                    size: ShadButtonSize.sm,
                    onPressed: _busy ? null : () => _decide('retry'),
                    child: const Text('重试原决定'),
                  ),
                ],
              ],
            ),
          ],
          if (_busy) const DaLoadingStatus('正在读取授权状态…'),
          if (_error case final String error) ...[
            Text(error, style: TextStyle(color: context.da.danger)),
            if (!_busy && _request.isEmpty)
              ShadButton.ghost(
                onPressed: () => _load(),
                child: const Text('重新读取'),
              ),
          ],
        ],
      ),
    );
  }
}

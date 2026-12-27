// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../ui/core/ui_core.dart';
import '../agent_ui_kit.dart';
import 'local_agent_controller.dart';
import 'local_agent_details.dart';
import 'local_agent_process.dart';

Future<void> showLocalMemory(BuildContext context, LocalAgentController vm) =>
    showLocalAgentSheet(
      context,
      vm,
      title: '本机记忆',
      child: LocalMemoryPanel(controller: vm),
    );

/// Only the local account management channel sees the full list. Model tools
/// are bound to a single project and cannot toggle or clear this setting.
class LocalMemoryPanel extends StatefulWidget {
  const LocalMemoryPanel({super.key, required this.controller});
  final LocalAgentController controller;

  @override
  State<LocalMemoryPanel> createState() => _LocalMemoryPanelState();
}

class _LocalMemoryPanelState extends State<LocalMemoryPanel> {
  final _text = TextEditingController();
  LocalPayload? _snapshot;
  LocalPayload? _selected;
  String? _operation;
  String? _error;
  bool _busy = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _refresh() => _request({'action': 'list'});

  Future<void> _request(LocalPayload params) async {
    if (_busy || widget.controller.closed) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.controller.manageMemory(params);
      if (!mounted || widget.controller.closed) return;
      setState(() {
        _snapshot = result;
        _operation = null;
        _selected = null;
        _text.clear();
      });
    } on LocalAgentFailure catch (failure) {
      if (mounted) {
        setState(() {
          _error = switch (failure.code) {
            'operation_conflict' => '记忆已变化。请刷新列表，再核对要修改的内容。',
            'invalid_request' => '请检查正文是否为空、重复或包含凭据。',
            _ => failure.message,
          };
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _begin(String? action, [LocalPayload? item]) {
    setState(() {
      _operation = action;
      _selected = item;
      _error = null;
      _text.text = item?['content'] as String? ?? '';
    });
  }

  Widget _confirmation(BuildContext context, String action) {
    final entry = _selected;
    final edit = action == 'correct';
    final all = action == 'clear';
    final da = context.da;
    return AgentSoftPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (edit)
            DaLabeledField(
              label: '记忆正文',
              child: TextField(
                style: Theme.of(context).textTheme.bodyMedium,
                key: const ValueKey('local-memory-content'),
                controller: _text,
                maxLength: 1000,
                minLines: 2,
                maxLines: 5,
                enabled: !_busy,
                decoration: da.textAreaDecoration,
              ),
            )
          else
            Text(
              all ? '清空这个账号在本机所有项目和未选项目的记忆？无法撤销。已有对话会保留。' : '遗忘这条偏好？已有对话会保留。',
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            alignment: WrapAlignment.end,
            children: [
              TextButton(
                onPressed: _busy ? null : () => _begin(null),
                child: const Text('取消'),
              ),
              FilledButton(
                key: const ValueKey('local-memory-confirm'),
                onPressed: _busy
                    ? null
                    : () => _request({
                        'action': action,
                        if (entry != null) 'id': entry['id'],
                        'revision': (entry ?? _snapshot!)['revision'],
                        if (edit) 'content': _text.text.trim(),
                      }),
                style: edit
                    ? null
                    : FilledButton.styleFrom(backgroundColor: da.danger),
                child: Text(
                  edit
                      ? '保存更正'
                      : all
                      ? '确认清空'
                      : '确认遗忘',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, LocalPayload entry) {
    final da = context.da;
    return Column(
      key: ValueKey(entry['id']),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        Row(
          children: [
            Expanded(
              child: Text(
                entry['topic'] as String,
                style: da.uiTextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            AgentSoftIconButton(
              tooltip: '更正记忆',
              icon: LucideIcons.pencil,
              onPressed: _locked ? null : () => _begin('correct', entry),
            ),
            AgentSoftIconButton(
              tooltip: '遗忘记忆',
              icon: LucideIcons.trash2,
              onPressed: _locked ? null : () => _begin('forget', entry),
            ),
          ],
        ),
        Text(
          [
            entry['workspace'] ?? '未选项目的对话',
            if (entry['scope'] != null) entry['scope'],
          ].join(' · '),
          style: da.uiTextStyle(fontSize: 12, color: da.fgMuted),
        ),
        const SizedBox(height: 6),
        if (_selected != entry || _operation != 'correct')
          SelectableText(entry['content'] as String),
        if (_selected == entry) _confirmation(context, _operation!),
      ],
    );
  }

  bool get _locked => _busy || _operation != null;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final snapshot = _snapshot;
    final items = (snapshot?['items'] as List? ?? const [])
        .cast<LocalPayload>();
    final filtered = items
        .where(
          (entry) => ['topic', 'workspace', 'content', 'scope'].any(
            (k) => (entry[k] as String? ?? '').toLowerCase().contains(_query),
          ),
        )
        .toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '启用本机长期记忆',
                style: da.uiTextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            ShadSwitch(
              key: const ValueKey('local-memory-enabled'),
              value: snapshot?['enabled'] == true,
              enabled: snapshot != null && !_locked,
              onChanged: (on) => _request({
                'action': 'settings',
                'revision': snapshot!['revision'],
                'enabled': on,
              }),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '同一项目内共享偏好，未选项目的对话单独共享。开启后，相关记忆会发给所选模型。助手每次改动都要你确认。关闭后保留条目，已发出的内容无法撤回。',
          style: da.uiTextStyle(fontSize: 12.5, height: 1.6, color: da.fgMuted),
        ),
        const SizedBox(height: 14),
        if (_error case final message?)
          DaBanner(
            message: message,
            tone: DaStatusTone.danger,
            trailing: TextButton(
              onPressed: _busy ? null : _refresh,
              child: const Text('刷新列表'),
            ),
          ),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        if (snapshot != null && items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Text('还没有记忆。开启后，可以告诉助手“请记住，周报里先列风险”。'),
          ),
        if (items.isNotEmpty) ...[
          Row(
            children: [
              Expanded(child: Text('本账号共 ${items.length} 条')),
              TextButton(
                onPressed: _locked ? null : () => _begin('clear'),
                child: Text('清空全部', style: TextStyle(color: da.danger)),
              ),
              AgentSoftIconButton(
                tooltip: '刷新记忆',
                icon: LucideIcons.refreshCw,
                onPressed: _locked ? null : _refresh,
              ),
            ],
          ),
          if (_operation == 'clear') _confirmation(context, 'clear'),
          if (items.length > 5 || _query.isNotEmpty)
            TextField(
              enabled: !_locked,
              decoration: da.textAreaDecoration.copyWith(
                hintText: '按项目、主题或正文搜索',
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          if (filtered.isEmpty) const Text('没有匹配的记忆'),
          for (final item in filtered) _row(context, item),
        ],
      ],
    );
  }
}

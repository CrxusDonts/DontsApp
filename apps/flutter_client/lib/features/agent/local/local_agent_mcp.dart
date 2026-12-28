// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../../ui/core/ui_core.dart';
import '../agent_ui_kit.dart';
import 'local_agent_controller.dart';
import 'local_agent_details.dart';
import 'local_agent_process.dart';
import 'local_agent_storage.dart';

Future<void> showLocalMcpSettings(
  BuildContext context,
  LocalAgentController controller, {
  required LocalMcpSettings settings,
  required ValueChanged<LocalMcpConnection?> onChanged,
}) => showLocalAgentSheet(
  context,
  controller,
  title: '外部工具',
  child: _McpForm(
    controller: controller,
    settings: settings,
    onChanged: onChanged,
  ),
);

/// Selection is owned by the current draft and is never saved as a preference.
class LocalMcpToggle extends StatelessWidget {
  const LocalMcpToggle({
    super.key,
    required this.connection,
    required this.selected,
    required this.enabled,
    required this.onChanged,
    required this.onSettings,
  });

  final LocalMcpConnection? connection;
  final bool selected;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final saved = connection;
    if (saved == null) {
      final fg = enabled ? da.ink2 : da.ink3;
      return InkWell(
        key: const ValueKey('local-mcp-settings'),
        borderRadius: da.borderRadiusControl,
        onTap: enabled ? onSettings : null,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.plug, size: 13, color: fg),
              const SizedBox(width: 5),
              Text(
                '外部工具',
                style: da.uiTextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final label = saved.host;
    final tools = saved.readTools.join('、');
    return ensureDaShadTheme(
      context,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Tooltip(
              message: '仅本轮使用 $label\n$tools',
              child: ShadCheckbox(
                key: const ValueKey('local-mcp-select'),
                enabled: enabled,
                value: selected,
                onChanged: enabled ? onChanged : null,
                label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 240),
                  child: Text(
                    '本轮使用 $label',
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: da.uiTextStyle(
                      fontSize: 12.5,
                      color: selected ? da.accentFg : da.ink2,
                    ),
                  ),
                ),
              ),
            ),
          ),
          AgentSoftIconButton(
            key: const ValueKey('local-mcp-settings'),
            tooltip: '设置外部工具',
            icon: LucideIcons.settings2,
            size: 26,
            iconSize: 14,
            onPressed: enabled ? onSettings : null,
          ),
        ],
      ),
    );
  }
}

class _McpForm extends StatefulWidget {
  const _McpForm({
    required this.controller,
    required this.settings,
    required this.onChanged,
  });
  final LocalAgentController controller;
  final LocalMcpSettings settings;
  final ValueChanged<LocalMcpConnection?> onChanged;

  @override
  State<_McpForm> createState() => _McpFormState();
}

class _McpFormState extends State<_McpForm> {
  final endpoint = TextEditingController();
  final tools = TextEditingController();
  final secret = TextEditingController();
  LocalMcpConnection? previous;
  String? error;
  bool loading = true;
  bool saving = false;
  bool removing = false;
  bool authenticated = false;
  bool publicDns = false;
  bool get canKeep =>
      previous?.authenticated == true &&
      previous?.endpoint == endpoint.text.trim();

  List<String> get names => tools.text
      .split(RegExp(r'[\r\n,，]+'))
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty)
      .toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    endpoint.dispose();
    tools.dispose();
    secret.clear();
    secret.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final saved = await widget.settings.mcp();
      if (!mounted || widget.controller.closed) return;
      setState(() {
        previous = saved;
        endpoint.text = saved?.endpoint ?? '';
        tools.text = saved?.readTools.join('\n') ?? '';
        authenticated = saved?.authenticated == true;
        publicDns = saved?.publicDns == true;
        loading = false;
        error = null;
      });
    } on LocalAgentFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    }
  }

  Future<void> _save() async {
    if (saving || widget.controller.closed) return;
    setState(() {
      saving = true;
      error = null;
    });
    final controller = widget.controller;
    final onChanged = widget.onChanged;
    try {
      LocalMcpConnection? next;
      if (removing) {
        await widget.settings.forgetMcp(previous!.revision);
      } else {
        next = await widget.settings.saveMcp(
          expectedRevision: previous?.revision,
          endpoint: endpoint.text,
          readTools: names,
          authenticated: authenticated,
          publicDns: publicDns,
          token: secret.text,
        );
      }
      if (!controller.closed) onChanged(next);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } on LocalAgentFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = switch (failure.code) {
          'mcp_endpoint' => '请填写带路径的公网 HTTPS 地址，去掉账号、查询参数和片段。',
          'mcp_tools' => '请填写 1–16 个不同的只读工具名。用英文字母开头，只能包含字母、数字、点、横线或下划线。',
          'mcp_token' => '请仅粘贴令牌本身，去掉 Bearer 前缀、空格和换行。',
          'mcp_token_required' => '请为这个地址输入专用的 Bearer 令牌。',
          'mcp_credential_conflict' => '地址和工具名中请勿包含访问令牌。',
          'mcp_changed' => '连接已变更，请关闭设置后重新打开核对。',
          _ => failure.message,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final help = da.uiTextStyle(fontSize: 12.5, height: 1.6, color: da.fgMuted);
    final count = names.length;
    final editable = !saving && !removing;
    final canChangeDns =
        editable && LocalMcpConnection.supportsPublicDns(endpoint.text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (loading && error == null)
          const LinearProgressIndicator()
        else if (!loading) ...[
          Text(
            '保存一个可信的 MCP 服务。每轮需单独勾选，读取工具清单前先确认，每次查询前再核对要发送的参数。查询结果会发给所选模型。',
            style: help,
          ),
          const SizedBox(height: 16),
          DaLabeledField(
            label: '公网 HTTPS 地址',
            child: TextField(
              style: Theme.of(context).textTheme.bodyMedium,
              key: const ValueKey('local-mcp-endpoint'),
              controller: endpoint,
              enabled: editable,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              decoration: const InputDecoration(
                hintText: 'https://mcp.example.org/mcp',
              ),
              onChanged: (_) => setState(() {
                secret.clear();
                publicDns = false;
              }),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '使用 Cloudflare DNS（1.1.1.1）',
                  style: da.uiTextStyle(),
                ),
              ),
              ShadSwitch(
                key: const ValueKey('local-mcp-public-dns'),
                value: publicDns,
                enabled: canChangeDns,
                onChanged: canChangeDns
                    ? (value) => setState(() => publicDns = value)
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '默认使用系统 DNS。开启后，只有在你批准 MCP 连接后才向 Cloudflare 发送服务域名，不含查询参数和令牌。解析失败不自动回退。',
            style: help,
          ),
          const SizedBox(height: 14),
          DaLabeledField(
            label: '允许查询的工具（$count / 16）',
            child: TextField(
              style: Theme.of(context).textTheme.bodyMedium,
              key: const ValueKey('local-mcp-tools'),
              controller: tools,
              enabled: editable,
              autocorrect: false,
              enableSuggestions: false,
              minLines: 2,
              maxLines: 6,
              onChanged: (_) => setState(() {}),
              decoration: da.textAreaDecoration.copyWith(
                hintText: 'search_docs\nlist_issues',
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text('逐行填写或用逗号分隔，大小写需与服务一致。仅可调用声明为只读的工具。', style: help),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: Text('使用 Bearer 令牌', style: da.uiTextStyle())),
              ShadSwitch(
                key: const ValueKey('local-mcp-auth'),
                value: authenticated,
                enabled: editable,
                onChanged: (value) => setState(() {
                  authenticated = value;
                  secret.clear();
                }),
              ),
            ],
          ),
          if (authenticated) ...[
            const SizedBox(height: 10),
            DaLabeledField(
              label: canKeep ? '令牌已保存，留空保留' : '令牌（不含 Bearer 前缀）',
              child: TextField(
                style: Theme.of(context).textTheme.bodyMedium,
                key: const ValueKey('local-mcp-token'),
                controller: secret,
                enabled: editable,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            previous?.authenticated == true && !authenticated
                ? '保存后将移除已有令牌。'
                : '地址、工具名和令牌仅保存在本机钥匙串。更换地址后需重新输入令牌。',
            style: help,
          ),
        ],
        if (error case final message?) ...[
          const SizedBox(height: 10),
          DaBanner(message: message, tone: DaStatusTone.danger, rounded: true),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          alignment: WrapAlignment.end,
          children: [
            if (previous != null)
              TextButton(
                onPressed: saving
                    ? null
                    : removing
                    ? _save
                    : () => setState(() => removing = true),
                child: Text(
                  removing ? '确认移除连接' : '移除连接',
                  style: TextStyle(color: da.danger),
                ),
              ),
            TextButton(
              onPressed: saving
                  ? null
                  : removing
                  ? () => setState(() => removing = false)
                  : () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            if (!loading && !removing)
              FilledButton(
                key: const ValueKey('local-mcp-save'),
                onPressed: saving ? null : _save,
                child: const Text('保存连接'),
              ),
          ],
        ),
      ],
    );
  }
}

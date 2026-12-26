// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../ui/core/ui_core.dart';
import 'local_agent_details.dart';
import 'local_agent_controller.dart';
import 'local_agent_process.dart';
import 'local_agent_storage.dart';

Future<void> showLocalAgentModels(
  BuildContext context,
  LocalAgentController controller,
) => showLocalAgentSheet(
  context,
  controller,
  title: '本机模型',
  child: _LocalModelsForm(controller: controller),
);

class _LocalModelsForm extends StatefulWidget {
  const _LocalModelsForm({required this.controller});
  final LocalAgentController controller;

  @override
  State<_LocalModelsForm> createState() => _LocalModelsFormState();
}

class _LocalModelsFormState extends State<_LocalModelsForm> {
  LocalAgentController get controller => widget.controller;
  late LocalProvider provider =
      controller.current.pending?.provider ?? controller.models.selected;
  late final model = TextEditingController(text: _name(provider));
  String _name(LocalProvider provider) {
    final pending = controller.current.pending;
    return controller.models.names[provider] ??
        (pending?.provider == provider ? pending?.model : null) ??
        provider.suggestedModel;
  }

  final secret = TextEditingController();
  String? error;
  bool saving = false;
  bool get saved => controller.models.names.containsKey(provider);

  @override
  void dispose() {
    model.dispose();
    secret.clear();
    secret.dispose();
    super.dispose();
  }

  void _select(LocalProvider value) {
    setState(() {
      provider = value;
      model.text = _name(value);
      secret.clear();
      error = null;
    });
  }

  Future<void> _save({bool forget = false}) async {
    if (saving || controller.closed) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      if (forget) {
        await controller.forget(provider);
      } else {
        await controller.configure(provider, model.text, secret.text);
      }
      if (mounted) Navigator.of(context).pop();
    } on LocalAgentFailure catch (failure) {
      if (mounted) {
        setState(() {
          error = failure.code == 'mcp_credential_conflict'
              ? '请为模型和外部工具使用不同的密钥。'
              : failure.message;
          saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        DaSegmentedControl<LocalProvider>(
          value: provider,
          options: [
            for (final item in LocalProvider.values)
              DaSegmentedOption(value: item, label: item.label),
          ],
          onChanged: saving ? null : _select,
          expand: true,
        ),
        const SizedBox(height: 18),
        TextField(
          key: const ValueKey('local-agent-model'),
          controller: model,
          enabled: !saving,
          autocorrect: false,
          enableSuggestions: false,
          decoration: da.textAreaDecoration.copyWith(labelText: '模型 ID'),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const ValueKey('local-agent-key'),
          controller: secret,
          enabled: !saving,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          decoration: da.textAreaDecoration.copyWith(
            labelText: saved ? 'API Key 已保存，留空保留' : 'API Key',
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '密钥保存在本机钥匙串中，独立于云端设置。消息和读取的项目内容会直接发送给所选模型服务，并按你的 API 用量计费。',
          style: da.uiTextStyle(fontSize: 12.5, height: 1.6, color: da.fgMuted),
        ),
        if (error case final message?) ...[
          const SizedBox(height: 10),
          DaBanner(message: message, tone: DaStatusTone.danger, rounded: true),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          alignment: WrapAlignment.end,
          children: [
            if (saved)
              TextButton(
                onPressed: saving ? null : () => _save(forget: true),
                child: Text('移除密钥', style: TextStyle(color: da.danger)),
              ),
            TextButton(
              onPressed: saving ? null : () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: saving ? null : () => _save(),
              child: const Text('保存并使用'),
            ),
          ],
        ),
      ],
    );
  }
}

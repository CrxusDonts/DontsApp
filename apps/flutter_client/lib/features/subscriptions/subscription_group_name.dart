part of 'subscription_dialogs.dart';

class _GroupName extends StatefulWidget {
  const _GroupName({this.group, required this.onDone});
  final ValueChanged<String?> onDone;
  final SubscriptionGroup? group;

  @override
  State<_GroupName> createState() => _GroupNameState();
}

class _GroupNameState extends State<_GroupName> {
  late final _editor = TextEditingController(text: widget.group?.name);
  String? _error;

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _editor.text.trim();
    if (name.isEmpty || name.runes.length > 100) {
      setState(() => _error = '分组名应为 1 至 100 个字符。');
      return;
    }
    widget.onDone(name);
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onDone(null);
      },
      child: _OverlayBody(
        onClose: () => widget.onDone(null),
        title: widget.group == null ? '新建分组' : '重命名分组',
        children: [
          Text(
            '分组名称',
            style: da.uiTextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: da.ink2,
            ),
          ),
          const SizedBox(height: 6),
          ShadInput(
            key: const ValueKey('subscription-group-name'),
            controller: _editor,
            autofocus: true,
            placeholder: const Text('输入分组名称'),
            onSubmitted: (_) => _submit(),
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 6),
            Text(
              error,
              style: da.uiTextStyle(fontSize: 12.5, color: da.danger),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _submit,
            style: _primaryGlowStyle(da),
            child: const Text('保存分组'),
          ),
        ],
      ),
    );
  }
}

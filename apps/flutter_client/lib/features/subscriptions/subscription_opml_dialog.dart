part of 'subscription_dialogs.dart';

Future<void> showSubscriptionOpml(
  BuildContext context,
  SubscriptionController controller,
) => _subscriptionOverlay<void>(
  context,
  builder: (_) => _OpmlDialog(controller: controller),
);

class _OpmlDialog extends StatefulWidget {
  const _OpmlDialog({required this.controller});
  final SubscriptionController controller;

  @override
  State<_OpmlDialog> createState() => _OpmlDialogState();
}

class _OpmlDialogState extends State<_OpmlDialog> {
  final _xml = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _info;
  SubscriptionOpmlImportResult? _result;

  @override
  void dispose() {
    _xml.dispose();
    super.dispose();
  }

  Future<void> _export() async {
    if (_busy || !widget.controller.active) return;
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final data = await widget.controller.api.exportOpml();
      await Clipboard.setData(ClipboardData(text: data.opmlXml));
      if (!mounted) return;
      setState(() {
        _xml.text = data.opmlXml;
        _info = '已导出 ${data.sourceCount} 个订阅源的 OPML，并复制到剪贴板。';
      });
    } on Exception catch (error) {
      if (mounted) {
        setState(() => _error = subscriptionError(error, '导出 OPML 失败，请重试。'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final content = _xml.text.trim();
    if (_busy || content.isEmpty || !widget.controller.active) return;
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
      _result = null;
    });
    try {
      final imported = await widget.controller.api.importOpml(content);
      if (!mounted) return;
      setState(() => _result = imported);
      if (imported.added > 0 || imported.reactivated > 0) {
        await widget.controller.sync();
      }
    } on Exception catch (error) {
      if (mounted) {
        setState(
          () => _error = subscriptionError(error, '导入 OPML 失败，请检查内容格式。'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final hasActive = widget.controller.overview.sources.any((s) => s.active);
    return _OverlayBody(
      title: 'OPML 导入与导出',
      children: [
        Text(
          '可导出当前活跃订阅为标准 OPML 2.0 XML，或粘贴其他阅读器导出的 OPML 批量迁移。',
          style: da.uiTextStyle(fontSize: 13, color: da.ink2),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ShadButton.outline(
                size: ShadButtonSize.sm,
                enabled: !_busy && hasActive,
                onPressed: _export,
                leading: const Icon(LucideIcons.download, size: 14),
                child: const Text('导出并复制 OPML'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ShadInput(
          decoration: ShadTheme.of(context).textareaTheme.decoration,
          controller: _xml,
          enabled: !_busy,
          minLines: 4,
          maxLines: 8,
          placeholder: const Text('在此粘贴 OPML XML 内容…'),
        ),
        if (_info case final info?) ...[
          const SizedBox(height: 10),
          DaBanner(
            message: info,
            tone: DaStatusTone.success,
            rounded: true,
            bordered: true,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
        ],
        if (_error case final error?) ...[
          const SizedBox(height: 10),
          DaBanner(
            message: error,
            tone: DaStatusTone.danger,
            rounded: true,
            bordered: true,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
        ],
        if (_result case final res?) ...[
          const SizedBox(height: 10),
          DaBanner(
            message:
                '识别 ${res.total} 个：新增 ${res.added}、恢复 ${res.reactivated}、跳过 ${res.skipped}、失败 ${res.failed.length}',
            tone: res.failed.isNotEmpty && res.added + res.reactivated == 0
                ? DaStatusTone.danger
                : DaStatusTone.success,
            rounded: true,
            bordered: true,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
        ],
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : _import,
          style: _primaryGlowStyle(da),
          child: DaBusyLabel(
            busy: _busy,
            label: '导入 OPML',
            busyLabel: '正在导入…',
            style: da.uiTextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: da.onAction,
            ),
          ),
        ),
      ],
    );
  }
}

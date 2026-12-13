part of 'subscription_dialogs.dart';

Future<void> showSubscriptionManagement(
  BuildContext context,
  SubscriptionController controller,
) => _subscriptionOverlay<void>(
  context,
  builder: (_) => _Management(controller: controller),
);

class _Management extends StatefulWidget {
  const _Management({required this.controller});
  final SubscriptionController controller;

  @override
  State<_Management> createState() => _ManagementState();
}

class _ManagementState extends State<_Management> {
  SubscriptionController get reader => widget.controller;
  bool _working = false;
  String? _error;

  Future<void> _run(Future<void> Function() operation) async {
    if (_working || !reader.active) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await operation();
    } on Exception catch (error) {
      if (mounted) {
        setState(() => _error = subscriptionError(error, '操作失败，请重试。'));
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _editGroup([SubscriptionGroup? group]) async {
    final name = await _subscriptionOverlay<String>(
      context,
      builder: (_) => _GroupName(group: group),
    );
    if (name == null || name == group?.name || !mounted) return;
    await _run(() async {
      await reader.api.saveGroup(name, id: group?.id);
      await reader.loadOverview();
    });
  }

  Future<void> _deleteGroup(SubscriptionGroup group) async {
    final confirmed = await _confirm(
      '删除分组',
      '删除「${group.name}」后，来源会移到未分组。',
      '删除分组',
    );
    if (!mounted || !confirmed) return;
    await _run(() async {
      await reader.api.deleteGroup(group.id);
      if (reader.scope.groupId == group.id) {
        await reader.setRange(source: allSubscriptionSources);
      } else {
        await reader.loadOverview();
      }
    });
  }

  Future<void> _moveSource(SubscriptionSource source) async {
    final choice = await _subscriptionOverlay<({String? groupId})>(
      context,
      builder: (_) =>
          _MoveSource(source: source, groups: reader.overview.groups),
    );
    if (!mounted || choice == null || choice.groupId == source.groupId) return;
    await _run(() async {
      await reader.api.moveSource(source.id, choice.groupId);
      await reader.sync();
    });
  }

  Future<void> _setActive(SubscriptionSource source) async {
    if (source.active) {
      final confirmed = await _confirm(
        '取消订阅',
        '「${source.title}」会停止更新，旧文章可在「已退订」中继续阅读。',
        '取消订阅',
      );
      if (!mounted || !confirmed) return;
    }
    await _run(() async {
      final updated = await reader.api.setSourceActive(
        source.id,
        !source.active,
      );
      if (reader.scope.sourceId == updated.id) {
        await reader.setRange(source: updated.scope);
      } else {
        await reader.sync();
        await reader.loadList(preserveDepth: true);
      }
    });
  }

  Future<bool> _confirm(
    String title,
    String description,
    String action,
  ) async =>
      await showDialog<bool>(
        context: context,
        animationStyle: subscriptionOverlayAnimation(context),
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(description),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('返回'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reader,
    builder: (context, _) => _OverlayBody(
      title: '管理订阅',
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '分组',
                style: context.da.uiTextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            TextButton.icon(
              onPressed: _working ? null : _editGroup,
              icon: const Icon(LucideIcons.plus, size: 16),
              label: const Text('新建分组'),
            ),
          ],
        ),
        for (final group in reader.overview.groups)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(group.name),
            trailing: Wrap(
              children: [
                IconButton(
                  tooltip: '重命名${group.name}',
                  onPressed: _working ? null : () => _editGroup(group),
                  icon: const Icon(LucideIcons.pencil, size: 17),
                ),
                IconButton(
                  tooltip: '删除分组${group.name}',
                  onPressed: _working ? null : () => _deleteGroup(group),
                  icon: const Icon(LucideIcons.trash2, size: 17),
                ),
              ],
            ),
          ),
        const Divider(),
        const SizedBox(height: 10),
        Text('来源', style: context.da.uiTextStyle(fontWeight: FontWeight.w600)),
        for (final source in reader.overview.sources)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(source.title),
            subtitle: Text(_sourceStatus(source)),
            trailing: PopupMenuButton<_SourceAction>(
              enabled: !_working,
              tooltip: '管理${source.title}',
              popUpAnimationStyle: subscriptionOverlayAnimation(context),
              onSelected: (action) async {
                switch (action) {
                  case _SourceAction.refresh:
                    await _run(() => reader.refreshSource(source.id));
                  case _SourceAction.move:
                    await _moveSource(source);
                  case _SourceAction.toggle:
                    await _setActive(source);
                }
              },
              itemBuilder: (_) => [
                if (source.active)
                  const PopupMenuItem(
                    value: _SourceAction.refresh,
                    child: Text('刷新来源'),
                  ),
                const PopupMenuItem(
                  value: _SourceAction.move,
                  child: Text('移动到分组'),
                ),
                PopupMenuItem(
                  value: _SourceAction.toggle,
                  child: Text(source.active ? '取消订阅' : '重新订阅'),
                ),
              ],
            ),
          ),
        if (_working) const LinearProgressIndicator(),
        if (_error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(error, style: TextStyle(color: context.da.danger)),
          ),
      ],
    ),
  );

  String _sourceStatus(SubscriptionSource source) => [
    reader.overview.group(source.groupId)?.name ?? '未分组',
    if (!source.active) '已退订',
    if (source.refreshing) '正在更新',
    if (source.lastSuccessAt case final at?)
      '最近成功 ${daFormatChineseDateTime(at.toIso8601String())}',
    ?source.lastError,
  ].join(' · ');
}

enum _SourceAction { refresh, move, toggle }

class _GroupName extends StatefulWidget {
  const _GroupName({this.group});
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
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => _OverlayBody(
    title: widget.group == null ? '新建分组' : '重命名分组',
    children: [
      TextField(
        controller: _editor,
        autofocus: true,
        decoration: InputDecoration(labelText: '分组名称', errorText: _error),
        onSubmitted: (_) => _submit(),
      ),
      const SizedBox(height: 12),
      FilledButton(onPressed: _submit, child: const Text('保存分组')),
    ],
  );
}

class _MoveSource extends StatefulWidget {
  const _MoveSource({required this.source, required this.groups});
  final SubscriptionSource source;
  final List<SubscriptionGroup> groups;

  @override
  State<_MoveSource> createState() => _MoveSourceState();
}

class _MoveSourceState extends State<_MoveSource> {
  late String? _groupId = widget.source.groupId;

  @override
  Widget build(BuildContext context) => _OverlayBody(
    title: '移动${widget.source.title}',
    children: [
      SubscriptionGroupField(
        groups: widget.groups,
        groupId: _groupId,
        onChanged: (id) => setState(() => _groupId = id),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () => Navigator.pop(context, (groupId: _groupId)),
        child: const Text('移动来源'),
      ),
    ],
  );
}

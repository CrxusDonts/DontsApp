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
      destructive: true,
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

  Future<void> _renameSource(SubscriptionSource source) async {
    final result = await _subscriptionOverlay<({String? title})>(
      context,
      builder: (_) => _SourceRename(source: source),
    );
    if (!mounted || result == null) return;
    await _run(() async {
      await reader.api.renameSource(source.id, result.title);
      await reader.sync();
    });
  }

  Future<void> _deleteSource(SubscriptionSource source) async {
    final confirmed = await _confirm(
      '删除订阅来源',
      '彻底删除「${source.title}」及其未收集的文章条目。已存入收集箱的卡片仍会完整保留，此操作不可撤销。',
      '彻底删除',
      destructive: true,
    );
    if (!mounted || !confirmed) return;
    await _run(() async {
      await reader.api.deleteSource(source.id);
      if (reader.scope.sourceId == source.id) {
        await reader.setRange(source: allSubscriptionSources);
      } else {
        await reader.sync();
      }
    });
  }

  Future<void> _setActive(SubscriptionSource source) async {
    if (source.active) {
      final confirmed = await _confirm(
        '取消订阅',
        '「${source.title}」会停止更新，旧文章可在「已退订」中继续阅读。',
        '取消订阅',
        destructive: true,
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
    String action, {
    bool destructive = false,
  }) async {
    final result = await showDaDialog<bool>(
      context: context,
      builder: (dialogContext) => ensureDaShadTheme(
        dialogContext,
        child: ShadDialog.alert(
          title: Text(title),
          description: Text(description),
          actions: [
            ShadButton.outline(
              size: ShadButtonSize.sm,
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('返回'),
            ),
            if (destructive)
              ShadButton.destructive(
                size: ShadButtonSize.sm,
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(action),
              )
            else
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                style: _primaryGlowStyle(dialogContext.da),
                child: Text(action),
              ),
          ],
        ),
      ),
    );
    return result == true;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reader,
    builder: (context, _) {
      final da = context.da;
      return _OverlayBody(
        title: '管理订阅',
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '分组',
                  style: da.uiTextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: da.ink2,
                  ),
                ),
              ),
              ShadButton.outline(
                size: ShadButtonSize.sm,
                onPressed: _working ? null : _editGroup,
                leading: const Icon(LucideIcons.plus, size: 15),
                child: const Text('新建分组'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final group in reader.overview.groups)
            _ManagementRow(
              leading: Icon(LucideIcons.folder, size: 16, color: da.ink2),
              title: group.name,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  WorkspaceIconButton(
                    tooltip: '重命名${group.name}',
                    icon: LucideIcons.pencil,
                    size: 32,
                    iconSize: 15,
                    onPressed: _working ? null : () => _editGroup(group),
                  ),
                  const SizedBox(width: 4),
                  WorkspaceIconButton(
                    tooltip: '删除分组${group.name}',
                    icon: LucideIcons.trash2,
                    size: 32,
                    iconSize: 15,
                    color: da.danger,
                    onPressed: _working ? null : () => _deleteGroup(group),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Container(height: 0.5, color: da.hairline),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  '来源',
                  style: da.uiTextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: da.ink2,
                  ),
                ),
              ),
              ShadButton.outline(
                size: ShadButtonSize.sm,
                onPressed: _working
                    ? null
                    : () => showSubscriptionOpml(context, reader),
                leading: const Icon(LucideIcons.fileUp, size: 14),
                child: const Text('OPML 导入/导出'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final source in reader.overview.sources)
            _ManagementRow(
              leading: Icon(
                LucideIcons.rss,
                size: 16,
                color: source.active ? da.ink2 : da.ink3,
              ),
              title: source.title,
              subtitle: _sourceStatus(source),
              subtitleColor: source.lastError != null ? da.danger : da.ink2,
              trailing: DaPopupMenuButton<_SourceAction>(
                enabled: !_working,
                tooltip: '管理${source.title}',
                icon: Icon(LucideIcons.ellipsis, size: 16, color: da.ink2),
                onSelected: (action) async {
                  switch (action) {
                    case _SourceAction.refresh:
                      await _run(() => reader.refreshSource(source.id));
                    case _SourceAction.rename:
                      await _renameSource(source);
                    case _SourceAction.move:
                      await _moveSource(source);
                    case _SourceAction.toggle:
                      await _setActive(source);
                    case _SourceAction.delete:
                      await _deleteSource(source);
                  }
                },
                itemBuilder: (menuContext) => [
                  if (source.active)
                    daPopupMenuItem(
                      menuContext,
                      value: _SourceAction.refresh,
                      icon: LucideIcons.refreshCw,
                      label: '刷新来源',
                    ),
                  daPopupMenuItem(
                    menuContext,
                    value: _SourceAction.rename,
                    icon: LucideIcons.pencil,
                    label: '重命名',
                  ),
                  daPopupMenuItem(
                    menuContext,
                    value: _SourceAction.move,
                    icon: LucideIcons.folderInput,
                    label: '移动到分组',
                  ),
                  daPopupMenuDivider(menuContext),
                  daPopupMenuItem(
                    menuContext,
                    value: _SourceAction.toggle,
                    icon: source.active
                        ? LucideIcons.archive
                        : LucideIcons.rotateCcw,
                    label: source.active ? '取消订阅' : '重新订阅',
                    destructive: source.active,
                  ),
                  if (!source.active)
                    daPopupMenuItem(
                      menuContext,
                      value: _SourceAction.delete,
                      icon: LucideIcons.trash2,
                      label: '彻底删除',
                      destructive: true,
                    ),
                ],
              ),
            ),
          if (_working)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: DaLoadingStatus('正在同步…'),
            ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: DaBanner(
                message: error,
                tone: DaStatusTone.danger,
                rounded: true,
                bordered: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
            ),
        ],
      );
    },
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

class _ManagementRow extends StatelessWidget {
  const _ManagementRow({
    required this.leading,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    required this.trailing,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 24, child: Center(child: leading)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: da.uiTextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: da.ink,
                  ),
                ),
                if (subtitle case final sub? when sub.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: da.uiTextStyle(
                      fontSize: 12,
                      color: subtitleColor ?? da.ink2,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }
}

enum _SourceAction { refresh, rename, move, toggle, delete }

class _SourceRename extends StatefulWidget {
  const _SourceRename({required this.source});
  final SubscriptionSource source;

  @override
  State<_SourceRename> createState() => _SourceRenameState();
}

class _SourceRenameState extends State<_SourceRename> {
  late final _editor = TextEditingController(text: widget.source.title);
  String? _error;

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _editor.text.trim();
    if (trimmed.runes.length > 200) {
      setState(() => _error = '来源名称不能超过 200 个字符。');
      return;
    }
    Navigator.pop(context, (title: trimmed.isEmpty ? null : trimmed));
  }

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    return _OverlayBody(
      title: '重命名来源',
      children: [
        Text(
          '自定义显示名称（留空则恢复源站原标题）',
          style: da.uiTextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: da.ink2,
          ),
        ),
        const SizedBox(height: 6),
        ShadInput(
          controller: _editor,
          autofocus: true,
          placeholder: Text(widget.source.title),
          onSubmitted: (_) => _submit(),
        ),
        if (_error case final error?) ...[
          const SizedBox(height: 6),
          Text(error, style: da.uiTextStyle(fontSize: 12.5, color: da.danger)),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            ShadButton.ghost(
              size: ShadButtonSize.sm,
              onPressed: () => Navigator.pop(context, (title: null)),
              child: const Text('恢复原标题'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: _submit,
                style: _primaryGlowStyle(da),
                child: const Text('保存名称'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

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
  Widget build(BuildContext context) {
    final da = context.da;
    return _OverlayBody(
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
          Text(error, style: da.uiTextStyle(fontSize: 12.5, color: da.danger)),
        ],
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _submit,
          style: _primaryGlowStyle(da),
          child: const Text('保存分组'),
        ),
      ],
    );
  }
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
        style: _primaryGlowStyle(context.da),
        child: const Text('移动来源'),
      ),
    ],
  );
}

part of 'subscriptions_screen.dart';

enum _ListAction { refresh, markAll, manage, opml }

extension _SubscriptionViews on SubscriptionsScreenState {
  Widget _buildSidebar(BuildContext context) => ListenableBuilder(
    listenable: _reader,
    builder: (context, _) {
      final da = context.da;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '订阅源',
                    style: da.uiTextStyle(fontSize: 13, color: da.ink2),
                  ),
                ),
                WorkspaceIconButton(
                  tooltip: '添加订阅',
                  icon: LucideIcons.plus,
                  size: 28,
                  iconSize: 15,
                  onPressed: _add,
                ),
              ],
            ),
            Expanded(
              child: SingleChildScrollView(
                child: SubscriptionSources(
                  overview: _reader.overview,
                  selected: _reader.scope,
                  onSelect: (scope) =>
                      unawaited(_reader.setRange(source: scope)),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _buildListPane(BuildContext context, {required bool compact}) {
    final da = context.da;
    final foldable = isFoldableWide(context);
    final source = _reader.overview.source(_reader.scope.sourceId);
    final queued =
        source?.refreshing ??
        _reader.overview.sources.any((source) => source.refreshing);
    final unreadCount = _reader.overview.unread(_reader.scope);
    final menu = DaPopupMenuButton<_ListAction>(
      tooltip: '订阅列表菜单',
      icon: Icon(LucideIcons.ellipsis, size: 17, color: da.ink2),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(32),
        maximumSize: const Size.square(32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onSelected: (action) {
        switch (action) {
          case _ListAction.refresh:
            unawaited(_refresh());
          case _ListAction.markAll:
            unawaited(_bulkRead());
          case _ListAction.manage:
            unawaited(_manage());
          case _ListAction.opml:
            unawaited(_opml());
        }
      },
      itemBuilder: (menuContext) => [
        daPopupMenuItem(
          menuContext,
          value: _ListAction.refresh,
          enabled: !_reader.refreshing,
          icon: LucideIcons.refreshCw,
          label: _reader.scope.archived
              ? '同步列表'
              : source == null
              ? '刷新全部'
              : '刷新来源',
        ),
        daPopupMenuItem(
          menuContext,
          value: _ListAction.markAll,
          icon: LucideIcons.checkCheck,
          label: '全部标为已读',
        ),
        daPopupMenuDivider(menuContext),
        daPopupMenuItem(
          menuContext,
          value: _ListAction.manage,
          icon: LucideIcons.slidersHorizontal,
          label: '管理订阅',
        ),
        daPopupMenuItem(
          menuContext,
          value: _ListAction.opml,
          icon: LucideIcons.fileUp,
          label: '导入 / 导出 OPML',
        ),
      ],
    );
    final header = WindowDragArea(
      controller: _chromeController,
      child: Padding(
        padding: EdgeInsets.fromLTRB(compact ? 8 : 12, 8, 8, 0),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: _SourceSelectorButton(
                    title: _reader.overview.title(_reader.scope),
                    onTap: _selectSource,
                  ),
                ),
                if (compact ||
                    WorkspaceSidebarChromeScope.isCollapsedOf(context) ||
                    foldable)
                  WorkspaceIconButton(
                    tooltip: '添加订阅',
                    icon: LucideIcons.plus,
                    size: 32,
                    iconSize: 17,
                    onPressed: _add,
                  ),
                if (!compact && !foldable)
                  WorkspaceIconButton(
                    tooltip: queued
                        ? '正在更新'
                        : source == null
                        ? '刷新全部'
                        : '刷新来源',
                    icon: LucideIcons.refreshCw,
                    size: 32,
                    iconSize: 15,
                    busy: queued || _reader.refreshing,
                    onPressed: _reader.refreshing || queued ? null : _refresh,
                  ),
                menu,
              ],
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(4, 4, 4, compact ? 12 : 8),
              child: DaSegmentedControl<SubscriptionView>(
                value: _reader.view,
                expand: true,
                semanticLabel: '文章状态筛选',
                onChanged: (view) => unawaited(_reader.setRange(filter: view)),
                options: [
                  for (final view in SubscriptionView.values)
                    DaSegmentedOption(
                      value: view,
                      key: ValueKey('subscription-filter-${view.name}'),
                      label:
                          view == SubscriptionView.unread &&
                              !_reader.scope.archived &&
                              unreadCount > 0
                          ? '${view.label} $unreadCount'
                          : view.label,
                    ),
                ],
              ),
            ),
            if (_reader.overview.sources.isNotEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(4, 0, 4, compact ? 10 : 8),
                child: ShadInput(
                  key: const ValueKey('subscription-search'),
                  controller: _searchQueryController,
                  placeholder: const Text('搜索标题、作者或来源…'),
                  leading: Icon(LucideIcons.search, size: 14, color: da.ink2),
                  trailing: _searchQueryController.text.isEmpty
                      ? null
                      : WorkspaceIconButton(
                          tooltip: '清除搜索',
                          icon: LucideIcons.x,
                          size: 24,
                          iconSize: 13,
                          onPressed: _clearSearch,
                        ),
                  onChanged: _onSearchChanged,
                ),
              ),
            if (_reader.hasUpdates)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ShadButton.secondary(
                  size: ShadButtonSize.sm,
                  leading: Icon(
                    LucideIcons.rotateCw,
                    size: 14,
                    color: da.amber,
                  ),
                  onPressed: () =>
                      unawaited(_reader.loadList(preserveDepth: true)),
                  child: Text('有 ${_reader.pendingUpdateCount} 篇新文章'),
                ),
              ),
          ],
        ),
      ),
    );

    final entries = _reader.listEntries;
    final list = DaViewTransition(
      destination: (
        _reader.scope,
        _reader.view,
        !_reader.pageReady && _reader.loadingPage,
      ),
      child: !_reader.pageReady && _reader.loadingPage
          ? const SubscriptionEntryListSkeleton()
          : entries.isEmpty
          ? _buildEmptyList(context)
          : SubscriptionEntryList(
              key: _entryListKey,
              range: (_reader.scope, _reader.view, _reader.searchQuery),
              entries: entries,
              selected: _reader.selection,
              loadingMore: _reader.loadingMore,
              loadMore: _reader.loadMore,
              showMore: _reader.nextCursor != null,
              onOpen: _open,
              onToggleRead: (item) => unawaited(
                _attempt(
                  () => _reader.patchEntryById(item.id, read: !item.read),
                  '无法更新已读状态，请重试。',
                ),
              ),
              onToggleStar: (item) => unawaited(
                _attempt(
                  () => _reader.patchEntryById(item.id, starred: !item.starred),
                  '无法更新星标，请重试。',
                ),
              ),
              onRefresh: compact ? _refresh : null,
            ),
    );
    final errors = [
      ?_reader.overviewError,
      if (_reader.entries.isNotEmpty && _reader.listError != null)
        _reader.listError!,
    ];
    final sourceError = source?.lastError;
    final body = Column(
      children: [
        for (final error in errors)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: DaBanner(
              message: error,
              tone: DaStatusTone.danger,
              rounded: true,
              bordered: true,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              trailing: ShadButton.outline(
                size: ShadButtonSize.sm,
                onPressed: _reader.sync,
                child: const Text('重试'),
              ),
            ),
          ),
        if (sourceError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: DaBanner(
              message: sourceError,
              tone: DaStatusTone.danger,
              rounded: true,
              bordered: true,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              trailing: ShadButton.outline(
                size: ShadButtonSize.sm,
                onPressed: _reader.refreshing || queued ? null : _refresh,
                child: const Text('刷新'),
              ),
            ),
          ),
        Expanded(child: list),
      ],
    );
    if (compact) {
      return Column(
        children: [
          header,
          Expanded(
            child: DaGlassPanel(
              key: const ValueKey('subscription-list-pane'),
              child: body,
            ),
          ),
        ],
      );
    }
    return DaGlassPanel(
      key: const ValueKey('subscription-list-pane'),
      child: Column(
        children: [
          header,
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _buildEmptyList(BuildContext context) {
    final da = context.da;
    if (_reader.listError case final error?) {
      return _listNotice(
        DaEmptyState(
          icon: LucideIcons.circleAlert,
          title: '无法加载文章',
          description: error,
          action: ShadButton.outline(
            size: ShadButtonSize.sm,
            onPressed: _reader.sync,
            child: const Text('重试'),
          ),
        ),
      );
    }
    if (_reader.overviewReady && _reader.overview.sources.isEmpty) {
      return _listNotice(
        DaEmptyState(
          icon: LucideIcons.rss,
          title: '添加订阅',
          description: '粘贴网站、RSS 或 Atom 地址。',
          action: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const ValueKey('subscription-first-url'),
                  controller: _feedAddress,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    hintText: 'https://example.com',
                    filled: true,
                    fillColor: da.well,
                  ),
                  onSubmitted: (url) => unawaited(_add(initialUrl: url)),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () =>
                      unawaited(_add(initialUrl: _feedAddress.text)),
                  style: FilledButton.styleFrom(
                    backgroundColor: da.glow,
                    foregroundColor: da.onGlow,
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: da.borderRadiusFull,
                    ),
                  ),
                  child: const Text('添加订阅'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (_reader.searchQuery.isNotEmpty) {
      return _listNotice(
        DaEmptyState(
          icon: LucideIcons.search,
          title: '没有匹配的文章',
          description: '未找到包含「${_reader.searchQuery}」的文章。',
          action: ShadButton.outline(
            size: ShadButtonSize.sm,
            onPressed: _clearSearch,
            child: const Text('清除搜索'),
          ),
        ),
      );
    }
    final (title, icon) = switch (_reader.view) {
      SubscriptionView.all => ('暂无文章', LucideIcons.rss),
      SubscriptionView.unread => ('未读已读完', LucideIcons.check),
      SubscriptionView.starred => ('暂无星标文章', LucideIcons.star),
    };
    return _listNotice(
      DaEmptyState(
        icon: icon,
        title: title,
        action: _reader.view == SubscriptionView.unread
            ? ShadButton.outline(
                size: ShadButtonSize.sm,
                onPressed: () =>
                    unawaited(_reader.setRange(filter: SubscriptionView.all)),
                child: const Text('查看全部'),
              )
            : null,
      ),
    );
  }

  Widget _listNotice(Widget child) =>
      Center(child: SingleChildScrollView(child: child));
}

class _SourceSelectorButton extends StatefulWidget {
  const _SourceSelectorButton({required this.title, required this.onTap});

  final String title;
  final VoidCallback onTap;

  @override
  State<_SourceSelectorButton> createState() => _SourceSelectorButtonState();
}

class _SourceSelectorButtonState extends State<_SourceSelectorButton> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final da = context.da;
    final reduced = DaMotion.isReduced(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        button: true,
        label: widget.title,
        child: Focus(
          onFocusChange: (focused) => setState(() => _focused = focused),
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent &&
                (event.logicalKey == LogicalKeyboardKey.enter ||
                    event.logicalKey == LogicalKeyboardKey.space)) {
              widget.onTap();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() {
              _hovered = false;
              _pressed = false;
            }),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => setState(() => _pressed = true),
              onTapUp: (_) => setState(() => _pressed = false),
              onTapCancel: () => setState(() => _pressed = false),
              onTap: widget.onTap,
              child: AnimatedScale(
                scale: _pressed && !reduced ? 0.985 : 1.0,
                duration: DaMotion.pressOf(context),
                curve: DaMotion.curve,
                child: DaAnimatedSurface(
                  duration: DaMotion.overlayOf(context),
                  curve: DaMotion.curve,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _pressed || _hovered ? da.hover : Colors.transparent,
                    borderRadius: da.borderRadiusRibbon,
                    border: _focused
                        ? Border.all(color: da.amber, width: 1.5)
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: da.uiTextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(LucideIcons.chevronDown, size: 15, color: da.ink2),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

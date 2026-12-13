part of 'subscriptions_screen.dart';

enum _ListAction { refresh, markAll, manage }

enum _ArticleAction { read, previous, next }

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
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    '订阅源',
                    style: da.uiTextStyle(fontSize: 13, color: da.ink2),
                  ),
                ),
                IconButton(
                  onPressed: _add,
                  tooltip: '添加订阅',
                  icon: const Icon(LucideIcons.plus, size: 16),
                  visualDensity: VisualDensity.compact,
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
    final menu = PopupMenuButton<_ListAction>(
      tooltip: '订阅列表菜单',
      popUpAnimationStyle: subscriptionOverlayAnimation(context),
      icon: const Icon(LucideIcons.ellipsis, size: 19),
      onSelected: (action) {
        switch (action) {
          case _ListAction.refresh:
            unawaited(_refresh());
          case _ListAction.markAll:
            unawaited(_bulkRead());
          case _ListAction.manage:
            unawaited(_manage());
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: _ListAction.refresh,
          enabled: !_reader.refreshing,
          child: Text(
            _reader.scope.archived
                ? '同步列表'
                : source == null
                ? '刷新全部'
                : '刷新来源',
          ),
        ),
        const PopupMenuItem(value: _ListAction.markAll, child: Text('全部标为已读')),
        const PopupMenuItem(value: _ListAction.manage, child: Text('管理订阅')),
      ],
    );
    final header = Padding(
      padding: EdgeInsets.fromLTRB(compact ? 8 : 11, compact ? 5 : 6, 6, 0),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: _selectSource,
                  style: TextButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    foregroundColor: da.ink,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _reader.overview.title(_reader.scope),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: da.uiTextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      const Icon(LucideIcons.chevronDown, size: 15),
                    ],
                  ),
                ),
              ),
              if (compact ||
                  WorkspaceSidebarChromeScope.isCollapsedOf(context) ||
                  foldable)
                IconButton(
                  tooltip: '添加订阅',
                  onPressed: _add,
                  icon: const Icon(LucideIcons.plus, size: 19),
                ),
              if (!compact && !foldable)
                IconButton(
                  tooltip: queued
                      ? '正在更新'
                      : source == null
                      ? '刷新全部'
                      : '刷新来源',
                  onPressed: _reader.refreshing || queued ? null : _refresh,
                  icon: const Icon(LucideIcons.refreshCw, size: 16),
                ),
              menu,
            ],
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(5, 1, 5, compact ? 10 : 7),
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
                            !(_reader.scope.archived)
                        ? '${view.label} ${_reader.overview.unread(_reader.scope)}'
                        : view.label,
                  ),
              ],
            ),
          ),
          if (queued || _reader.refreshing || _reader.loadingMore)
            const LinearProgressIndicator(minHeight: 2),
          if (_reader.hasUpdates)
            TextButton.icon(
              icon: const Icon(LucideIcons.rotateCw, size: 15),
              onPressed: () => unawaited(_reader.loadList(preserveDepth: true)),
              label: const Text('有新文章'),
            ),
        ],
      ),
    );

    final entries = _reader.listEntries;
    final list = !_reader.pageReady && _reader.loadingPage
        ? const Center(child: CircularProgressIndicator())
        : entries.isEmpty
        ? _buildEmptyList(context)
        : SubscriptionEntryList(
            key: _entryListKey,
            range: (_reader.scope, _reader.view),
            entries: entries,
            selected: _reader.selection,
            loadMore: _reader.loadMore,
            showMore: _reader.nextCursor != null && !_reader.hasUpdates,
            onOpen: _open,
            onRefresh: compact ? _refresh : null,
          );
    final errors = [
      ?_reader.overviewError,
      if (_reader.entries.isNotEmpty && _reader.listError != null)
        _reader.listError!,
    ];
    final body = Column(
      children: [
        for (final error in errors)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Semantics(
              liveRegion: true,
              child: TextButton.icon(
                icon: Icon(LucideIcons.circleAlert, size: 16, color: da.danger),
                onPressed: _reader.sync,
                label: Text('$error 重试'),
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
              enableBlur: false,
              child: body,
            ),
          ),
        ],
      );
    }
    return DaGlassPanel(
      key: const ValueKey('subscription-list-pane'),
      enableBlur: false,
      child: Column(
        children: [
          header,
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _buildEmptyList(BuildContext context) {
    if (_reader.listError case final error?) {
      return _listNotice(
        DaEmptyState(
          icon: LucideIcons.circleAlert,
          title: '无法加载文章',
          description: error,
          action: TextButton(onPressed: _reader.sync, child: const Text('重试')),
        ),
      );
    }
    if (_reader.overviewReady && _reader.overview.sources.isEmpty) {
      return _listNotice(
        DaEmptyState(
          icon: LucideIcons.rss,
          title: '添加订阅',
          description: '粘贴网站、RSS 或 Atom 地址。',
          action: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('subscription-first-url'),
                controller: _feedAddress,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  hintText: 'https://example.com',
                ),
                onSubmitted: (url) => unawaited(_add(initialUrl: url)),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () => unawaited(_add(initialUrl: _feedAddress.text)),
                child: const Text('添加订阅'),
              ),
            ],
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
            ? TextButton(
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

  Widget _buildArticlePane(
    BuildContext context, {
    required double width,
    required bool single,
    required bool supportFocus,
  }) {
    final entry = _reader.detail?.entry;
    final canWrite =
        entry != null &&
        !_reader.patching &&
        !_reader.saving &&
        !_reader.extracting;
    final hasNext = _reader.hasNext && !_reader.loadingNext;
    final hasPrevious = _reader.adjacent(-1) != null;
    final tight = width < 450;
    final toolbar = Wrap(
      spacing: 6,
      runSpacing: 5,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (entry != null) ...[
          DaGlassCircleButton(
            key: const ValueKey('subscription-star'),
            tooltip: entry.starred ? '取消星标 (S)' : '添加星标 (S)',
            size: 38,
            enableBlur: false,
            icon: entry.starred ? Icons.star_rounded : LucideIcons.star,
            selected: entry.starred,
            onPressed: canWrite ? () => _setStar(!entry.starred) : null,
          ),
          _saveButton(context, entry, canWrite, width),
        ],
        if (!tight && entry?.url != null)
          DaGlassCircleButton(
            tooltip: '打开原文',
            icon: LucideIcons.externalLink,
            enableBlur: false,
            size: 38,
            onPressed: () => _openLink(entry!.url!),
          ),
        if (supportFocus && entry != null)
          DaGlassCircleButton(
            tooltip: _focusMode ? '退出专注阅读 (Esc)' : '专注阅读 (F)',
            icon: _focusMode ? LucideIcons.minimize2 : LucideIcons.maximize2,
            enableBlur: false,
            size: 38,
            onPressed: () => _updateFocus(!_focusMode),
          ),
        if (entry != null)
          DaGlassCapsule(
            material: DaGlassMaterial.chrome,
            enableBlur: false,
            child: PopupMenuButton<_ArticleAction>(
              tooltip: '文章菜单',
              popUpAnimationStyle: subscriptionOverlayAnimation(context),
              icon: const Icon(LucideIcons.ellipsis, size: 19),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                minimumSize: const Size.square(38),
                maximumSize: const Size.square(38),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onSelected: (action) {
                switch (action) {
                  case _ArticleAction.previous:
                    unawaited(_reader.step(-1));
                  case _ArticleAction.next:
                    unawaited(_reader.step(1));
                  case _ArticleAction.read:
                    unawaited(_setRead(!entry.read));
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _ArticleAction.read,
                  enabled: canWrite,
                  child: Text(entry.read ? '标为未读' : '标为已读'),
                ),
                if (single || tight || _focusMode) ...[
                  PopupMenuItem(
                    value: _ArticleAction.previous,
                    enabled: hasPrevious,
                    child: const Text('上一篇'),
                  ),
                  PopupMenuItem(
                    value: _ArticleAction.next,
                    enabled: hasNext,
                    child: const Text('下一篇'),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_reader.selection != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(3, 1, 3, 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (single)
                  _capsuleButton(
                    context,
                    icon: LucideIcons.chevronLeft,
                    label: '列表',
                    onPressed: _reader.closeArticle,
                  )
                else if (!_focusMode && !tight)
                  Row(
                    children: [
                      DaGlassCircleButton(
                        tooltip: '上一篇 (K)',
                        icon: LucideIcons.chevronLeft,
                        onPressed: hasPrevious ? () => _reader.step(-1) : null,
                        enableBlur: false,
                        size: 36,
                      ),
                      const SizedBox(width: 4),
                      DaGlassCircleButton(
                        tooltip: '下一篇 (J)',
                        icon: LucideIcons.chevronRight,
                        onPressed: hasNext ? () => _reader.step(1) : null,
                        enableBlur: false,
                        size: 36,
                      ),
                    ],
                  ),
                const SizedBox(width: 5),
                Expanded(child: toolbar),
              ],
            ),
          ),
        Expanded(
          child: DaGlassPanel.reading(
            key: const ValueKey('subscription-article-pane'),
            child: _articleContent(width),
          ),
        ),
      ],
    );
  }

  Widget _articleContent(double width) {
    if (_reader.detailError case final error?) {
      return _listNotice(
        DaEmptyState(
          icon: LucideIcons.circleAlert,
          title: '无法打开文章',
          description: error,
          action: TextButton(
            onPressed: _reader.retryArticle,
            child: const Text('重新打开'),
          ),
        ),
      );
    }
    final detail = _reader.detail;
    if (detail == null) {
      return _reader.selection == null
          ? const DaEmptyState(icon: LucideIcons.bookOpen, title: '选择要阅读的文章')
          : const Center(child: CircularProgressIndicator());
    }
    return ListenableBuilder(
      listenable: widget.preferences,
      builder: (_, _) {
        final preferences = widget.preferences.values;
        return SubscriptionArticle(
          detail: detail,
          extracted: _reader.extracted,
          extracting: _reader.extracting,
          serif: preferences?['documentFont'] == 'serif',
          wide: preferences?['documentWidth'] == 'wide',
          availableWidth: width,
          inlineLink: width < 450,
          onToggleContent: _extract,
          onOpenLink: _openLink,
          next: _reader.adjacent(1),
          loadingNext: _reader.loadingNext,
          nextPageError: _reader.nextPageError,
          onNext: _reader.hasNext && !_reader.loadingNext
              ? () => unawaited(_reader.step(1))
              : null,
        );
      },
    );
  }

  Widget _saveButton(
    BuildContext context,
    SubscriptionEntry entry,
    bool canWrite,
    double width,
  ) {
    final label = _reader.verifyingSave
        ? '正在核对…'
        : _reader.saving
        ? '正在存入…'
        : entry.captureTrashed
        ? '卡片在回收站'
        : entry.captureId != null
        ? '已存入'
        : '存入收集箱';
    final icon = entry.captureId != null
        ? LucideIcons.check
        : LucideIcons.inbox;
    if (width < 315 || MediaQuery.textScalerOf(context).scale(13) > 19) {
      return DaGlassCircleButton(
        key: const ValueKey('subscription-save'),
        tooltip: label,
        enableBlur: false,
        size: 38,
        icon: icon,
        onPressed: canWrite ? _saveOrOpen : null,
      );
    }
    return _capsuleButton(
      context,
      key: const ValueKey('subscription-save'),
      icon: icon,
      label: label,
      onPressed: canWrite ? _saveOrOpen : null,
    );
  }

  Widget _capsuleButton(
    BuildContext context, {
    Key? key,
    required IconData icon,
    required String label,
    VoidCallback? onPressed,
  }) => DaGlassCapsule(
    key: key,
    material: DaGlassMaterial.chrome,
    enableBlur: false,
    child: TextButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 15),
      label: Text(label),
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 38),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        foregroundColor: context.da.ink,
      ),
    ),
  );
}

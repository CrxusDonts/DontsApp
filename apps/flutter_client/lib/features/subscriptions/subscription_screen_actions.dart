part of 'subscriptions_screen.dart';

extension _SubscriptionActions on SubscriptionsScreenState {
  Future<void> _attempt(
    Future<void> Function() operation,
    String failure,
  ) async {
    try {
      await operation();
    } on Exception catch (error) {
      if (mounted && _reader.active) {
        showDaToast(
          context,
          subscriptionError(error, failure),
          tone: DaStatusTone.danger,
        );
      }
    }
  }

  Future<T?> _modal<T>(Future<T?> Function() show) async {
    if (_hasModal) return null;
    _hasModal = true;
    try {
      return await show();
    } finally {
      _hasModal = false;
    }
  }

  void _open(String id) {
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(_reader.open(id));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _readerFocus.requestFocus();
    });
  }

  Future<void> _add({String initialUrl = ''}) async {
    final source = await _modal(
      () => showAddSubscription(context, _reader, initialUrl: initialUrl),
    );
    if (!mounted || !_reader.active || source == null) return;
    _feedAddress.clear();
    await _reader.setRange(
      source: source.scope,
      filter: SubscriptionView.unread,
    );
    await _reader.loadList(preserveDepth: true);
  }

  Future<void> _selectSource() async {
    final selected = await _modal(
      () => showSubscriptionScope(context, _reader.overview, _reader.scope),
    );
    if (!mounted || selected == null) return;
    unawaited(_reader.setRange(source: selected));
  }

  Future<void> _manage() async {
    await _modal(() => showSubscriptionManagement(context, _reader));
  }

  Future<void> _opml() async {
    await _modal(() => showSubscriptionOpml(context, _reader));
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 280), () {
      if (mounted && _reader.active) {
        unawaited(_reader.setSearchQuery(value));
      }
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchQueryController.clear();
    if (_reader.active) {
      unawaited(_reader.setSearchQuery(''));
    }
  }

  Future<void> _refresh() async {
    await _attempt(() async {
      // An archived source can be browsed but has no refresh job.
      if (_reader.scope.archived) {
        await _reader.sync();
        return;
      }
      await _reader.refreshSource(_reader.scope.sourceId);
    }, '无法刷新订阅，请重试。');
  }

  Future<void> _bulkRead() async {
    if (_batchPending || !_reader.active) return;
    _batchPending = true;
    final range = _reader.scope;
    final filter = _reader.view;
    final title = _reader.overview.title(range);
    try {
      await _attempt(() async {
        final batch = await _reader.api.previewBatch(
          range,
          filter,
          query: _reader.searchQuery.isEmpty ? null : _reader.searchQuery,
        );
        if (!mounted || !_reader.active) return;
        if (batch.count == 0) {
          showDaToast(context, '当前范围没有未读文章。');
          return;
        }
        final confirmed = await _modal(
          () => showDaDialog<bool>(
            context: context,
            builder: (dialogContext) => ensureDaShadTheme(
              dialogContext,
              child: ShadDialog.alert(
                title: const Text('全部标为已读'),
                description: Text(
                  '将「$title · ${filter.label}」当前的 ${batch.count} 篇未读文章标为已读。',
                ),
                actions: [
                  ShadButton.outline(
                    size: ShadButtonSize.sm,
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: const Text('取消'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    style: FilledButton.styleFrom(
                      backgroundColor: dialogContext.da.glow,
                      foregroundColor: dialogContext.da.onGlow,
                      shape: RoundedRectangleBorder(
                        borderRadius: dialogContext.da.borderRadiusFull,
                      ),
                    ),
                    child: const Text('标为已读'),
                  ),
                ],
              ),
            ),
          ),
        );
        if (confirmed != true || !mounted || !_reader.active) return;
        final count = await _reader.api.applyBatch(batch.id);
        await _reader.reloadAfterBatch();
        if (!mounted || !_reader.active) return;
        showDaToast(
          context,
          '已将 $count 篇文章标为已读',
          duration: const Duration(seconds: 8),
          actionLabel: '撤销',
          onAction: () => unawaited(
            _attempt(() async {
              if (!_reader.active) return;
              final restored = await _reader.api.undoBatch(batch.id);
              await _reader.reloadAfterBatch();
              if (mounted && _reader.active) {
                showDaToast(context, '已恢复 $restored 篇未读文章');
              }
            }, '无法撤销，请重试。'),
          ),
        );
      }, '无法标记已读，请重试。');
    } finally {
      _batchPending = false;
    }
  }

  Future<void> _setRead(bool read) =>
      _attempt(() => _reader.updateEntry(read: read), '无法更新已读状态，请重试。');

  Future<void> _setStar(bool starred) =>
      _attempt(() => _reader.updateEntry(starred: starred), '无法更新星标，请重试。');

  Future<void> _extract() async {
    if (_reader.extracted) {
      _reader.showFeedContent();
      return;
    }
    await _attempt(_reader.extractArticle, '提取正文失败，可继续阅读订阅内容。');
  }

  Future<void> _saveOrOpen() async {
    final detail = _reader.detail;
    if (detail == null) return;
    final entry = detail.entry;
    final extracted = _reader.extracted;
    if (entry.captureId case final id?) {
      widget.onOpenCapture(id, trashed: entry.captureTrashed);
      return;
    }
    if (!extracted && detail.kind == SubscriptionContentKind.summary) {
      final confirmed = await _modal(
        () => showDaDialog<bool>(
          context: context,
          builder: (dialogContext) => ensureDaShadTheme(
            dialogContext,
            child: ShadDialog.alert(
              title: const Text('存入来源摘要'),
              description: Text(
                entry.url == null ? '现有摘要将作为文字卡片保存。' : '卡片会保留标题、来源和现有摘要。',
              ),
              actions: [
                ShadButton.outline(
                  size: ShadButtonSize.sm,
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: dialogContext.da.glow,
                    foregroundColor: dialogContext.da.onGlow,
                    shape: RoundedRectangleBorder(
                      borderRadius: dialogContext.da.borderRadiusFull,
                    ),
                  ),
                  child: const Text('存入收集箱'),
                ),
              ],
            ),
          ),
        ),
      );
      if (confirmed != true || !mounted || !_reader.active) return;
    }
    String? excerpt;
    Future<String?> chooseExcerpt() => _modal(
      () => promptSubscriptionExcerpt(
        context,
        extracted ? detail.extractedMarkdown ?? '' : detail.markdown,
      ),
    );
    bool sameContent() =>
        _reader.detail?.entry.id == entry.id &&
        _reader.detail?.version == detail.version &&
        _reader.extracted == extracted;
    if (detail.needsExcerpt(extracted)) {
      excerpt = await chooseExcerpt();
      if (excerpt == null || !mounted || !sameContent()) return;
    }
    await _attempt(() async {
      if (!sameContent()) return;
      SubscriptionSaved? saved;
      try {
        saved = await _reader.saveArticle(excerpt: excerpt);
      } on ApiException catch (error) {
        if (error.code != 'subscription_excerpt_required' ||
            !mounted ||
            !sameContent()) {
          rethrow;
        }
        excerpt = await chooseExcerpt();
        if (excerpt == null || !mounted || !sameContent()) return;
        saved = await _reader.saveArticle(excerpt: excerpt);
      }
      if (!mounted || !_reader.active || saved == null) return;
      final receipt = saved;
      final quote =
          excerpt != null ||
          (!extracted && detail.kind == SubscriptionContentKind.summary);
      final message = switch ((receipt.trashed, quote, entry.url != null)) {
        (true, _, _) => '卡片在回收站',
        (false, true, true) => '已存入摘录',
        (false, true, false) => '已存入摘录 · 文字卡片',
        (false, false, false) => '已存入文字卡片',
        (false, false, true) => '已存入收集箱',
      };
      showDaToast(
        context,
        message,
        tone: DaStatusTone.success,
        actionLabel: receipt.trashed ? '去恢复' : '查看',
        onAction: () =>
            widget.onOpenCapture(receipt.captureId, trashed: receipt.trashed),
      );
    }, '无法确认是否存入收集箱，请重试。');
  }

  Future<void> _openLink(Uri url) async {
    if (subscriptionHttpUri(url.toString()) == null) return;
    await _attempt(() async {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw const ApiException(message: '无法打开原文链接。');
      }
    }, '无法打开原文链接。');
  }

  KeyEventResult _shortcuts(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent ||
        _hasModal ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed ||
        keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final editing = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    if (editing != null && !editing.widget.readOnly) {
      return KeyEventResult.ignored;
    }
    final entry = _reader.detail?.entry;
    if (entry == null) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.keyJ:
        unawaited(_reader.step(1));
      case LogicalKeyboardKey.keyK:
        unawaited(_reader.step(-1));
      case LogicalKeyboardKey.keyM:
        unawaited(_setRead(!entry.read));
      case LogicalKeyboardKey.keyS:
        unawaited(_setStar(!entry.starred));
      case LogicalKeyboardKey.keyE:
        if (_reader.detail?.extractedMarkdown != null ||
            (entry.url != null &&
                _reader.detail?.kind != SubscriptionContentKind.body)) {
          unawaited(_extract());
        } else {
          return KeyEventResult.ignored;
        }
      case LogicalKeyboardKey.keyC:
        unawaited(_saveOrOpen());
      case LogicalKeyboardKey.keyO:
        if (entry.url case final url?) {
          unawaited(_openLink(url));
        } else {
          return KeyEventResult.ignored;
        }
      case LogicalKeyboardKey.keyF:
        if (workspaceViewportModeOf(context) != WorkspaceViewportMode.desktop) {
          return KeyEventResult.ignored;
        }
        _updateFocus(!_focusMode);
      case LogicalKeyboardKey.escape:
        if (!handleBack()) return KeyEventResult.ignored;
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }
}

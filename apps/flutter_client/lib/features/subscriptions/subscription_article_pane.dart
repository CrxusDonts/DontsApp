part of 'subscriptions_screen.dart';

enum _ArticleAction { read, extract, font, width, previous, next }

extension _SubscriptionArticlePane on SubscriptionsScreenState {
  Widget _buildArticlePane(
    BuildContext context, {
    required double width,
    required bool single,
    required bool supportFocus,
  }) {
    final da = context.da;
    final entry = _reader.detail?.entry;
    final canMutate = entry != null && !_reader.saving && !_reader.extracting;
    final hasNext = _reader.hasNext && !_reader.loadingNext;
    final hasPrevious = _reader.adjacent(-1) != null;
    final tight = width < 450;
    final buttonSize = daControlExtent(context, single ? 44 : 34);
    final iconSize = single ? 17.0 : 15.5;

    final showLink = !tight && entry?.url != null;
    final spacing = tight ? 4.0 : 6.0;
    // Reserve the read, star and menu actions plus optional link/focus buttons.
    final icons = 3 + (showLink ? 1 : 0) + (supportFocus ? 1 : 0);
    Widget toolbarActions(double saveWidth) => Wrap(
      spacing: spacing,
      runSpacing: 4,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (entry != null) ...[
          DaIconButton(
            key: const ValueKey('subscription-read-toggle'),
            tooltip: entry.read ? '标为未读 (M)' : '标为已读 (M)',
            size: buttonSize,
            iconSize: iconSize,
            selected: entry.read,
            icon: entry.read ? LucideIcons.circle : LucideIcons.checkCheck,
            onPressed: canMutate ? () => _setRead(!entry.read) : null,
          ),
          DaIconButton(
            key: const ValueKey('subscription-star'),
            tooltip: entry.starred ? '取消星标 (S)' : '添加星标 (S)',
            size: buttonSize,
            iconSize: iconSize,
            icon: LucideIcons.star,
            selected: entry.starred,
            onPressed: canMutate ? () => _setStar(!entry.starred) : null,
          ),
          _saveButton(context, entry, canMutate, saveWidth, buttonSize),
        ],
        if (showLink)
          DaIconButton(
            tooltip: '打开原文',
            icon: LucideIcons.externalLink,
            size: buttonSize,
            iconSize: iconSize,
            onPressed: () => _openLink(entry!.url!),
          ),
        if (supportFocus && entry != null)
          DaIconButton(
            tooltip: _focusMode ? '退出专注阅读 (Esc)' : '专注阅读 (F)',
            selected: _focusMode,
            icon: _focusMode ? LucideIcons.minimize2 : LucideIcons.maximize2,
            size: buttonSize,
            iconSize: iconSize,
            onPressed: () => _updateFocus(!_focusMode),
          ),
        if (entry != null)
          SizedBox.square(
            dimension: buttonSize,
            child: DaPopupMenuButton<_ArticleAction>(
              tooltip: '文章菜单',
              icon: Icon(LucideIcons.ellipsis, size: iconSize, color: da.ink2),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: da.borderRadiusRibbon,
                ),
                hoverColor: da.hover,
                minimumSize: Size.square(buttonSize),
                maximumSize: Size.square(buttonSize),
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
                  case _ArticleAction.extract:
                    unawaited(_extract());
                  case _ArticleAction.font:
                    final currentFont =
                        widget.preferences.values?['documentFont'];
                    unawaited(
                      widget.preferences.update(
                        'documentFont',
                        currentFont == 'serif' ? 'sans' : 'serif',
                      ),
                    );
                  case _ArticleAction.width:
                    final currentWidth =
                        widget.preferences.values?['documentWidth'];
                    unawaited(
                      widget.preferences.update(
                        'documentWidth',
                        currentWidth == 'wide' ? 'standard' : 'wide',
                      ),
                    );
                }
              },
              itemBuilder: (menuContext) {
                final prefs = widget.preferences.values;
                final isSerif = prefs?['documentFont'] == 'serif';
                final isWide = prefs?['documentWidth'] == 'wide';
                final canExtract =
                    _reader.detail?.extractedMarkdown != null ||
                    (entry.url != null &&
                        _reader.detail?.kind != SubscriptionContentKind.body);
                return [
                  daPopupMenuItem(
                    menuContext,
                    value: _ArticleAction.read,
                    enabled: canMutate,
                    selected: entry.read,
                    icon: entry.read ? LucideIcons.circle : LucideIcons.check,
                    label: entry.read ? '标为未读' : '标为已读',
                  ),
                  if (canExtract)
                    daPopupMenuItem(
                      menuContext,
                      value: _ArticleAction.extract,
                      enabled: !_reader.extracting,
                      icon: LucideIcons.fileText,
                      label: _reader.extracted ? '切回订阅内容' : '提取正文',
                    ),
                  daPopupMenuDivider(menuContext),
                  daPopupMenuItem(
                    menuContext,
                    value: _ArticleAction.font,
                    icon: LucideIcons.type,
                    label: isSerif ? '切换无衬线字体' : '切换衬线字体',
                  ),
                  if (!single)
                    daPopupMenuItem(
                      menuContext,
                      value: _ArticleAction.width,
                      icon: LucideIcons.moveHorizontal,
                      label: isWide ? '切换标准版心' : '切换宽幅版心',
                    ),
                  if (single || tight || _focusMode) ...[
                    daPopupMenuDivider(menuContext),
                    daPopupMenuItem(
                      menuContext,
                      value: _ArticleAction.previous,
                      enabled: hasPrevious,
                      icon: LucideIcons.chevronLeft,
                      label: '上一篇',
                    ),
                    daPopupMenuItem(
                      menuContext,
                      value: _ArticleAction.next,
                      enabled: hasNext,
                      icon: LucideIcons.chevronRight,
                      label: '下一篇',
                    ),
                  ],
                ];
              },
            ),
          ),
      ],
    );

    final headerBar = WindowDragArea(
      controller: _chromeController,
      child: Container(
        constraints: BoxConstraints(minHeight: kMacTitlebarHeight + 4),
        padding: EdgeInsets.symmetric(
          horizontal: _focusMode ? 12 : 14,
          vertical: 6,
        ),
        decoration: _focusMode
            ? null
            : BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: da.hairline, width: 0.5),
                ),
              ),
        child: Row(
          children: [
            if (_focusMode)
              MacTrafficLightSpacer(controller: _chromeController),
            if (single &&
                !_focusMode &&
                (width < 350 ||
                    MediaQuery.textScalerOf(context).scale(14) > 20))
              DaIconButton(
                tooltip: '返回列表',
                icon: LucideIcons.chevronLeft,
                size: buttonSize,
                iconSize: iconSize,
                onPressed: _reader.closeArticle,
              )
            else if (single && !_focusMode)
              _capsuleButton(
                context,
                height: buttonSize,
                icon: LucideIcons.chevronLeft,
                label: '列表',
                onPressed: _reader.closeArticle,
              )
            else if (!_focusMode && !tight)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DaIconButton(
                    tooltip: '上一篇 (K)',
                    icon: LucideIcons.chevronLeft,
                    onPressed: hasPrevious ? () => _reader.step(-1) : null,
                    size: buttonSize,
                    iconSize: iconSize,
                  ),
                  const SizedBox(width: 8),
                  DaIconButton(
                    tooltip: '下一篇 (J)',
                    icon: LucideIcons.chevronRight,
                    onPressed: hasNext ? () => _reader.step(1) : null,
                    size: buttonSize,
                    iconSize: iconSize,
                  ),
                ],
              ),
            const SizedBox(width: 8),
            Expanded(
              child: LayoutBuilder(
                builder: (_, bar) => toolbarActions(
                  bar.maxWidth - icons * (buttonSize + spacing),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (_focusMode) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          headerBar,
          Expanded(
            child: DaGlassPanel.reading(
              key: const ValueKey('subscription-article-pane'),
              child: _articleContent(width),
            ),
          ),
        ],
      );
    }

    return DaGlassPanel.reading(
      key: const ValueKey('subscription-article-pane'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DaAnimatedDisclosure(
            expanded: _reader.selection != null,
            child: headerBar,
          ),
          Expanded(child: _articleContent(width)),
        ],
      ),
    );
  }

  Widget _articleContent(double width) {
    final selectedId = _reader.selection;
    final list = _reader.listEntries;
    final index = selectedId == null
        ? -1
        : list.indexWhere((row) => row.id == selectedId);
    final selectedTitle = index >= 0 ? list[index].title : null;

    Widget content;
    if (_reader.detailError case final error?) {
      content = _listNotice(
        DaEmptyState(
          icon: LucideIcons.circleAlert,
          title: '无法打开文章',
          description: error,
          action: ShadButton.outline(
            size: ShadButtonSize.sm,
            onPressed: _reader.retryArticle,
            child: const Text('重新打开'),
          ),
        ),
      );
    } else if (_reader.detail case final detail?) {
      content = ListenableBuilder(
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
    } else if (selectedId == null) {
      content = const DaEmptyState(
        icon: LucideIcons.bookOpen,
        title: '选择要阅读的文章',
      );
    } else {
      content = SingleChildScrollView(
        child: DaDetailLoading(label: '正在加载文章…', title: selectedTitle),
      );
    }

    return SubscriptionArticleTransition(
      id: selectedId,
      index: index,
      child: content,
    );
  }

  Widget _saveButton(
    BuildContext context,
    SubscriptionEntry entry,
    bool canMutate,
    double availableWidth,
    double height,
  ) {
    final busy = _reader.saving || _reader.verifyingSave;
    final busyLabel = _reader.verifyingSave ? '正在核对…' : '正在存入…';
    final label = entry.captureTrashed
        ? '卡片在回收站'
        : entry.captureId != null
        ? '已存入'
        : '存入收集箱';
    final icon = entry.captureId != null
        ? LucideIcons.check
        : LucideIcons.inbox;
    final size = MediaQuery.textScalerOf(context).scale(13);
    // The capsule needs its horizontal padding, icon, gap and border as well as the label.
    if (availableWidth < 48 + size * label.length || size > 19) {
      return DaIconButton(
        key: const ValueKey('subscription-save'),
        tooltip: busy ? busyLabel : label,
        size: height,
        iconSize: 16,
        onPressed: canMutate ? _saveOrOpen : null,
        icon: icon,
        busy: busy,
      );
    }
    return _capsuleButton(
      context,
      key: const ValueKey('subscription-save'),
      height: height,
      icon: icon,
      label: label,
      busy: busy,
      busyLabel: busyLabel,
      onPressed: canMutate ? _saveOrOpen : null,
    );
  }

  Widget _capsuleButton(
    BuildContext context, {
    Key? key,
    required double height,
    required IconData icon,
    required String label,
    bool busy = false,
    String? busyLabel,
    VoidCallback? onPressed,
  }) => DaGlassCapsule(
    key: key,
    material: DaGlassMaterial.chrome,
    height: height,
    child: TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: Size(0, height),
        maximumSize: Size(double.infinity, height),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        foregroundColor: context.da.ink,
      ),
      child: DaBusyLabel(
        busy: busy,
        label: label,
        busyLabel: busyLabel ?? label,
        leading: Icon(icon, size: 15),
        style: context.da.uiTextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: onPressed == null ? context.da.ink3 : context.da.ink,
        ),
      ),
    ),
  );
}

class _SinglePaneTransitionStack extends StatelessWidget {
  const _SinglePaneTransitionStack({
    required this.left,
    required this.width,
    required this.showArticle,
    required this.coverList,
    required this.listPane,
    required this.articlePane,
  });

  final double left;
  final double width;
  final bool showArticle;
  final bool coverList;
  final Widget listPane;
  final Widget articlePane;

  @override
  Widget build(BuildContext context) {
    final reduced = DaMotion.isReduced(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: left,
          top: 0,
          bottom: 0,
          width: width,
          child: DaPanelTransition(
            open: showArticle,
            builder: (context, progress, child) {
              final hideList = coverList && (reduced || progress >= 0.999);
              return Visibility(
                visible: !hideList,
                maintainState: true,
                child: ExcludeFocus(
                  excluding: coverList,
                  child: ExcludeSemantics(
                    excluding: coverList,
                    child: AbsorbPointer(absorbing: coverList, child: child!),
                  ),
                ),
              );
            },
            child: listPane,
          ),
        ),
        Positioned(
          left: left,
          top: 0,
          bottom: 0,
          width: width,
          child: DaPanelTransition(
            open: showArticle,
            builder: (context, progress, child) {
              if (progress <= 0.001 && !showArticle) {
                return const SizedBox.shrink();
              }
              final t = progress.clamp(0.0, 1.0);
              return ExcludeFocus(
                excluding: !showArticle,
                child: ExcludeSemantics(
                  excluding: !showArticle,
                  child: IgnorePointer(
                    ignoring: !showArticle,
                    child: reduced
                        ? child!
                        : Opacity(
                            opacity: t,
                            child: Transform.translate(
                              offset: Offset((1 - t) * 20, 0),
                              child: child,
                            ),
                          ),
                  ),
                ),
              );
            },
            child: articlePane,
          ),
        ),
      ],
    );
  }
}

part of 'documents_screen.dart';

extension _DocumentsScreenBody on DocumentsScreenState {
  Widget _buildDocumentEditorPane(
    DocumentSession s, {
    required List<Map<String, dynamic>> visibleAncestors,
    required bool compact,
    required bool mobileSlimMode,
    required bool foldableWide,
  }) => DocumentEditorPane(
    api: widget.api,
    documentId: widget.documentId!,
    initialBlockId: widget.initialBlockId,
    session: s,
    editorController: editorController,
    visibleAncestors: visibleAncestors,
    focusMode: _focusMode,
    showTrafficLightSpacer:
        WorkspaceSidebarChromeScope.isCollapsedOf(context) ||
        (widget.hideSidebar && widget.sidebarHeader != null),
    outlineOpen: _outlineOpen,
    compact: compact,
    mobileSlimMode: mobileSlimMode,
    onBack: mobileSlimMode ? () => unawaited(_handleMobileBack()) : null,
    foldableWide: foldableWide,
    treePaneOpen: !_foldablePaneCollapsed,
    onToggleTreePane: foldableWide
        ? () => _updateState(
            () => _foldablePaneCollapsed = !_foldablePaneCollapsed,
          )
        : null,
    favorite: _favorite,
    moreMenuController: _moreMenuController,
    canFindReplace: _canFindReplace,
    onToggleFocusMode: (value) {
      _updateState(() => _focusMode = value);
      _syncSidebarSlot();
      _syncMobileNavSlot();
    },
    onToggleOutline: () => _updateState(() => _outlineOpen = !_outlineOpen),
    onNavigate: _navigate,
    onResolveConflict: () => _editor.resolveConflict(s),
    onOpenAgent: () => widget.onOpenAgent(widget.documentId!),
    onHistory: _history,
    onExportPage: () => _exportPage(s),
    onExportMarkdown: _exportMarkdown,
    onMove: () => _move(s.id),
    onCopyPageLink: () => _copyPageLink(s.id),
    onOpenFindReplace: () {
      if (session == s) unawaited(openFindReplace());
    },
    onShowShortcuts: () {
      if (session == s && !s.composing) {
        unawaited(showKeyboardShortcuts(context));
      }
    },
    onAttachments: _attachments,
    onBacklinks: _backlinks,
    onShareDocument: () {
      final id = widget.documentId;
      if (id == null) return;
      unawaited(_shareDocumentById(id, s.current.title));
    },
    onOpenBlog: widget.onOpenBlog == null
        ? null
        : () async {
            if (await canLeave(keepLocked: true) && mounted) {
              widget.onOpenBlog?.call(widget.documentId!);
            }
          },
    onTrashCurrent: _trashCurrent,
    onComposingChanged: _editor.compositionChanged,
    onAvailabilityChanged: (available) {
      if (available && session == s && _focusCreatedDocument == s.id) {
        _focusCreatedDocument = null;
        unawaited(editorController.focusTitle());
      }
      if (mounted) _updateState(() {});
    },
    onAskAgent: widget.onAskAgentSelection == null
        ? null
        : (excerpt) => widget.onAskAgentSelection!(s.id, excerpt),
    onAskAgentDiagram: widget.onAskAgentDiagram == null
        ? null
        : (id) => _askAgentDiagram(s, id),
    onInternalLink: (id, block) => _navigate(id, blockId: block),
    onPeekInternalLink: _peekReference,
    onCopyBlockLink: (blockId) =>
        _copyPageLink(s.id, blockId: blockId, linkedDocument: s),
    onActiveHeadingChanged: (blockId) {
      if (mounted && _activeOutlineBlockId != blockId) {
        _updateState(() => _activeOutlineBlockId = blockId);
      }
    },
  );

  Widget _buildScreenBody({
    required DocumentSession? session,
    required List<Map<String, dynamic>> visibleAncestors,
    required bool compact,
    required bool isMobileSinglePane,
    required bool isFoldableWide,
  }) {
    Widget buildErrorBanner() => DocumentInlineAlert(
      message: error!,
      destructive: true,
      actions: [
        ShadButton.outline(
          size: ShadButtonSize.sm,
          onPressed: () {
            _tree.refresh();
            if (this.session == null) _open();
          },
          child: const Text('重试'),
        ),
      ],
    );

    Widget buildEditor(DocumentSession current) => _buildDocumentEditorPane(
      current,
      visibleAncestors: visibleAncestors,
      compact: compact,
      mobileSlimMode: isMobileSinglePane,
      foldableWide: isFoldableWide,
    );

    Widget buildCanvas(Widget emptySlot) => ColoredBox(
      key: const ValueKey('writing-canvas'),
      color: Colors.transparent,
      child: Column(
        children: [
          if (error != null) buildErrorBanner(),
          if (loading)
            const Expanded(
              key: ValueKey('documents-loading-slot'),
              child: DocumentLoadingSkeleton(),
            )
          else if (session != null)
            Expanded(child: buildEditor(session))
          else
            emptySlot,
        ],
      ),
    );

    if (isMobileSinglePane) {
      return buildCanvas(
        Expanded(
          key: const ValueKey('mobile-documents-hub-slot'),
          child: MobileDocumentsHub(
            api: widget.api,
            tree: _tree,
            navigation: _navigation,
            creating: _creating,
            mobileTopBar: widget.mobileTopBar,
            initialTab: widget.showAllDocuments
                ? MobileDocumentsTab.all
                : _mobileTab,
            onTabChanged: (tab) => _mobileTab = tab,
            onOpenDocument: _navigate,
            onCreate: (parentId) => _create(parentId: parentId),
            onMove: _move,
            onCopyLink: _copyPageLink,
            onShare: (item) => _shareDocumentById(item.id, item.title),
            onTrashDocument: _trashDocumentById,
            onImportMarkdown: _importMarkdown,
            onImportHtml: _importHtml,
            onOpenTrash: _trash,
            onPeekDocument: _peekReference,
            onSearchWorkspace: widget.onSearchWorkspace,
          ),
        ),
      );
    }

    if (isFoldableWide) {
      final Widget emptySlot = widget.showAllDocuments
          ? Expanded(
              key: const ValueKey('all-documents-slot'),
              child: AllDocumentsView(
                api: widget.api,
                tree: _tree.nodes,
                onOpenDocument: _navigate,
                onPeekDocument: _peekReference,
                onCreate: _create,
              ),
            )
          : Expanded(
              child: FoldableDocumentsEmptyPane(
                navigation: _navigation,
                treeNodes: _tree.nodes,
                treePaneOpen: !_foldablePaneCollapsed,
                creating: _creating,
                onToggleTreePane: () => _updateState(
                  () => _foldablePaneCollapsed = !_foldablePaneCollapsed,
                ),
                onOpenDocument: _navigate,
                onCreate: _create,
              ),
            );
      return FoldableDocumentsSplitPane(
        tree: _tree,
        navigation: _navigation,
        selectedDocumentId: widget.documentId,
        creating: _creating,
        collapsed: _foldablePaneCollapsed,
        focusMode: _focusMode,
        onOpenDocument: _navigate,
        onCreate: (parentId) => _create(parentId: parentId),
        onMove: _move,
        onCopyLink: _copyPageLink,
        onShare: (item) => _shareDocumentById(item.id, item.title),
        onTrashDocument: _trashDocumentById,
        rightPane: buildCanvas(emptySlot),
      );
    }

    final Widget emptySlot = widget.showAllDocuments
        ? Expanded(
            key: const ValueKey('all-documents-slot'),
            child: AllDocumentsView(
              api: widget.api,
              tree: _tree.nodes,
              onOpenDocument: _navigate,
              onPeekDocument: _peekReference,
              onCreate: _create,
            ),
          )
        : Expanded(
            key: ValueKey((
              'workspace-home-slot',
              widget.api,
              _currentAccount(),
            )),
            child: WorkspaceHome(
              key: ValueKey((widget.api, _currentAccount())),
              api: widget.api,
              authenticatedScope: widget.authenticatedScope,
              username: widget.workspaceUsername,
              onSearch: widget.onSearchWorkspace,
              onAskAgent: widget.onAskAgentHome,
              onOpenAgentConversation: widget.onOpenAgentConversation,
              onCreate: _create,
              onImport: _importMarkdown,
              onImportHtml: _importHtml,
              onOpenDocument: _navigate,
              onQuickCapture: widget.onQuickCapture,
              onOpenCaptures: widget.onOpenCaptures,
              onShowAllDocuments: widget.onShowAllDocuments == null
                  ? null
                  : () {
                      WorkspaceMobileDrawerScope.maybeOf(context)
                          ?.closeDrawer();
                      widget.onShowAllDocuments!();
                    },
              onOpenCapture: widget.onOpenCapture,
              onCaptureCountChanged: widget.onCaptureCountChanged,
            ),
          );
    return buildCanvas(emptySlot);
  }
}

part of 'agent_screen.dart';

extension _AgentScreenActions on _AgentScreenState {
  Future<void> _openInitialConversation(String id) async {
    if (!await _navigation.select(id) && mounted && vm.id == null) {
      _navigation.activateDraft();
    }
  }

  List<String> get _effectiveCaptureIds {
    final seen = <String>{};
    return [
      if (config.captureId case final id? when id.isNotEmpty)
        if (seen.add(id)) id,
      for (final id in config.captureIds)
        if (id.isNotEmpty && seen.add(id)) id,
    ];
  }

  String? get _singleCaptureId {
    final ids = _effectiveCaptureIds;
    return ids.length == 1 ? ids.single : null;
  }

  void _seedInitialCaptures() {
    final ids = _effectiveCaptureIds;
    if (ids.length <= 1) return;
    final owner = _navigation.account();
    for (final id in ids.take(5)) {
      _draft.captures.putIfAbsent(id, () => '收集卡片');
      unawaited(_loadInitialCaptureTitle(id, owner));
    }
  }

  Future<void> _loadInitialCaptureTitle(String id, Object? owner) async {
    try {
      final raw = await config.api.get(
        '/api/v1/captures/${Uri.encodeComponent(id)}',
      );
      if (!mounted ||
          _navigation.account() != owner ||
          vm.id != null ||
          !_draft.captures.containsKey(id)) {
        return;
      }
      final card = agentMap(raw);
      if (card.isEmpty) return;
      final title =
          '${card['displayTitle'] ?? card['title'] ?? card['rawText'] ?? ''}'
              .trim();
      if (title.isEmpty || _draft.captures[id] == title) return;
      _updateState(() => _draft.captures[id] = title);
    } catch (_) {
      // Keep fallback label when capture metadata fetch fails.
    }
  }

  void _setLocation(AgentLocation location) {
    if (!mounted) return;
    _updateState(() => _location = location);
    _syncSidebarSlot();
    if (config.location != location) config.onLocationChanged?.call(location);
  }

  Future<void> _go(AgentLocation location) async {
    final transition = ++_transition;
    bool accepted = true;
    if (location.view == AgentView.conversation &&
        location.conversation != null) {
      accepted = await _navigation.select(location.conversation!);
    } else if (location.view == AgentView.draft ||
        location.view == AgentView.home) {
      accepted = _navigation.startNew();
    }
    if (!mounted || transition != _transition) return;
    if (!accepted) {
      if (config.location != _location) {
        config.onLocationChanged?.call(_location);
      }
      return;
    }
    _composer.dismissQuickMenu();
    FocusManager.instance.primaryFocus?.unfocus();
    _setLocation(location);
    if (_composesNew) _focusNewComposer();
  }

  void _focusNewComposer() {
    if (config.onClose != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_composesNew) return;
      final isTouchOrCompact =
          agentIsTouchMobile(context, isMobileOverride: config.isMobile) ||
          agentIsCompactMobile(context, isMobileOverride: config.isMobile);
      if (!isTouchOrCompact && _desktopInput) {
        _composer.focus.requestFocus();
      }
    });
  }

  bool get _desktopInput => const {
    TargetPlatform.macOS,
    TargetPlatform.windows,
    TargetPlatform.linux,
  }.contains(Theme.of(context).platform);

  void _openScheduledTask(String id) {
    if (vm.id case final conversation?) {
      unawaited(
        _go(
          agentLocation(
            AgentView.conversation,
            conversation: conversation,
            task: id,
          ),
        ),
      );
    }
  }

  void _selectConversation(String id) =>
      unawaited(_go(agentLocation(AgentView.conversation, conversation: id)));

  void _newDraft() {
    if (_isLocal && config.localAgent != null) {
      unawaited(_visitLocal());
      return;
    }
    final mobileStandalone =
        config.onClose == null &&
        (agentIsCompactMobile(context, isMobileOverride: config.isMobile) ||
            agentIsTouchMobile(context, isMobileOverride: config.isMobile));
    if ((mobileStandalone || config.localAgent != null) && !_hasPresetContext) {
      unawaited(_go(agentLocation(AgentView.home)));
      return;
    }
    unawaited(_go(agentLocation(AgentView.draft)));
  }

  void _scheduleWorkflow() {
    final workflow = config.workflow;
    if (workflow == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(workflow, config.workflow)) {
        _composerRequests.selectWorkflow(workflow);
      }
    });
  }

  void _showNotice(String message) => showDaToast(context, message);

  void _scheduleExcerpt() {
    final excerpt = config.excerpt;
    if (excerpt == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(config.excerpt, excerpt)) {
        _composerRequests.attachExcerpt(excerpt);
      }
    });
  }

  Future<void> _renameConversation(BuildContext context) async {
    final id = vm.id;
    final owner = config.authenticatedScope?.call();
    if (id == null || !_navigation.matchesScope(id, owner)) return;
    await showAgentConversationTitleDialog(
      context,
      title: '${vm.snapshot?.conversation['title'] ?? ''}',
      save: (title) async {
        if (!_navigation.matchesScope(id, owner)) {
          throw StateError('会话已切换');
        }
        await vm.renameConversation(id, title);
      },
    );
  }

  Future<void> _deleteConversation(
    BuildContext context, {
    String? conversationId,
    String? title,
  }) async {
    final targetId = conversationId ?? vm.id;
    final owner = _navigation.account();
    if (targetId == null || targetId.isEmpty) return;
    final resolvedTitle =
        (title ??
                vm.conversations
                    .where((item) => item['id'] == targetId)
                    .map((item) => '${item['title'] ?? ''}')
                    .firstOrNull ??
                vm.snapshot?.conversation['title'] ??
                '')
            .toString();
    final wasCurrent = vm.id == targetId;
    final deleted = await deleteAgentConversationWithConfirm(
      context,
      controller: vm,
      conversationId: targetId,
      title: resolvedTitle,
    );
    if (!deleted || !mounted || owner != _navigation.account()) return;
    _composer.dismissQuickMenu();
    if (wasCurrent && !_isLocal) {
      _newDraft();
    } else {
      _syncSidebarSlot();
      _refresh();
    }
  }

  Future<Map<String, dynamic>?> _compactConversation({String? instruction}) {
    final id = vm.id;
    final owner = config.authenticatedScope?.call();
    if (id == null || !_navigation.matchesScope(id, owner)) {
      throw StateError('会话已切换');
    }
    return vm.compactConversation(instruction: instruction);
  }

  Widget _buildSidebarWidget({
    Widget? header,
    Widget? footer,
    bool? touchMode,
  }) {
    final history = _history;
    return AgentConversationList(
      key: const ValueKey('agent-sidebar-context'),
      conversations: history.items,
      loading: _loadingHistory,
      selectedId: history.selectedKey,
      searchController: _navigation.search,
      expandedGroups: _navigation.expandedGroups,
      collapsedSearchGroups: _navigation.collapsedSearchGroups,
      touchMode: touchMode,
      onCreateConversation: _newDraft,
      onSelectConversation: _openHistoryItem,
      onSchedules: () => _go(agentLocation(AgentView.schedules)),
      onSettings: () => unawaited(_openSettings()),
      schedulesSelected:
          _location.view == AgentView.schedules ||
          _location.view == AgentView.runs,
      onLocateAttention: _openHistoryItem,
      onDeleteConversation: _deleteHistoryItem,
      onSearchChanged: _navigation.searchChanged,
      onToggleGroup: _navigation.toggleGroup,
      header: header,
      footer: footer,
    );
  }

  void _syncSidebarSlot({bool force = false}) {
    final slot = _sidebarSlot;
    if (slot == null || config.onClose != null) return;
    final history = _history;
    final fingerprint = computeAgentSidebarFingerprint(
      conversations: history.items,
      loadingConversations: _loadingHistory,
      selectedId: history.selectedKey,
      view: _location.view,
      searchText: _navigation.search.text,
      expandedGroups: _navigation.expandedGroups,
      collapsedSearchGroups: _navigation.collapsedSearchGroups,
    );
    if (!force && fingerprint == _lastSidebarFingerprint) return;
    _lastSidebarFingerprint = fingerprint;
    _sidebarRevision++;
    slot.bind(
      '/agent',
      _sidebarSlotOwner,
      builder: (_) => AgentSoftTheme(
        child: _buildSidebarWidget(header: config.sidebarHeader),
      ),
      signature: _sidebarRevision,
    );
  }

  bool _canExpandToFullPage(BuildContext context) =>
      config.onOpenFullPage != null || GoRouter.maybeOf(context) != null;

  void _expandToFullPage(BuildContext context) {
    if (config.onOpenFullPage case final open?) {
      open();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    final query = <String, dynamic>{
      if (vm.id != null) 'conversation': vm.id! else 'view': 'new',
      if (config.documentId != null) 'document': config.documentId!,
      if (_effectiveCaptureIds.isNotEmpty) 'capture': _effectiveCaptureIds,
    };
    config.onClose?.call();
    router.go(
      Uri(
        path: '/agent',
        queryParameters: query.isEmpty ? null : query,
      ).toString(),
    );
  }

  void _openSchedulesFromOverview() {
    if (config.onClose != null) {
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        config.onClose?.call();
        router.go(agentLocationPath(agentLocation(AgentView.schedules)));
        return;
      }
    }
    unawaited(_go(agentLocation(AgentView.schedules)));
  }

  Future<void> _openSettings({AgentSettingsTab? initialTab}) async {
    final scope = _isLocal ? null : vm.id;
    if (initialTab == AgentSettingsTab.connections) {
      if (config.onOpenSettingsSection case final openSection?) {
        await openSection(scope, 'connections');
      } else {
        await showDaDialog<void>(
          context: context,
          builder: (_) => AgentSettings(
            api: config.api,
            conversationId: scope,
            initialTab: AgentSettingsTab.connections,
          ),
        );
      }
    } else if (initialTab == AgentSettingsTab.skills) {
      if (config.onOpenSettingsSection case final openSection?) {
        await openSection(scope, 'agent');
      } else if (config.onOpenSettings case final open?) {
        await open(scope);
      } else {
        await showDaDialog<void>(
          context: context,
          builder: (_) => AgentSettings(
            api: config.api,
            conversationId: scope,
            initialTab: AgentSettingsTab.skills,
          ),
        );
      }
    } else if (initialTab == AgentSettingsTab.memory) {
      if (config.onOpenSettingsSection case final openSection?) {
        await openSection(scope, 'memory');
      } else if (config.onOpenSettings case final open?) {
        await open(scope);
      } else {
        await showDaDialog<void>(
          context: context,
          builder: (_) => AgentSettings(
            api: config.api,
            conversationId: scope,
            initialTab: AgentSettingsTab.memory,
          ),
        );
      }
    } else if (config.onOpenSettings case final open?) {
      await open(scope);
    } else {
      await showDaDialog<void>(
        context: context,
        builder: (_) => AgentSettings(api: config.api, conversationId: scope),
      );
    }
    if (!mounted) return;
    final local = config.localAgent;
    if (local != null) {
      if (_isLocal) {
        await local.refreshModels();
      } else if (_composesNew) {
        await _model.loadHeroCatalog(refresh: true);
      }
    }
    if (!mounted) return;
    _composer.invalidateSkillCache();
    unawaited(vm.loadApprovalSettings());
    if (!_isLocal && vm.id != null) vm.loadModels();
  }

  void _closeWorkspace({bool restoreComposer = false}) {
    _workspacePane.close();
    if (restoreComposer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_workspacePane.isOpen) _composer.focus.requestFocus();
      });
    }
  }

  void _scrollToTask(String taskId) {
    final queued = agentWaitingQueue(vm.snapshot?.tasks ?? const []);
    final index = queued.indexWhere((task) => task['id'] == taskId);
    if (index < 0 || !_queueScroll.hasClients) {
      _streamController.scrollToTask(taskId);
      return;
    }
    final max = _queueScroll.position.maxScrollExtent;
    _queueScroll.jumpTo(
      (index * AgentWaitingQueue.rowHeight(context)).clamp(0.0, max),
    );
  }

  Future<void> _locateAttention(
    String conversationId,
    Map<String, dynamic> target,
  ) async {
    await _go(
      agentLocation(AgentView.conversation, conversation: conversationId),
    );
    if (mounted && vm.id == conversationId) {
      await _references.locateAttention(context, conversationId, target);
    }
  }

  Future<void> _openHistory() async {
    final owner = _navigation.account();
    final selection = await showAgentConversationHistory(context, vm);
    if (!mounted || selection == null || owner != _navigation.account()) return;
    if (selection.id == null) {
      _newDraft();
    } else if (selection.attention case final target?) {
      await _locateAttention(selection.id!, target);
    } else {
      _selectConversation(selection.id!);
    }
  }

  Future<void> _openDelegatedTask(String taskId, String childId) async {
    if (vm.id == null) return;
    if (config.onClose == null) {
      _workspacePane.openDelegatedTask(taskId, childId);
      return;
    }
    await _openTaskWorkspace(
      taskId,
      tab: AgentWorkspaceTab.subagents,
      delegatedTaskId: childId,
    );
  }

  void _appendPromptToDraft(String prompt, {bool closeModal = false}) {
    final value = _draft.input.value;
    if (!_navigation.editingCurrentDraft ||
        (value.composing.isValid && !value.composing.isCollapsed)) {
      _showNotice('请先完成当前输入，再填入草稿。');
      return;
    }
    final existing = value.text;
    final text = existing.isEmpty || existing == prompt
        ? prompt
        : '${value.text}\n\n$prompt';
    if ((_draft.excerpt?.quoteWith(text) ?? text).trim().length >
        agentGoalLimit) {
      _showNotice('填入内容会超过 18,000 字符上限，请缩短草稿。原稿已保留。');
      return;
    }
    _draft.input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    if (closeModal) {
      _closeWorkspace(restoreComposer: true);
    } else {
      _composer.focus.requestFocus();
    }
    _refresh();
  }

  void _retryLocalMessage(String operationId) {
    unawaited(vm.retryPendingSubmission(operationId));
  }

  Future<void> _discardLocalMessage(String operationId) async {
    await _submission.discardLocalSubmission(operationId);
    _refresh();
  }

  Future<void> _editLocalMessage(String operationId) async {
    final conversation = vm.id;
    final owner = _navigation.account();
    if (_draft.input.text.trim().isNotEmpty) {
      final confirmed = await showDaDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('覆盖当前草稿？'),
          content: const Text('当前输入框已有未发送草稿，是否用这条消息覆盖？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('覆盖'),
            ),
          ],
        ),
      );
      if (confirmed != true ||
          !mounted ||
          !_navigation.matchesScope(conversation, owner)) {
        return;
      }
    }
    await _submission.editLocalSubmission(operationId);
    _refresh();
  }
}

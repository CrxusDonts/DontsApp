part of 'agent_screen.dart';

/// One history and one new-conversation surface. Keep each host's draft,
/// pending submission, workspace grants and stream in its own controller.
extension _AgentExecution on _AgentScreenState {
  bool get _isLocal => _location.view == AgentView.local;

  bool get _hasPresetContext =>
      config.documentId != null ||
      _effectiveCaptureIds.isNotEmpty ||
      config.excerpt != null ||
      config.workflow != null;

  bool get _canChoosePlace =>
      config.localAgent != null &&
      _composesNew &&
      !_hasPresetContext &&
      vm.id == null &&
      vm.uncreatedMessage == null &&
      !vm.hasUnresolvedSubmission &&
      !_submission.preparing &&
      !_navigation.switching;

  void _attachLocal(LocalAgentController? local) {
    if (local == null || local.closed) return;
    // The Mac host survives navigation. Settings can change the default
    // through the app menu while this workspace is closed.
    if (local.models.catalog != null || local.models.failed) {
      unawaited(local.refreshModels());
    }
    local.addListener(_localChanged);
    // Listing this Mac must not resume a task, prompt for a grant or delay
    // cloud history. The selected conversation activates on entry.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || local != config.localAgent || local.closed) return;
      unawaited(local.browse());
    });
  }

  void _localChanged() {
    if (!mounted || config.localAgent?.closed == true) return;
    _syncSidebarSlot();
    if (!_usesShellSidebarSlot || _composesNew) _updateState(() {});
  }

  AgentWorkspaceHistory get _history {
    final local = config.localAgent;
    return AgentWorkspaceHistory(
      cloud: vm.conversations,
      local: local?.conversations,
      selected: _overview
          ? null
          : _isLocal
          ? local?.current.id
          : vm.id,
      localSelected: _isLocal,
    );
  }

  bool get _loadingHistory {
    final local = config.localAgent;
    return vm.loadingConversations ||
        (local != null && !local.browsed && local.busy);
  }

  void _openHistoryItem(String key, [Map<String, dynamic>? attention]) {
    final target = _history.targets[key];
    if (target == null) return;
    if (target.place == AgentExecutionPlace.local) {
      unawaited(_visitLocal(target.id));
    } else if (attention != null) {
      unawaited(_locateAttention(target.id, attention));
    } else {
      _selectConversation(target.id);
    }
  }

  Future<void> _deleteHistoryItem(
    String key,
    Map<String, dynamic> summary,
  ) async {
    final target = _history.targets[key];
    if (target == null) return;
    final title = '${summary['title'] ?? ''}';
    if (target.place == AgentExecutionPlace.cloud) {
      await _deleteConversation(
        context,
        conversationId: target.id,
        title: title,
      );
      return;
    }
    final local = config.localAgent;
    if (local == null || local.closed) return;
    final accepted = await whileLocalAgentOpen<bool>(
      local,
      (track) => confirmDeleteAgentConversationDialog(
        context,
        title: title,
        onOpen: track,
      ),
    );
    if (accepted != true || !mounted || local != config.localAgent) return;
    await local.delete(target.id);
    if (!mounted || local != config.localAgent || local.closed) return;
    if (!local.conversations.any((row) => row['id'] == target.id)) {
      _showNotice('已删除对话');
    } else if (!_isLocal) {
      _showNotice(local.error?.message ?? '请等待当前操作完成后再删除。');
    }
  }

  Future<void> _visitLocal([String? id]) async {
    final local = config.localAgent;
    if (local == null || local.closed) return;
    if (!_isLocal && !_navigation.canSwitch()) return;
    if (local.ready && local.busy) {
      _showNotice('请等待本机操作完成。');
      return;
    }
    final transition = ++_transition;
    _composer.dismissQuickMenu();
    FocusManager.instance.primaryFocus?.unfocus();
    if (id == null && !_isLocal && !local.current.bound) {
      // A cold start can take a moment. The empty draft is already safe to
      // show and remains navigable while the Mac helper connects.
      unawaited(local.newConversation());
      _setLocation(agentLocation(AgentView.local));
      return;
    }
    if (id == null) {
      await local.newConversation();
    } else {
      await local.select(id);
    }
    if (!mounted ||
        transition != _transition ||
        local != config.localAgent ||
        local.closed) {
      return;
    }
    if (id == null ? local.current.bound : local.current.id != id) {
      _showNotice(local.error?.message ?? '无法打开这段本机对话。');
      return;
    }
    _setLocation(agentLocation(AgentView.local));
  }

  void _choosePlace(AgentExecutionPlace place) {
    if (place == AgentExecutionPlace.local) {
      if (_canChoosePlace) unawaited(_visitLocal());
    } else if (_isLocal) {
      unawaited(_go(agentLocation(AgentView.home)));
    }
  }

  Widget _desktopHome(
    Widget composer,
    Widget suggestions, {
    Widget? additionalAction,
  }) => AgentHome(
    conversations: _history.items,
    loading: _loadingHistory,
    onSchedules: () => _go(agentLocation(AgentView.schedules)),
    onSettings: _openSettings,
    onConversation: _openHistoryItem,
    onLocateAttention: _openHistoryItem,
    onHistory: _openHistory,
    onNewConversation: _newDraft,
    onToggleSidebar: () => _updateState(() => showHistory = !showHistory),
    sidebarVisible: _usesShellSidebarSlot || showHistory,
    additionalAction: additionalAction,
    starterPills: suggestions,
    composer: composer,
  );

  Future<void> Function()? get _openAccountModels {
    final open = config.onOpenSettingsSection;
    return open == null ? null : () => open(null, 'models');
  }

  Widget _localPanel() {
    return LocalAgentScreen(
      key: ObjectKey(config.localAgent),
      controller: config.localAgent,
      onCloud: () => _choosePlace(AgentExecutionPlace.cloud),
      onOpenModels: _openAccountModels,
      buildHome: _desktopHome,
      onCreateConversation: _newDraft,
    );
  }
}

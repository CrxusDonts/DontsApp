import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
// Shares Flutter Material primitives with workspace screens.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/responsive_layout.dart';
import '../../app/workspace_shell.dart';
import '../../data/api_client.dart';
import '../../data/asset_service.dart';
import '../../ui/core/ui_core.dart';
import 'agent_interactive_card.dart';
import 'agent_answer_actions.dart';
import 'agent_approval_mode_picker.dart';
import 'agent_composer_interaction.dart';
import 'agent_composer_model.dart';
import 'agent_composer_requests.dart';
import 'agent_composer_submission.dart';
import 'agent_context_meter.dart';
import 'agent_controller.dart';
import 'agent_conversation_draft.dart';
import 'agent_conversation_list.dart';
import 'agent_conversation_navigation.dart';
import 'agent_conversation_title.dart';
import 'agent_delegated_tasks.dart';
import 'agent_draft_start.dart';
import 'agent_effort_options.dart';
import 'agent_excerpt.dart';
import 'agent_execution_place.dart';
import 'agent_goal_operation.dart';
import 'agent_home.dart';
import 'agent_input_files.dart';
import 'agent_input_uploads.dart';
import 'agent_instruction_editor.dart';
import 'agent_location.dart';
import 'agent_mobile_composer_sheet.dart';
import 'agent_mobile_layout.dart';
import 'agent_overview_rail.dart';
import 'agent_overview_summary.dart';
import 'agent_proposal_flow.dart';
import 'agent_protocol.dart';
import 'agent_reference_navigation.dart';
import 'agent_replace_task_support.dart';
import 'agent_run_turn.dart';
import 'agent_screen_main_column.dart';
import 'agent_screen_workspace_overlay.dart';
import 'agent_settings.dart';
import 'agent_submission_store.dart';
import 'agent_thread_view.dart';
import 'agent_transcript.dart';
import 'agent_ui_kit.dart';
import 'agent_waiting_queue.dart';
import 'agent_workflow.dart';
import 'agent_workspace.dart';
import 'agent_workspace_article_flow.dart';
import 'agent_workspace_pane.dart';
import 'local/local_agent_controller.dart';
import 'local/local_agent_details.dart';
import 'local/local_agent_screen.dart';

part 'agent_screen_actions.dart';
part 'agent_screen_build.dart';
part 'agent_screen_execution.dart';
part 'agent_screen_run_composer.dart';

class AgentScreen extends StatelessWidget {
  const AgentScreen({
    super.key,
    required this.api,
    this.localAgent,
    this.documentId,
    this.captureId,
    this.captureIds = const [],
    this.location,
    this.onLocationChanged,
    this.draftBook,
    this.onOpenDocument,
    this.onReviewWorkflowDocument,
    this.beforeDocumentWrite,
    this.onBusinessApplied,
    this.onClose,
    this.onOpenFullPage,
    this.onOpenSettings,
    this.onOpenSettingsSection,
    this.beforeSend,
    this.excerpt,
    this.workflow,
    this.onInsertAnswer,
    this.authenticatedScope,
    this.submissionStore,
    this.workspacePreferences,
    this.hideSidebar = false,
    this.sidebarHeader,
    this.sidebarFooter,
    this.onAttentionChanged,
    this.mobileTopBar,
    this.onOpenQuickCapture,
    this.onOpenCapture,
    this.onCaptureCreated,
    this.isMobile,
  });

  final ApiClient api;
  final LocalAgentController? localAgent;
  final String? documentId, captureId;
  final List<String> captureIds;
  final AgentLocation? location;
  final ValueChanged<AgentLocation>? onLocationChanged;
  final AgentDraftBook? draftBook;
  final void Function(String)? onOpenDocument;
  final Future<void> Function(String documentId, String? blockId)?
  onReviewWorkflowDocument;
  final Future<bool> Function(String)? beforeDocumentWrite;
  final VoidCallback? onBusinessApplied;
  final VoidCallback? onClose;
  final VoidCallback? onOpenFullPage;
  final Future<void> Function(String? conversationId)? onOpenSettings;
  final Future<void> Function(String? conversationId, String section)?
  onOpenSettingsSection;
  final Future<bool> Function()? beforeSend;
  final AgentExcerpt? excerpt;
  final AgentWorkflow? workflow;
  final Object? Function()? authenticatedScope;
  final AgentSubmissionStore? submissionStore;
  final SharedPreferencesAsync? workspacePreferences;
  final bool hideSidebar;
  final Widget? sidebarHeader;
  final Widget? sidebarFooter;
  final ValueChanged<bool>? onAttentionChanged;
  final AgentAnswerInsert? onInsertAnswer;

  /// Optional 48dp mobile top bar slot (e.g. shell 3-segment capsule header)
  /// rendered at the top of compact mobile Agent home.
  final Widget? mobileTopBar;

  /// Optional callback invoked when the user taps「随手记卡片」in the mobile
  /// composer `[+]` Bottom Sheet.
  final VoidCallback? onOpenQuickCapture;

  /// Optional callback invoked when the user taps「查看卡片」after saving an
  /// Agent answer as a capture card.
  final ValueChanged<String>? onOpenCapture;

  /// Optional callback invoked with the delta count (e.g. `1`) after an Agent
  /// answer is saved as a capture card so the shell can refresh badge counts.
  final ValueChanged<int>? onCaptureCreated;

  /// Optional override forcing touch-mobile / foldable viewport detection in
  /// shell wiring or widget tests.
  final bool? isMobile;

  @override
  Widget build(BuildContext context) =>
      AgentSoftTheme(child: _AgentSession(this, key: ObjectKey(localAgent)));
}

class _AgentSession extends StatefulWidget {
  const _AgentSession(this.config, {super.key});
  final AgentScreen config;

  @override
  State<_AgentSession> createState() => _AgentScreenState();
}

class _AgentScreenState extends State<_AgentSession> {
  AgentScreen get config => widget.config;
  late final AgentController vm;
  late AgentLocation _location =
      config.location ?? agentLocation(AgentView.draft);
  int _transition = 0;
  bool get _composesNew =>
      _location.view == AgentView.home || _location.view == AgentView.draft;
  bool get _overview =>
      _location.view == AgentView.home ||
      _location.view == AgentView.schedules ||
      _location.view == AgentView.runs;
  late final AgentInputUploads uploads;
  final _queueScroll = ScrollController(keepScrollOffset: false);
  late final AgentComposerInteraction _composer;
  late final AgentConversationNavigation _navigation;
  late final AgentReferenceNavigation _references;
  final AgentThreadController _streamController = AgentThreadController();
  late final AgentConversationDraft _draft;
  late final AgentComposerSubmission _submission;
  late final AgentInputFiles _inputFiles;
  late final AgentComposerRequests _composerRequests;
  late final AgentWorkspaceArticleFlow _workspaceArticle;
  late final AgentProposalFlow _proposalFlow;
  late final AgentAnswerActions _answers;
  late bool showHistory = !config.hideSidebar && config.onClose == null;
  bool _overviewRailCollapsed = false;
  bool _overviewRailPreferenceChanged = false;
  final Object _sidebarSlotOwner = Object();
  WorkspaceSidebarSlotController? _sidebarSlot;
  int _sidebarRevision = 0;
  int? _lastSidebarFingerprint;
  bool _lastReportedAttention = false;
  final GlobalKey _composerKey = GlobalKey(debugLabel: 'agent-stable-composer');

  bool get _usesShellSidebarSlot =>
      config.onClose == null && _sidebarSlot != null;

  late final AgentComposerModel _model;
  late final AgentWorkspacePane _workspacePane;
  ({String? conversation, Object? owner}) _workspaceCacheScope = (
    conversation: null,
    owner: null,
  );
  final Map<String, Map<String, dynamic>> _cachedWorkspaces =
      <String, Map<String, dynamic>>{};

  void _updateState(VoidCallback fn) => setState(fn);

  void _handleBusinessApplied() {
    if (!mounted) return;
    _composer.invalidateSkillCache();
    config.onBusinessApplied?.call();
  }

  Future<void> _restoreOverviewRailPreference() async {
    try {
      final prefs = config.workspacePreferences ?? SharedPreferencesAsync();
      final saved = await prefs.getBool(
        kAgentOverviewRailCollapsedPreferenceKey,
      );
      if (mounted &&
          !_overviewRailPreferenceChanged &&
          saved != null &&
          saved != _overviewRailCollapsed) {
        setState(() => _overviewRailCollapsed = saved);
      }
    } catch (_) {
      // Default expanded rail still works when preferences are unavailable.
    }
  }

  void _setOverviewRailCollapsed(bool collapsed) {
    if (_overviewRailCollapsed == collapsed) return;
    _overviewRailPreferenceChanged = true;
    setState(() => _overviewRailCollapsed = collapsed);
    unawaited(_persistOverviewRailCollapsed(collapsed));
  }

  Future<void> _persistOverviewRailCollapsed(bool collapsed) async {
    try {
      final prefs = config.workspacePreferences ?? SharedPreferencesAsync();
      await prefs.setBool(kAgentOverviewRailCollapsedPreferenceKey, collapsed);
    } catch (_) {
      // The toggled rail state is already applied for the active session.
    }
  }

  void _toggleOverviewRail() =>
      _setOverviewRailCollapsed(!_overviewRailCollapsed);

  @override
  void initState() {
    super.initState();
    _draft = AgentConversationDraft(
      book: config.draftBook,
      accountScoped: config.authenticatedScope != null,
      owner: config.authenticatedScope?.call(),
      preferences: config.workspacePreferences,
      persistToDevice: config.authenticatedScope != null,
      origin: config.api.origin.toString(),
      onRestored: _refresh,
    );
    _draft.restore(null, config.authenticatedScope?.call());
    _workspacePane = AgentWorkspacePane(config.workspacePreferences)
      ..addListener(_refresh);
    if (config.onClose == null) {
      unawaited(_workspacePane.restoreWidth());
      unawaited(_restoreOverviewRailPreference());
    }
    vm = AgentController(
      config.api,
      submissionStore:
          config.submissionStore ??
          (config.authenticatedScope == null
              ? null
              : const LocalAgentSubmissionStore()),
      goalOwner: config.authenticatedScope == null
          ? null
          : () => config.authenticatedScope?.call(),
      onAutoAppliedBusiness: _handleBusinessApplied,
    );
    _model = AgentComposerModel(
      vm,
      models: config.localAgent?.models,
      onOpenModels: _openAccountModels,
    )..addListener(_refresh);
    final service = AssetService(config.api);
    uploads = AgentInputUploads(
      upload:
          ({
            required filename,
            required mimeType,
            required bytes,
            required operationId,
          }) => service.upload(
            filename: filename,
            mimeType: mimeType,
            bytes: bytes,
            kind: mimeType.startsWith('image/') ? 'image' : 'attachment',
            operationId: operationId,
          ),
    )..addListener(_refresh);
    uploads.selectDraft(_draft.files);
    _inputFiles = AgentInputFiles(
      controller: vm,
      uploads: uploads,
      account: () => config.authenticatedScope?.call(),
      canAttach: () => _composer.canAttachContext,
      onNotice: _showNotice,
    )..addListener(_refresh);
    _submission = AgentComposerSubmission(
      controller: vm,
      draft: _draft,
      uploads: uploads,
      onNotice: _showNotice,
      onSuccessNotice: (message) =>
          showDaToast(context, message, tone: DaStatusTone.success),
      onErrorNotice: (message) =>
          showDaToast(context, message, tone: DaStatusTone.danger),
      onReadyForInput: () => _composer.focus.requestFocus(),
      onMessageQueued: _streamController.scrollToBottom,
    )..addListener(_refresh);
    _answers = AgentAnswerActions(config.api, _submission)
      ..addListener(_refresh);
    _navigation = AgentConversationNavigation(
      controller: vm,
      draft: _draft,
      submission: _submission,
      files: _inputFiles,
      model: _model,
      account: () => config.authenticatedScope?.call(),
      dismissQuickMenu: () => _composer.dismissQuickMenu(),
      onNotice: _showNotice,
    )..addListener(_refresh);
    _workspaceArticle = AgentWorkspaceArticleFlow(
      api: config.api,
      draft: _draft,
      composerBlocked: () => _composer.workspaceOutputBlocked,
      isScopeCurrent: _navigation.matchesScope,
      chooseDocument: () =>
          _composer.chooseContext(context, 'document', title: '选择目标文章'),
      onNotice: _showNotice,
      onStaged: () => _composer.focus.requestFocus(),
    )..addListener(_refresh);
    _composer = AgentComposerInteraction(
      api: () => config.api,
      submission: _submission,
      navigation: _navigation,
      inputFiles: _inputFiles,
      workspaceArticle: _workspaceArticle,
      model: _model,
      contextIds: () =>
          (documentId: config.documentId, captureId: _singleCaptureId),
      beforeSend: () => config.beforeSend,
      onChanged: _refresh,
      onNotice: _showNotice,
      onOpenDocument: (id) => _references.openSent(context, {
        'refType': 'document',
        'documentId': id,
      }),
    );
    _proposalFlow = AgentProposalFlow(
      controller: vm,
      draft: _draft,
      isScopeCurrent: _navigation.matchesScope,
      openInWorkspace: (taskId, proposalId) =>
          _openTaskWorkspace(taskId, proposalId: proposalId),
      reviewActions: () => (
        beforeDocumentWrite: config.beforeDocumentWrite,
        onOpenDocument: config.onOpenDocument,
        onBusinessApplied: _handleBusinessApplied,
      ),
      onOpenCapture: config.onOpenCapture,
      onOpenWorkRef: _openWorkRef,
      canAdjust: () => _workspaceArticle.canUseOutput,
      onNotice: _showNotice,
      focusComposer: () {
        _composer.focus.requestFocus();
        _refresh();
      },
    );
    _references = AgentReferenceNavigation(
      api: () => config.api,
      controller: vm,
      navigation: _navigation,
      proposals: _proposalFlow,
      openWorkspace: _openTaskWorkspace,
      openDocument: () => config.onOpenDocument,
      scrollToTask: _scrollToTask,
    );
    _composerRequests = AgentComposerRequests(
      controller: vm,
      draft: _draft,
      account: _navigation.account,
      isPreparingSend: () => _submission.preparing,
      hasOtherContext: () => _composer.hasOtherContext,
      hasArticleDraft: () => _composer.articleDraft != null,
      canStage: () => _navigation.editingCurrentDraft,
      send: _composer.send,
      focusComposer: _composer.focus.requestFocus,
      onNotice: _showNotice,
    )..addListener(_refresh);
    vm.addListener(_changed);
    _attachLocal(config.localAgent);
    vm.loadList();
    unawaited(vm.loadApprovalSettings());
    if (_location.conversation case final id? when id.isNotEmpty) {
      unawaited(_openInitialConversation(id));
    } else if (_composesNew) {
      _navigation.activateDraft();
      _seedInitialCaptures();
      _focusNewComposer();
    }
    _scheduleExcerpt();
    _scheduleWorkflow();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final slot = config.onClose == null
        ? WorkspaceSidebarSlotScope.maybeOf(context)
        : null;
    if (!identical(_sidebarSlot, slot)) {
      _sidebarSlot?.unbind('/agent', _sidebarSlotOwner);
      _sidebarSlot = slot;
      if (slot != null) {
        _syncSidebarSlot(force: true);
      }
    }
  }

  @override
  void didUpdateWidget(covariant _AgentSession previous) {
    super.didUpdateWidget(previous);
    final oldWidget = previous.config;
    if (oldWidget.sidebarHeader != config.sidebarHeader) {
      _syncSidebarSlot(force: true);
    }
    if (config.location != oldWidget.location &&
        config.location != null &&
        config.location != _location) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && config.location != _location) {
          unawaited(_go(config.location!));
        }
      });
    }
    if (oldWidget.hideSidebar != config.hideSidebar) {
      showHistory = !config.hideSidebar && config.onClose == null;
    }
    if (!identical(oldWidget.excerpt, config.excerpt)) _scheduleExcerpt();
    if (!identical(oldWidget.workflow, config.workflow)) _scheduleWorkflow();
    if (!listEquals(oldWidget.captureIds, config.captureIds) &&
        _composesNew &&
        vm.id == null) {
      _seedInitialCaptures();
    }
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {});
    _syncSidebarSlot();
  }

  void _changed() {
    if (!mounted) return;
    _composer.observeSnapshot();
    final workspaceCurrent = vm.hasCurrentConversation;
    final nextCacheScope = (
      conversation: workspaceCurrent ? vm.id : null,
      owner: config.authenticatedScope?.call(),
    );
    if (_workspaceCacheScope != nextCacheScope) {
      _workspaceCacheScope = nextCacheScope;
      _cachedWorkspaces.clear();
    }
    _workspacePane.updateConversation(
      workspaceCurrent ? vm.id : null,
      config.authenticatedScope?.call(),
      workspaceCurrent ? vm.snapshot!.tasks : const [],
    );
    if (_composesNew && vm.uncreatedMessage != null && vm.id != null) {
      final created = vm.id!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _composesNew && vm.id == created) {
          _setLocation(
            agentLocation(AgentView.conversation, conversation: created),
          );
        }
      });
    }
    _model.rememberCatalog();
    final hasAttention = vm.conversations.any(
      (c) => agentList(c['attention']).isNotEmpty,
    );
    if (hasAttention != _lastReportedAttention) {
      _lastReportedAttention = hasAttention;
      config.onAttentionChanged?.call(hasAttention);
    }
    setState(() {});
    _syncSidebarSlot();
  }

  @override
  void dispose() {
    config.localAgent?.removeListener(_localChanged);
    _sidebarSlot?.unbind('/agent', _sidebarSlotOwner);
    _draft.files = uploads.entries;
    _draft.remember(vm.id, _navigation.account());
    _model
      ..removeListener(_refresh)
      ..dispose();
    _composer.dispose();
    _queueScroll.dispose();
    _navigation
      ..removeListener(_refresh)
      ..dispose();
    _workspacePane
      ..removeListener(_refresh)
      ..dispose();
    _answers
      ..removeListener(_refresh)
      ..dispose();
    _submission
      ..removeListener(_refresh)
      ..dispose();
    _workspaceArticle
      ..removeListener(_refresh)
      ..dispose();
    _composerRequests.dispose();
    _inputFiles.dispose();
    uploads.removeListener(_refresh);
    uploads.dispose();
    vm.removeListener(_changed);
    vm.dispose();
    _draft.dispose();
    super.dispose();
  }

  bool get _isStandaloneHeroEmpty {
    if (config.onClose != null) return false;
    if (vm.uncreatedMessage != null) return false;
    if (_navigation.switching) return false;
    final snapshot = vm.snapshot;
    return snapshot == null ||
        (snapshot.tasks.isEmpty && snapshot.messages.isEmpty);
  }

  @override
  Widget build(BuildContext context) {
    return AgentMobileScope(
      isMobileOverride: config.isMobile,
      isCompanion: config.onClose != null,
      child: Material(
        color: context.da.canvas,
        child: Builder(builder: _buildWorkspace),
      ),
    );
  }
}

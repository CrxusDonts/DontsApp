import 'package:flutter/widgets.dart';

import 'agent_controller.dart';
import 'agent_effort_options.dart';
import 'agent_model_profiles.dart';
import 'agent_protocol.dart';

/// Publishes the enclosing composer width & squeeze state so [AgentModelPicker]
/// can apply consistent `< 380px` / `< 320px` suffix degradation across wide,
/// companion (`340px`), and mobile (`393px`) layouts without overflowing.
class AgentComposerLayoutScope extends InheritedWidget {
  const AgentComposerLayoutScope({
    super.key,
    required this.composerWidth,
    required this.hasSupplementButton,
    required super.child,
  });

  final double composerWidth;
  final bool hasSupplementButton;

  static AgentComposerLayoutScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AgentComposerLayoutScope>();

  @override
  bool updateShouldNotify(AgentComposerLayoutScope oldWidget) =>
      composerWidth != oldWidget.composerWidth ||
      hasSupplementButton != oldWidget.hasSupplementButton;
}

/// Both execution locations use the same model and reasoning menus. Selection
/// is tentative in a draft and stored by the owner of an existing conversation.
abstract interface class AgentModelPickerSource {
  Listenable get changes;
  AgentModelChoice get choice;
}

class AgentModelChoice {
  const AgentModelChoice({
    required this.scope,
    required this.catalog,
    required this.selectedId,
    required this.effort,
    required this.onSelect,
    required this.onEffort,
    required this.locked,
    this.loading = false,
    this.switchingEffort = false,
    this.effortError,
    this.load,
    this.retry,
    this.manage,
  });

  final String? scope;
  final Map<String, dynamic>? catalog;
  final String? selectedId;
  final String? effort;
  final ValueChanged<String> onSelect;
  final ValueChanged<String?> onEffort;
  final bool locked;
  final bool loading;
  final bool switchingEffort;
  final String? effortError;
  final VoidCallback? load;
  final VoidCallback? retry;
  final VoidCallback? manage;
}

/// The catalog and tentative selection used before the first message creates a conversation.
class AgentComposerModel extends ChangeNotifier
    implements AgentModelPickerSource {
  AgentComposerModel(
    this.controller, {
    AgentModelCatalogSource? models,
    this.onOpenModels,
  }) : _models = models ?? AgentModelCatalogSource(controller.api),
       _ownsSource = models == null {
    _models.addListener(_catalogChanged);
  }

  final AgentController controller;
  final Future<void> Function()? onOpenModels;
  bool _disposed = false;
  final AgentModelCatalogSource _models;
  final bool _ownsSource;
  String? _heroProfileId;
  String? _heroReasoningEffort;

  Map<String, dynamic>? get heroCatalog => _models.catalog;
  String? get heroProfileId {
    final id = _heroProfileId ?? heroCatalog?['defaultProfileId'];
    return id is String && id.isNotEmpty ? id : null;
  }

  String? get heroReasoningEffort => _heroReasoningEffort;

  @override
  late final Listenable changes = Listenable.merge([this, controller]);

  Future<void> _manage() async {
    await onOpenModels?.call();
    if (_disposed) return;
    if (controller.id == null) {
      await loadHeroCatalog(refresh: true);
    } else {
      await controller.loadModels();
      if (!_disposed) rememberCatalog();
    }
  }

  @override
  AgentModelChoice get choice {
    final vm = controller;
    if (vm.id == null) {
      return AgentModelChoice(
        scope: null,
        catalog: heroCatalog,
        selectedId: heroProfileId,
        effort: heroReasoningEffort,
        locked: false,
        loading: _models.loading,
        onSelect: selectHeroProfile,
        onEffort: selectHeroReasoningEffort,
        manage: onOpenModels == null ? null : _manage,
        load: _models.failed ? () => loadHeroCatalog(refresh: true) : null,
      );
    }
    final selected = agentMap(vm.conversationModel?['selection'])['profileId'];
    return AgentModelChoice(
      scope: vm.id,
      catalog: vm.catalog,
      selectedId: selected is String && selected.isNotEmpty
          ? selected
          : vm.catalog?['defaultProfileId'] as String?,
      effort: vm.reasoningEffort,
      onSelect: (id) => vm.chooseModel(id),
      onEffort: vm.setReasoningEffort,
      locked:
          vm.busy ||
          vm.hasUnresolvedSubmission ||
          (vm.hasPendingModel && !vm.modelBusy),
      loading: vm.modelBusy,
      switchingEffort: vm.reasoningEffortBusy,
      effortError: vm.reasoningEffortError,
      load: vm.modelLoaded ? null : vm.loadModels,
      retry: vm.hasPendingModel ? () => vm.chooseModel('', retry: true) : null,
      manage: onOpenModels == null ? null : _manage,
    );
  }

  Future<void> loadHeroCatalog({bool refresh = false}) =>
      _models.load(refresh: refresh);

  void _catalogChanged() {
    _reconcileHeroEffort();
    notifyListeners();
  }

  void rememberCatalog() {
    if (controller.catalog case final catalog?) {
      _models.remember(catalog);
      _reconcileHeroEffort();
    }
  }

  Map<String, dynamic>? _activeHeroProfile() =>
      availableAgentProfiles(heroCatalog)
          .where((p) => p['id'] == heroProfileId)
          .firstOrNull;

  void _reconcileHeroEffort() {
    final current = _heroReasoningEffort;
    if (current == null) return;
    final profile = _activeHeroProfile();
    if (profile == null) return;
    final supported = resolveProfileEffectiveEfforts(profile).efforts;
    if (!supported.contains(current)) {
      _heroReasoningEffort = null;
    }
  }

  void selectHeroProfile(String profileId) {
    _heroProfileId = profileId;
    _reconcileHeroEffort();
    notifyListeners();
  }

  void selectHeroReasoningEffort(String? effort) {
    final normalized = normalizeAgentEffort(effort);
    if (normalized != null && !isCanonicalAgentEffort(normalized)) return;
    if (normalized != null) {
      final profile = _activeHeroProfile();
      if (profile != null) {
        final supported = resolveProfileEffectiveEfforts(profile).efforts;
        if (!supported.contains(normalized)) return;
      }
    }
    if (_heroReasoningEffort == normalized) return;
    _heroReasoningEffort = normalized;
    notifyListeners();
  }

  // Only an accepted first message consumes the draft's explicit choices.
  // Navigating away and back must leave an unsent draft untouched.
  void resetDraftModel() {
    if (_disposed || (_heroReasoningEffort == null && _heroProfileId == null)) {
      return;
    }
    _heroProfileId = null;
    _heroReasoningEffort = null;
    notifyListeners();
  }

  bool checkDraft(ValueChanged<String> notice) {
    if (_disposed) return false;
    if (heroCatalog != null && (_models.loading || _models.failed)) {
      notice(_models.loading ? '正在更新账号模型，请稍后发送。' : '请先重新加载账号模型。');
      return false;
    }
    // An absent selection leaves the default to the account. Never silently
    // substitute that default for an explicit profile that is no longer valid.
    if (heroProfileId == null || _activeHeroProfile() != null) return true;
    notice('模型已变更，请重新选择。');
    return false;
  }

  Map<String, Object?>? get initialSelection {
    final profile = _activeHeroProfile();
    final revision = heroCatalog?['revision'];
    if (profile == null || revision == null) return null;
    return {
      'source': 'personal',
      'profileId': profile['id'],
      'expectedModelVersion': profile['configurationVersionId'],
      'expectedRevision': profile['revision'],
      'catalogRevision': revision,
    };
  }

  @override
  void dispose() {
    _disposed = true;
    _models.removeListener(_catalogChanged);
    if (_ownsSource) _models.dispose();
    super.dispose();
  }
}

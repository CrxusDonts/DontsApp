part of 'local_agent_controller.dart';

/// The model belongs to a conversation, not the Mac or the selected project.
/// A model change prepares a future turn, never rewrites a running one.
extension LocalAgentSelection on LocalAgentController {
  String? _draftDefault(LocalThread thread) {
    // Only a new draft may inherit the account default. Existing history
    // must never be sent to a model that the user did not select for it.
    if (thread.persisted) return null;
    final id = models.catalog?['defaultProfileId'] as String?;
    return models.profile(id) == null ? null : id;
  }

  bool get _canChoose =>
      available &&
      !models.failed &&
      !models.loading &&
      current.canEditDraft &&
      current.resumeTarget == null;

  AgentModelChoice get _choice {
    final selected = current.model;
    final id = selected == null
        ? _draftDefault(current)
        : models.containsVersion(selected)
        ? selected.profileId
        : null;
    final options = models.profile(id)?['options'];
    final effort = selected?.reasoningEffort;
    return AgentModelChoice(
      scope: current.id,
      catalog: models.catalog,
      selectedId: id,
      effort: effort == options?['reasoningEffort'] ? null : effort,
      locked: !_canChoose,
      loading: models.loading,
      load: models.failed ? refreshModels : null,
      onSelect: selectModel,
      onEffort: _selectEffort,
    );
  }

  void selectModel(String id) {
    if (!_canChoose || models.profile(id) == null) return;
    final priorEffort = _choice.effort;
    _select(models.bind(id, effort: priorEffort));
  }

  void _selectEffort(String? effort) {
    if (!_canChoose) return;
    final id = _choice.selectedId;
    final profile = models.profile(id);
    if (id == null || profile == null) return;
    if (effort != null &&
        !resolveProfileEffectiveEfforts(profile).efforts.contains(effort)) {
      return;
    }
    _select(models.bind(id, effort: effort));
  }

  void _select(LocalModel model) {
    current.model = model;
    if (current.persisted) _nextModels[current.id] = model;
    const codes = {'model_changed', 'model_missing', 'catalog_unavailable'};
    if (codes.contains(_error?.code)) _error = null;
    if (codes.contains(current.compactionFailure?.code)) {
      current.compactionFailure = null;
    }
    if (codes.contains(current.failure?.code)) current.failure = null;
    _notify();
  }

  bool get needsModel => availableAgentProfiles(models.catalog).isEmpty;
  bool get modelChanged => current.model == null
      ? current.persisted
      : !models.containsVersion(current.model!);

  LocalModel _requireModel(LocalThread thread) {
    if (models.failed || models.loading || models.catalog == null) {
      throw const LocalAgentFailure('catalog_unavailable');
    }
    final frozen = thread.pending?.model ?? thread.model;
    if (frozen != null) {
      if (!models.containsVersion(frozen)) {
        throw const LocalAgentFailure('model_changed');
      }
      return frozen;
    }
    final id = _draftDefault(thread);
    if (id == null) {
      throw LocalAgentFailure(
        thread.persisted ? 'model_changed' : 'model_missing',
      );
    }
    return models.bind(id);
  }
}

import 'agent_conversation_draft.dart';
import 'agent_protocol.dart';

/// Context selection and reconstruction from an unacknowledged submission.
extension AgentDraftContext on AgentConversationDraft {
  bool canAddContext(
    String type,
    String id,
    ({String? documentId, String? captureId}) ids,
  ) {
    if (type == 'skill') return skills.containsKey(id) || skills.length < 5;
    if (type == 'document' &&
        (id == ids.documentId || documents.containsKey(id))) {
      return true;
    }
    if (type == 'capture' &&
        (id == ids.captureId || captures.containsKey(id))) {
      return true;
    }
    return documents.length +
            captures.length +
            (ids.documentId == null ? 0 : 1) +
            (ids.captureId == null ? 0 : 1) <
        5;
  }

  bool addContext(
    String type,
    Map<String, dynamic> chosen,
    ({String? documentId, String? captureId}) ids,
  ) {
    final id = chosen['id'] as String;
    if (!canAddContext(type, id, ids)) return false;
    if ((type == 'document' && id == ids.documentId) ||
        (type == 'capture' && id == ids.captureId)) {
      return true;
    }
    final selected = type == 'document'
        ? documents
        : type == 'capture'
        ? captures
        : skills;
    selected[id] =
        '${chosen['title'] ?? chosen['displayTitle'] ?? chosen['name'] ?? '未命名'}';
    schedulePersist();
    return true;
  }

  void restorePendingBody(Map<String, dynamic> body) {
    final docs = <String, String>{};
    final caps = <String, String>{};
    for (final item in agentList(body['_localSentReferences'])) {
      if (item['purpose'] != 'context') continue;
      final ref = agentMap(item['ref']);
      final title = '${item['title'] ?? '未命名'}';
      if (ref['refType'] == 'document' && ref['documentId'] is String) {
        docs[ref['documentId'] as String] = title;
      } else if (ref['refType'] == 'capture' && ref['captureId'] is String) {
        caps[ref['captureId'] as String] = title;
      }
    }
    readOnly = agentMap(body['executionInputs'])['readOnly'] == true;
    restoreTextForEdit(
      '${body['content'] ?? ''}',
      documents: docs,
      captures: caps,
    );
  }
}

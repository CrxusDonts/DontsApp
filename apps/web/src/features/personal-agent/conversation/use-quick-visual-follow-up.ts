import { useCallback, useRef, useState } from 'react';
import type { SendOptions } from '../composer/agent-draft-storage';
import type { QuickVisualFollowUp } from '../messages/task-answer-actions';
import type { useConversationSubmissions } from './use-conversation-submissions';

export function useQuickVisualFollowUp({
  available,
  selectionRevision,
  stageMessage,
  sendStaged,
  resetApproval,
}: {
  available: boolean;
  selectionRevision: number | undefined;
  stageMessage: ReturnType<typeof useConversationSubmissions>['stageMessage'];
  sendStaged: ReturnType<typeof useConversationSubmissions>['sendStaged'];
  resetApproval: () => void;
}) {
  const [quickVisualSending, setQuickVisualSending] = useState(false);
  const quickVisualSendingRef = useRef(false);
  const quickVisualSubmitRef = useRef({
    canSubmit: false,
    selectionRevision: undefined as number | undefined,
    stageMessage,
    sendStaged,
    resetApproval,
  });
  quickVisualSubmitRef.current = {
    canSubmit: available,
    selectionRevision,
    stageMessage,
    sendStaged,
    resetApproval,
  };
  const handleQuickVisualFollowUp: QuickVisualFollowUp = useCallback(async (prompt, sources) => {
    const current = quickVisualSubmitRef.current;
    if (!current.canSubmit || quickVisualSendingRef.current) return;
    const operationId = crypto.randomUUID();
    const materials = new Map(
      (sources ?? []).map(source => [
        `${source.sourceTaskId}:${source.material.id}`,
        {
          ref: {
            refType: 'material' as const,
            sourceTaskId: source.sourceTaskId,
            materialId: source.material.id,
            sha256: source.material.sha256,
          },
          title: source.material.title,
        },
      ]),
    );
    const options: SendOptions = {
      action: 'new_task',
      expectedSelectionRevision: current.selectionRevision,
      ...(materials.size ? { materialContexts: Array.from(materials.values()).slice(0, 10) } : {}),
    };
    if (!current.stageMessage(operationId, prompt, options)) return;
    current.resetApproval();
    quickVisualSendingRef.current = true;
    setQuickVisualSending(true);
    try {
      await current.sendStaged(operationId);
    } finally {
      quickVisualSendingRef.current = false;
      setQuickVisualSending(false);
    }
  }, []);

  return { handleQuickVisualFollowUp, quickVisualSending };
}

import { useLayoutEffect, useRef } from 'react';
import type { AskAgentAction } from '../editor/selection/ask-agent-context';
import type { ToolbarBinding } from '../editor/toolbars/format-toolbar';
import type { AgentSelection } from '../personal-agent/conversation/agent-selection';
import type { RightPanel } from '../shell/shell-layout-state';
import { useAgentDocumentBridge } from './use-agent-document-bridge';

export interface DocumentBridgeSnapshot {
  agentSelection: AgentSelection | undefined;
  clearAgentSelection: () => void;
  canInsertIntoDocument: boolean;
  hasActiveSelection: boolean;
  insertIntoDocument: ReturnType<typeof useAgentDocumentBridge>['insertIntoDocument'] | undefined;
  askAgentContextValue: AskAgentAction | null;
}

export const EMPTY_DOCUMENT_BRIDGE: DocumentBridgeSnapshot = {
  agentSelection: undefined,
  clearAgentSelection: () => {},
  canInsertIntoDocument: false,
  hasActiveSelection: false,
  insertIntoDocument: undefined,
  askAgentContextValue: null,
};

function snapshotsEqual(a: DocumentBridgeSnapshot | null, b: DocumentBridgeSnapshot): boolean {
  return (
    a !== null &&
    a.agentSelection === b.agentSelection &&
    a.clearAgentSelection === b.clearAgentSelection &&
    a.canInsertIntoDocument === b.canInsertIntoDocument &&
    a.hasActiveSelection === b.hasActiveSelection &&
    a.insertIntoDocument === b.insertIntoDocument &&
    a.askAgentContextValue === b.askAgentContextValue
  );
}

/** Mounts document/editor selection bridging only when the workspace is in document layout. */
export function DocumentAgentBridgeHost({
  currentDocumentId,
  documentEditingDisabled,
  toolbarBinding,
  rightPanel,
  onOpenAgentPanel,
  beforeAgentEdit,
  createPageFromAnswer,
  onBridgeChange,
}: {
  currentDocumentId?: string | undefined;
  documentEditingDisabled: boolean;
  toolbarBinding: ToolbarBinding | null;
  rightPanel: RightPanel | null;
  onOpenAgentPanel: () => void;
  beforeAgentEdit?: (() => Promise<number>) | undefined;
  createPageFromAnswer?: ((markdown: string) => Promise<void>) | undefined;
  onBridgeChange: (snapshot: DocumentBridgeSnapshot) => void;
}) {
  const bridge = useAgentDocumentBridge({
    currentDocumentId,
    documentLayout: true,
    documentEditingDisabled,
    toolbarBinding,
    rightPanel,
    onOpenAgentPanel,
    beforeAgentEdit,
    createPageFromAnswer,
  });
  const lastSnapshotRef = useRef<DocumentBridgeSnapshot | null>(null);

  useLayoutEffect(() => {
    const next: DocumentBridgeSnapshot = {
      agentSelection: bridge.agentSelection,
      clearAgentSelection: bridge.clearAgentSelection,
      canInsertIntoDocument: bridge.canInsertIntoDocument,
      hasActiveSelection: bridge.hasActiveSelection,
      insertIntoDocument: bridge.insertIntoDocument,
      askAgentContextValue: bridge.askAgentContextValue,
    };
    if (snapshotsEqual(lastSnapshotRef.current, next)) return;
    lastSnapshotRef.current = next;
    onBridgeChange(next);
  }, [
    bridge.agentSelection,
    bridge.clearAgentSelection,
    bridge.canInsertIntoDocument,
    bridge.hasActiveSelection,
    bridge.insertIntoDocument,
    bridge.askAgentContextValue,
    onBridgeChange,
  ]);

  useLayoutEffect(
    () => () => {
      lastSnapshotRef.current = null;
      onBridgeChange(EMPTY_DOCUMENT_BRIDGE);
    },
    [onBridgeChange],
  );

  return null;
}

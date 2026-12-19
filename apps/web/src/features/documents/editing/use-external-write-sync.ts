import type { EditorDocument } from '@dontsapp/editor';
import { type RefObject, useEffect, useRef, useState } from 'react';
import type { DocumentSnapshot } from '../use-document';
import type { SaveController, SaveStatus } from './save-controller';
import type { DraftRecoveryState } from './use-draft-recovery-state';

export const EXTERNAL_WRITE_PENDING_MESSAGE = '文章修改结果尚待核实，请完成后再操作。';

export interface ConfirmedExternalWrite {
  operationId: string;
  status: 'pending' | 'applied' | 'finished';
}

export function useExternalWriteSync({
  document,
  reload,
  externalWrite,
  recoveryKind,
  replacement,
  saveStatus,
  hasPendingUploads,
  pendingUploadsRef,
  hasLocalHistory,
  editorSnapshotRef,
  approvedEditorSnapshot,
  controller,
  replaceEditorSnapshot,
  publishServerSnapshot,
}: {
  document: DocumentSnapshot;
  reload: () => Promise<DocumentSnapshot>;
  externalWrite?: ConfirmedExternalWrite | null | undefined;
  recoveryKind: DraftRecoveryState['kind'];
  replacement: 'idle' | 'history' | 'server' | 'copy';
  saveStatus: SaveStatus;
  hasPendingUploads: boolean;
  pendingUploadsRef: RefObject<boolean>;
  hasLocalHistory: RefObject<boolean>;
  editorSnapshotRef: RefObject<{ content: EditorDocument; title: string }>;
  approvedEditorSnapshot: RefObject<{ content: EditorDocument; title: string } | null>;
  controller: SaveController;
  replaceEditorSnapshot: (snapshot: Pick<DocumentSnapshot, 'content' | 'title'>) => void;
  publishServerSnapshot: (snapshot: Pick<DocumentSnapshot, 'content' | 'title' | 'revision'>) => void;
}) {
  const handledApplication = useRef<string | null>(null);
  const [applicationReadAttempt, setApplicationReadAttempt] = useState(0);
  const [applicationReadError, setApplicationReadError] = useState(false);
  const [, renderApplicationResult] = useState(0);
  const reloadRef = useRef(reload);
  reloadRef.current = reload;

  const externalWritePending =
    externalWrite?.status === 'pending' ||
    (externalWrite?.status === 'applied' && handledApplication.current !== externalWrite.operationId);
  const externalWritePendingRef = useRef(externalWritePending);
  externalWritePendingRef.current = externalWritePending;

  const newestServerSnapshot = useRef(document);
  if (document.revision > newestServerSnapshot.current.revision) {
    newestServerSnapshot.current = document;
  }

  // Only re-evaluate deferred external writes once the save loop settles to 'saved'
  // rather than cancelling an in-flight reload on transient 'dirty'/'saving' transitions.
  const saveIdle = saveStatus === 'saved';

  useEffect(() => {
    if (
      externalWrite?.status !== 'applied' ||
      handledApplication.current === externalWrite.operationId ||
      recoveryKind !== 'ready'
    )
      return;
    let active = true;
    setApplicationReadError(false);
    void reloadRef
      .current()
      .then(remote => {
        if (!active) return;
        const protect =
          pendingUploadsRef.current ||
          (hasLocalHistory.current && approvedEditorSnapshot.current !== editorSnapshotRef.current);
        const result = controller.receiveExternalRevision(remote.revision, protect);
        if (result === 'deferred') return;
        handledApplication.current = externalWrite.operationId;
        renderApplicationResult(value => value + 1);
        if (result === 'accepted') publishServerSnapshot(remote);
        else if (result === 'conflict' && controller.state().status === 'conflict') {
          // 后续编辑（包括输入法输入）仍以本地内容为准。
          const local = editorSnapshotRef.current;
          void controller.edit(local.content, local.title);
        }
      })
      .catch(() => {
        if (active) setApplicationReadError(true);
      });
    return () => {
      active = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps -- refs and snapshot callbacks are bound to this session
  }, [externalWrite, controller, recoveryKind, applicationReadAttempt, saveIdle]);

  useEffect(() => {
    if (recoveryKind !== 'ready' || replacement !== 'idle') return;
    if (
      externalWrite?.status === 'pending' ||
      (externalWrite?.status === 'applied' && handledApplication.current !== externalWrite.operationId)
    )
      return;
    const remote = newestServerSnapshot.current;
    const result = controller.receiveExternalRevision(
      remote.revision,
      hasLocalHistory.current || pendingUploadsRef.current,
    );
    if (result === 'accepted') {
      replaceEditorSnapshot(remote);
    } else if (result === 'conflict' && hasLocalHistory.current && saveStatus === 'saved') {
      // 已保存的编辑器仍可能有撤销记录；显示冲突替换选项前也要留一份副本。
      const local = editorSnapshotRef.current;
      void controller.edit(local.content, local.title);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps -- refs and snapshot callbacks are bound to this session
  }, [externalWrite, controller, document, recoveryKind, replacement, saveStatus, hasPendingUploads]);

  return {
    externalWritePending,
    externalWritePendingRef,
    requireSettledExternalWrite: () => {
      if (externalWritePendingRef.current) throw new Error(EXTERNAL_WRITE_PENDING_MESSAGE);
    },
    applicationReadError,
    retryExternalWrite: () => setApplicationReadAttempt(value => value + 1),
  };
}

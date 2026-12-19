import type { EditorDocument } from '@dontsapp/editor';
import { useQueryClient } from '@tanstack/react-query';
import { useCallback, useEffect, useRef, useState, useSyncExternalStore } from 'react';
import { invalidateDocumentMutationQueries, queryKeys } from '../../../app/query-keys';
import { publishDocumentUndo } from '../../trash/document-undo';
import type { TrashApi } from '../../trash/trash-api';
import type { DocumentVersionApi } from '../history/use-document-versions';
import type { DocumentApi, DocumentSnapshot, MoveDocumentInput } from '../use-document';
import {
  confirmDocumentDeparture,
  type DocumentDepartureOptions,
  prepareDocumentDeparture,
} from './document-departure';
import {
  type DocumentOperation,
  type DocumentOperationBlock,
  operationBlockedMessage,
  requireServerSaved,
} from './document-operation-policy';
import { cacheDocumentSnapshot } from './document-session-helpers';
import type { DraftRepository } from './draft-store';
import { SaveController } from './save-controller';
import { useDocumentConflictActions } from './use-document-conflict-actions';
import { useDraftRecoveryState } from './use-draft-recovery-state';
import {
  type ConfirmedExternalWrite,
  EXTERNAL_WRITE_PENDING_MESSAGE,
  useExternalWriteSync,
} from './use-external-write-sync';

export type { ConfirmedExternalWrite } from './use-external-write-sync';

export interface EditingSessionOptions {
  document: DocumentSnapshot;
  api: DocumentApi;
  drafts: DraftRepository;
  saveDelayMs: number;
  reload: () => Promise<DocumentSnapshot>;
  versionApi: DocumentVersionApi;
  trashApi: TrashApi;
  externalWrite?: ConfirmedExternalWrite | null | undefined;
}

export function useDocumentEditingSession({
  document,
  api,
  drafts,
  saveDelayMs,
  reload,
  versionApi,
  trashApi,
  externalWrite,
}: EditingSessionOptions) {
  const queryClient = useQueryClient();
  const mounted = useRef(true);
  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
    };
  }, []);

  const [editorSnapshot, setEditorSnapshot] = useState(() => ({ content: document.content, title: document.title }));
  const editorSnapshotRef = useRef(editorSnapshot);
  const hasLocalHistory = useRef(false);
  const approvedEditorSnapshot = useRef<typeof editorSnapshot | null>(null);
  const [hasPendingUploads, setHasPendingUploads] = useState(false);
  const pendingUploadsRef = useRef(false);
  const [restoredSeq, setRestoredSeq] = useState(0);
  const [replacement, setReplacement] = useState<'idle' | 'history' | 'server' | 'copy'>('idle');
  const replacementRef = useRef(replacement);

  const beginReplacement = (kind: Exclude<typeof replacement, 'idle'>) => {
    if (replacementRef.current !== 'idle') return false;
    replacementRef.current = kind;
    setReplacement(kind);
    return true;
  };
  const finishReplacement = () => {
    replacementRef.current = 'idle';
    setReplacement('idle');
  };

  const cacheSnapshot = (
    snapshot: Pick<DocumentSnapshot, 'content' | 'revision'> & { title?: string },
    fallback?: DocumentSnapshot,
  ) => cacheDocumentSnapshot(queryClient, document.id, snapshot, fallback);

  const replaceEditorSnapshot = (snapshot: Pick<DocumentSnapshot, 'content' | 'title'>) => {
    editorSnapshotRef.current = snapshot;
    setEditorSnapshot(snapshot);
  };

  const publishServerSnapshot = (snapshot: Pick<DocumentSnapshot, 'content' | 'title' | 'revision'>) => {
    replaceEditorSnapshot(snapshot);
    cacheSnapshot(snapshot, document);
  };

  const [controller] = useState(
    () =>
      new SaveController({
        documentId: document.id,
        revision: document.revision,
        api,
        drafts,
        delayMs: saveDelayMs,
        onSaved: cacheSnapshot,
      }),
  );
  const subscribe = useCallback((listener: () => void) => controller.subscribe(listener), [controller]);
  const getSnapshot = useCallback(() => controller.state(), [controller]);
  const saveState = useSyncExternalStore(subscribe, getSnapshot, getSnapshot);

  const draftRecovery = useDraftRecoveryState({
    documentId: document.id,
    documentRevision: document.revision,
    drafts,
  });

  const externalSync = useExternalWriteSync({
    document,
    reload,
    externalWrite,
    recoveryKind: draftRecovery.recovery.kind,
    replacement,
    saveStatus: saveState.status,
    hasPendingUploads,
    pendingUploadsRef,
    hasLocalHistory,
    editorSnapshotRef,
    approvedEditorSnapshot,
    controller,
    replaceEditorSnapshot,
    publishServerSnapshot,
  });

  const conflictActions = useDocumentConflictActions({
    document,
    title: editorSnapshot.title,
    api,
    drafts,
    reload,
    controller,
    saveStatus: saveState.status,
    recoveryDraft: draftRecovery.recoveryDraft,
    regularRecoveryDraft: draftRecovery.regularRecoveryDraft,
    revisionConflictDraft: draftRecovery.revisionConflictDraft,
    setRecovery: draftRecovery.setRecovery,
    setRecoveryDrafts: draftRecovery.setRecoveryDrafts,
    retryDraftRead: draftRecovery.retryDraftRead,
    hasLocalHistory,
    editorSnapshotRef,
    replaceEditorSnapshot,
    publishServerSnapshot,
    beginReplacement,
    finishReplacement,
  });

  useEffect(
    () => () => {
      void controller.dispose({ flush: true });
    },
    [controller],
  );

  useEffect(() => {
    if (!controller.hasUnprotectedChanges()) return undefined;
    const warnBeforeUnload = (event: BeforeUnloadEvent) => {
      event.preventDefault();
    };
    window.addEventListener('beforeunload', warnBeforeUnload);
    return () => window.removeEventListener('beforeunload', warnBeforeUnload);
  }, [controller, saveState]);

  const moveDocument = async (input: MoveDocumentInput) => {
    if (input.documentId === document.id) {
      externalSync.requireSettledExternalWrite();
      return controller.coordinateRevision(() => api.moveDocument(input));
    }
    await controller.flush();
    return api.moveDocument(input);
  };

  const checkpointDocument = useCallback(
    () => controller.coordinateRevision(baseRevision => versionApi.checkpoint(document.id, baseRevision)),
    [controller, document.id, versionApi],
  );

  const guardDeparture = useCallback(
    (options?: DocumentDepartureOptions) =>
      prepareDocumentDeparture({
        controller,
        checkpoint: checkpointDocument,
        hasPendingUploads: () => pendingUploadsRef.current,
        confirmDiscard: confirmDocumentDeparture,
        ...options,
      }),
    [checkpointDocument, controller],
  );

  const edit = (nextContent: EditorDocument) => {
    if (
      draftRecovery.draftCheckState !== 'ready' ||
      draftRecovery.recoveryDraft !== null ||
      replacementRef.current !== 'idle'
    )
      return;
    hasLocalHistory.current = true;
    const snapshot = { ...editorSnapshotRef.current, content: nextContent };
    replaceEditorSnapshot(snapshot);
    void controller.edit(snapshot.content, snapshot.title);
  };

  const rename = (nextTitle: string) => {
    if (
      draftRecovery.draftCheckState !== 'ready' ||
      draftRecovery.recoveryDraft !== null ||
      replacementRef.current !== 'idle'
    )
      return;
    hasLocalHistory.current = true;
    const snapshot = { ...editorSnapshotRef.current, title: nextTitle };
    replaceEditorSnapshot(snapshot);
    void controller.edit(snapshot.content, snapshot.title);
  };

  const updateCompositionState = (isComposing: boolean) => {
    if (isComposing) controller.pause();
    else controller.resume();
  };

  const restoreVersion = async (versionId: string) => {
    externalSync.requireSettledExternalWrite();
    if (draftRecovery.unsupportedDraftError !== undefined) {
      throw new Error('Upgrade DontsApp before restoring history while a newer local draft is retained.');
    }
    if (pendingUploadsRef.current) throw new Error('Finish uploads before restoring a version.');
    if (!beginReplacement('history')) throw new Error('Another document replacement is pending.');
    try {
      const restored = await controller.mutateRevision(baseRevision =>
        versionApi.restore(document.id, versionId, baseRevision),
      );
      // 控制器已处理服务器回执并更新本地草稿；已离开的页面不能重建会话边界清掉的缓存。
      if (!mounted.current) return;
      publishServerSnapshot(restored);
      // 正文已收到确认并保存；刷新缓存失败不能让这次提交重新进入恢复流程。
      await Promise.allSettled([
        queryClient.invalidateQueries({ queryKey: queryKeys.documents.backlinks(document.id) }),
        queryClient.invalidateQueries({ queryKey: queryKeys.documents.tree }),
      ]);
      if (!mounted.current) return;
      finishReplacement();
      setRestoredSeq(seq => seq + 1);
    } finally {
      finishReplacement();
    }
  };

  const operationBlock = (): DocumentOperationBlock | undefined => {
    if (draftRecovery.draftCheckState === 'checking') return 'checking-draft';
    if (draftRecovery.draftCheckState === 'error') return 'draft-error';
    if (
      draftRecovery.recoveryDraft !== null ||
      replacementRef.current === 'server' ||
      replacementRef.current === 'copy'
    )
      return 'recovery';
    if (pendingUploadsRef.current) return 'uploading';
    if (conflictActions.hasConflict) return 'conflict';
    if (replacementRef.current === 'history') return 'restoring';
    const status = controller.state().status;
    if (status === 'storage-error') return 'storage-error';
    if (status === 'offline') return 'not-server-saved';
    return undefined;
  };

  const beforeOperation = async (operation: DocumentOperation) => {
    if (operation !== 'agent') externalSync.requireSettledExternalWrite();
    const block = operationBlock();
    if (block !== undefined) throw new Error(operationBlockedMessage(block, operation));
    await requireServerSaved(controller, operation);
    const afterFlush = operationBlock();
    if (afterFlush !== undefined) throw new Error(operationBlockedMessage(afterFlush, operation));
  };

  const exportBlock = operationBlock();
  const exportDisabledReason = exportBlock === undefined ? undefined : operationBlockedMessage(exportBlock, 'export');

  const beforeExternalWrite = async (targetId: string) => {
    if (targetId === document.id) await beforeOperation('agent');
    if ((await drafts.get(targetId)) !== undefined)
      throw new Error('目标文章有本地草稿，请先打开文章并保存或处理冲突。');
    if (targetId === document.id) approvedEditorSnapshot.current = editorSnapshotRef.current;
    return true;
  };

  const prepareAgentEdit = async (snapshot: { content: EditorDocument; title: string }) => {
    const unchanged = () =>
      snapshot.title === editorSnapshotRef.current.title &&
      JSON.stringify(snapshot.content) === JSON.stringify(editorSnapshotRef.current.content);
    if (!unchanged()) throw new Error('文章已变化，请重新选择文字或重新发起修改，已输入要求会保留。');
    await beforeOperation('agent');
    if (!unchanged()) throw new Error('同步期间文章已变化，请重新选择文字或重新发起修改，已输入要求会保留。');
    return controller.state().revision;
  };

  const trashDocument = async () => {
    externalSync.requireSettledExternalWrite();
    const trashedDocumentIds = [document.id];
    const receipt = await controller.mutateRevision(baseRevision => trashApi.trash(document.id, baseRevision));
    publishDocumentUndo(queryClient, {
      documentId: document.id,
      accountId: document.ownerId,
      title: editorSnapshot.title,
      revision: receipt.revision,
    });
    await Promise.all(
      trashedDocumentIds.map(documentId =>
        queryClient.cancelQueries({ queryKey: queryKeys.documents.detail(documentId), exact: true }),
      ),
    );
    trashedDocumentIds.forEach(documentId => {
      queryClient.removeQueries({ queryKey: queryKeys.documents.detail(documentId), exact: true });
    });
    await invalidateDocumentMutationQueries(queryClient, 'trash');
  };

  return {
    content: editorSnapshot.content,
    title: editorSnapshot.title,
    draftCheckState: draftRecovery.draftCheckState,
    recoveryDraft: draftRecovery.recoveryDraft,
    recoveryDrafts: draftRecovery.recoveryDrafts,
    selectRecoveryDraft: draftRecovery.selectRecoveryDraft,
    regularRecoveryDraft: draftRecovery.regularRecoveryDraft,
    revisionConflictDraft: draftRecovery.revisionConflictDraft,
    unsupportedDraftError: draftRecovery.unsupportedDraftError,
    editingDisabled:
      draftRecovery.draftCheckState !== 'ready' ||
      draftRecovery.recoveryDraft !== null ||
      replacement !== 'idle' ||
      externalSync.externalWritePending,
    restoreDisabledReason: externalSync.externalWritePending
      ? EXTERNAL_WRITE_PENDING_MESSAGE
      : draftRecovery.unsupportedDraftError !== undefined
        ? '请先升级 DontsApp 并恢复较新版本的本地草稿。'
        : hasPendingUploads
          ? '请先完成或移除正在上传的文件。'
          : undefined,
    conflictBusy: replacement === 'server' || replacement === 'copy',
    conflictActionError: conflictActions.conflictActionError,
    applicationReadError: externalSync.applicationReadError,
    retryExternalWrite: externalSync.retryExternalWrite,
    hasConflict: conflictActions.hasConflict,
    conflictOpen: conflictActions.conflictOpen,
    saveState,
    restoredSeq,
    edit,
    rename,
    updateCompositionState,
    restoreHistory: restoreVersion,
    restoreDraft: conflictActions.restoreDraft,
    keepConflictCopy: conflictActions.keepConflictCopy,
    comparisonLocalDraft: conflictActions.comparisonLocalDraft,
    comparisonServerSnapshot: conflictActions.comparisonServerSnapshot,
    comparisonLoading: conflictActions.comparisonLoading,
    comparisonError: conflictActions.comparisonError,
    acceptServer: conflictActions.acceptServer,
    moveDocument,
    checkpointDocument,
    guardDeparture,
    beforeExport: () => beforeOperation('export'),
    beforePublish: async () => {
      await beforeOperation('publish');
      return controller.state().revision;
    },
    beforeTrash: () => beforeOperation('trash'),
    beforeExternalWrite,
    prepareAgentEdit,
    exportDisabledReason,
    trashDocument,
    retryDraftStorage: () => controller.retryDraftStorage(),
    retrySave: () => controller.flush(),
    hasUnprotectedChanges: controller.hasUnprotectedChanges(),
    retryDraftRead: draftRecovery.retryDraftRead,
    continueWithServer: draftRecovery.continueWithServer,
    showConflict: conflictActions.showConflict,
    dismissConflict: conflictActions.dismissConflict,
    setPendingUploads: (pending: boolean) => {
      pendingUploadsRef.current = pending;
      setHasPendingUploads(pending);
    },
  };
}

import type { EditorDocument } from '@dontsapp/editor';
import { type Dispatch, type RefObject, type SetStateAction, useEffect, useRef, useState } from 'react';
import { PageCreation } from '../creation/page-creation';
import type { DocumentApi, DocumentSnapshot } from '../use-document';
import { useConflictComparison } from './document-session-helpers';
import type { DocumentDraft, DraftRepository } from './draft-store';
import type { SaveController, SaveStatus } from './save-controller';
import type { DraftRecoveryState } from './use-draft-recovery-state';

export function useDocumentConflictActions({
  document,
  title,
  api,
  drafts,
  reload,
  controller,
  saveStatus,
  recoveryDraft,
  regularRecoveryDraft,
  revisionConflictDraft,
  setRecovery,
  setRecoveryDrafts,
  retryDraftRead,
  hasLocalHistory,
  editorSnapshotRef,
  replaceEditorSnapshot,
  publishServerSnapshot,
  beginReplacement,
  finishReplacement,
}: {
  document: DocumentSnapshot;
  title: string;
  api: DocumentApi;
  drafts: DraftRepository;
  reload: () => Promise<DocumentSnapshot>;
  controller: SaveController;
  saveStatus: SaveStatus;
  recoveryDraft: DocumentDraft | null;
  regularRecoveryDraft: DocumentDraft | null;
  revisionConflictDraft: DocumentDraft | null;
  setRecovery: Dispatch<SetStateAction<DraftRecoveryState>>;
  setRecoveryDrafts: Dispatch<SetStateAction<DocumentDraft[]>>;
  retryDraftRead: () => void;
  hasLocalHistory: RefObject<boolean>;
  editorSnapshotRef: RefObject<{ content: EditorDocument; title: string }>;
  replaceEditorSnapshot: (snapshot: Pick<DocumentSnapshot, 'content' | 'title'>) => void;
  publishServerSnapshot: (snapshot: Pick<DocumentSnapshot, 'content' | 'title' | 'revision'>) => void;
  beginReplacement: (kind: 'history' | 'server' | 'copy') => boolean;
  finishReplacement: () => void;
}) {
  const [conflictDismissed, setConflictDismissed] = useState(false);
  const [conflictActionError, setConflictActionError] = useState<string | undefined>();
  const copyIntentsRef = useRef(new Map<string, PageCreation>());

  useEffect(() => {
    if (saveStatus === 'conflict') {
      setConflictDismissed(false);
    }
  }, [saveStatus]);

  const restoreDraft = () => {
    if (regularRecoveryDraft === null) return;
    hasLocalHistory.current = true;
    replaceEditorSnapshot({ content: regularRecoveryDraft.content, title: regularRecoveryDraft.title ?? title });
    setRecovery({ kind: 'ready' });
    void controller
      .edit(regularRecoveryDraft.content, regularRecoveryDraft.title ?? title)
      .then(async () => {
        if (!controller.hasUnprotectedChanges()) {
          await drafts.delete(document.id, regularRecoveryDraft.draftRevision);
          setRecoveryDrafts(candidates =>
            candidates.filter(draft => draft.draftRevision !== regularRecoveryDraft.draftRevision),
          );
        }
      })
      .catch(() => setConflictActionError('恢复已保留，但旧草稿清理失败；重新打开时可再次处理。'));
  };

  const useServerRecovery = async () => {
    if (!beginReplacement('server')) return;
    setConflictActionError(undefined);
    try {
      if (recoveryDraft !== null) await drafts.delete(document.id, recoveryDraft.draftRevision);
      await controller.resolveConflict(document.revision);
      publishServerSnapshot(document);
      retryDraftRead();
    } catch {
      setConflictActionError('无法清除本地草稿，请重试。');
    } finally {
      finishReplacement();
    }
  };

  const keepConflictCopy = async (openCopy?: (id: string) => Promise<void>) => {
    if (!beginReplacement('copy')) return;
    setConflictActionError(undefined);
    let intent: PageCreation | undefined;
    try {
      const draft = revisionConflictDraft;
      const local = draft ?? editorSnapshotRef.current;
      const sourceRevision = draft?.draftRevision ?? controller.pendingDraftRevision();
      if (sourceRevision === undefined) throw new Error('当前副本来源尚未确定，请重试。');
      intent = copyIntentsRef.current.get(sourceRevision) ?? new PageCreation(`copy:${document.id}:${sourceRevision}`);
      copyIntentsRef.current.set(sourceRevision, intent);
      const copy = await intent.create(api, {
        title: `${local.title ?? title} 副本`,
        content: local.content,
      });
      if (openCopy !== undefined) await openCopy(copy.id);
      if (draft === null) await controller.resolveConflict(document.revision, sourceRevision);
      else {
        await drafts.delete(document.id, sourceRevision);
        setRecoveryDrafts(candidates => candidates.filter(candidate => candidate.draftRevision !== sourceRevision));
      }
      intent.finish();
      copyIntentsRef.current.delete(sourceRevision);
      setRecovery(current =>
        current.kind === 'pending' && current.draft.draftRevision === sourceRevision ? { kind: 'ready' } : current,
      );
      return copy.id;
    } catch {
      setConflictActionError(
        intent?.confirmed ? '副本已创建，但打开或草稿清理未完成，请重试。' : '副本创建结果尚未确认，请重试。',
      );
    } finally {
      finishReplacement();
    }
  };

  const useServerConflict = async () => {
    if (!beginReplacement('server')) return;
    setConflictActionError(undefined);
    try {
      const remote = await reload();
      if (revisionConflictDraft !== null) {
        await drafts.delete(document.id, revisionConflictDraft.draftRevision);
        setRecoveryDrafts(candidates =>
          candidates.filter(candidate => candidate.draftRevision !== revisionConflictDraft.draftRevision),
        );
        setRecovery(current =>
          current.kind === 'pending' && current.draft.draftRevision === revisionConflictDraft.draftRevision
            ? { kind: 'ready' }
            : current,
        );
      }
      await controller.resolveConflict(remote.revision);
      publishServerSnapshot(remote);
      setConflictDismissed(false);
    } catch {
      setConflictActionError('无法加载服务器版本，请重试。');
    } finally {
      finishReplacement();
    }
  };

  const hasConflict = saveStatus === 'conflict' || revisionConflictDraft !== null;
  const conflictOpen = hasConflict && !conflictDismissed;
  const { comparisonLocalDraft, comparisonServerSnapshot, comparisonLoading, comparisonError } = useConflictComparison({
    conflictOpen,
    documentId: document.id,
    drafts,
    api,
    controller,
    editorSnapshotRef,
    revisionConflictDraft,
  });

  return {
    conflictActionError,
    hasConflict,
    conflictOpen,
    restoreDraft,
    keepConflictCopy,
    acceptServer: regularRecoveryDraft === null ? useServerConflict : useServerRecovery,
    comparisonLocalDraft,
    comparisonServerSnapshot,
    comparisonLoading,
    comparisonError,
    showConflict: () => setConflictDismissed(false),
    dismissConflict: () => setConflictDismissed(true),
  };
}

import { useEffect, useState } from 'react';
import { type DocumentDraft, type DraftRepository, UnsupportedDraftContentVersionError } from './draft-store';

export type DraftRecoveryState =
  | { kind: 'checking' }
  | { kind: 'error'; error: Error }
  | { kind: 'ready' }
  | { kind: 'pending'; draft: DocumentDraft };

export function useDraftRecoveryState({
  documentId,
  documentRevision,
  drafts,
}: {
  documentId: string;
  documentRevision: number;
  drafts: DraftRepository;
}) {
  const [recoveryDrafts, setRecoveryDrafts] = useState<DocumentDraft[]>([]);
  const [recovery, setRecovery] = useState<DraftRecoveryState>({ kind: 'checking' });
  const [draftCheckAttempt, setDraftCheckAttempt] = useState(0);

  useEffect(() => {
    let active = true;
    setRecovery({ kind: 'checking' });
    void (drafts.list?.(documentId) ?? drafts.get(documentId).then(draft => (draft === undefined ? [] : [draft]))).then(
      candidates => {
        if (active) {
          const draft = candidates[0];
          setRecoveryDrafts(candidates);
          setRecovery(draft === undefined ? { kind: 'ready' } : { kind: 'pending', draft });
        }
      },
      error => {
        if (active) {
          setRecovery({
            kind: 'error',
            error: error instanceof Error ? error : new Error('Unknown local draft error.'),
          });
        }
      },
    );
    return () => {
      active = false;
    };
  }, [documentId, draftCheckAttempt, drafts]);

  const recoveryDraft = recovery.kind === 'pending' ? recovery.draft : null;
  const draftCheckState = recovery.kind === 'pending' ? 'ready' : recovery.kind;
  const draftCheckError = recovery.kind === 'error' ? recovery.error : undefined;
  const revisionConflictDraft =
    recoveryDraft !== null && recoveryDraft.baseRevision !== documentRevision ? recoveryDraft : null;
  const regularRecoveryDraft =
    recoveryDraft !== null && recoveryDraft.baseRevision === documentRevision ? recoveryDraft : null;
  const unsupportedDraftError =
    draftCheckError instanceof UnsupportedDraftContentVersionError ? draftCheckError : undefined;

  return {
    recovery,
    setRecovery,
    recoveryDraft,
    recoveryDrafts,
    setRecoveryDrafts,
    draftCheckState,
    regularRecoveryDraft,
    revisionConflictDraft,
    unsupportedDraftError,
    retryDraftRead: () => setDraftCheckAttempt(attempt => attempt + 1),
    selectRecoveryDraft: (draftRevision: string) => {
      const draft = recoveryDrafts.find(candidate => candidate.draftRevision === draftRevision);
      if (draft !== undefined) setRecovery({ kind: 'pending', draft });
    },
    continueWithServer: () => {
      if (unsupportedDraftError === undefined) setRecovery({ kind: 'ready' });
    },
  };
}

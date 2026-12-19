import { useCallback, useRef } from 'react';
import type { AgentInsertMode } from '../../editor/selection/ask-agent-context';
import type { AgentConversationProps } from './agent-conversation';

export function useConversationWorkspaceCallbacks({
  onOpenWorkspaceOutput,
  onOpenWorkspaceFiles,
  onOpenWorkspaceFile,
  onOpenWorkspaceTrace,
  onOpenProposalReview,
  onOpenDelegatedTask,
  onInsertToDocument,
  onCreatePageFromAnswer,
  beforeConfirm,
}: Pick<
  AgentConversationProps,
  | 'onOpenWorkspaceOutput'
  | 'onOpenWorkspaceFiles'
  | 'onOpenWorkspaceFile'
  | 'onOpenWorkspaceTrace'
  | 'onOpenProposalReview'
  | 'onOpenDelegatedTask'
  | 'onInsertToDocument'
  | 'onCreatePageFromAnswer'
  | 'beforeConfirm'
>) {
  const onOpenWorkspaceOutputRef = useRef(onOpenWorkspaceOutput);
  onOpenWorkspaceOutputRef.current = onOpenWorkspaceOutput;
  const onOpenWorkspaceFilesRef = useRef(onOpenWorkspaceFiles);
  onOpenWorkspaceFilesRef.current = onOpenWorkspaceFiles;
  const onOpenWorkspaceFileRef = useRef(onOpenWorkspaceFile);
  onOpenWorkspaceFileRef.current = onOpenWorkspaceFile;
  const onOpenWorkspaceTraceRef = useRef(onOpenWorkspaceTrace);
  onOpenWorkspaceTraceRef.current = onOpenWorkspaceTrace;
  const onOpenProposalReviewRef = useRef(onOpenProposalReview);
  onOpenProposalReviewRef.current = onOpenProposalReview;
  const onOpenDelegatedTaskRef = useRef(onOpenDelegatedTask);
  onOpenDelegatedTaskRef.current = onOpenDelegatedTask;
  const onInsertToDocumentRef = useRef(onInsertToDocument);
  onInsertToDocumentRef.current = onInsertToDocument;
  const onCreatePageFromAnswerRef = useRef(onCreatePageFromAnswer);
  onCreatePageFromAnswerRef.current = onCreatePageFromAnswer;
  const beforeConfirmRef = useRef(beforeConfirm);
  beforeConfirmRef.current = beforeConfirm;

  return {
    onOpenProposalReviewRef,
    onOpenWorkspaceOutputRef,
    handleOpenWorkspaceOutput: useCallback((sel: Parameters<NonNullable<typeof onOpenWorkspaceOutput>>[0]) => {
      onOpenWorkspaceOutputRef.current?.(sel);
    }, []),
    handleOpenWorkspaceFiles: useCallback((taskId: string) => {
      onOpenWorkspaceFilesRef.current?.(taskId);
    }, []),
    handleOpenWorkspaceFile: useCallback((taskId: string, filePath: string) => {
      onOpenWorkspaceFileRef.current?.(taskId, filePath);
    }, []),
    handleOpenWorkspaceTrace: useCallback((taskId: string) => {
      onOpenWorkspaceTraceRef.current?.(taskId);
    }, []),
    handleOpenDelegatedTask: useCallback((taskId: string, childId: string) => {
      onOpenDelegatedTaskRef.current?.(taskId, childId);
    }, []),
    handleInsertToDocument: useCallback((markdown: string, mode: AgentInsertMode) => {
      return onInsertToDocumentRef.current?.(markdown, mode);
    }, []),
    handleCreatePageFromAnswer: useCallback((markdown: string) => {
      return onCreatePageFromAnswerRef.current?.(markdown);
    }, []),
    handleBeforeConfirm: useCallback((id: string) => beforeConfirmRef.current!(id), []),
  };
}

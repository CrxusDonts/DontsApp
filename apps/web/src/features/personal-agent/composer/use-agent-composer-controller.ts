import { useEffect, useRef, useState } from 'react';
import { matchesMediaQuery } from '../../../ui/use-media-query';
import type { AssetApi } from '../../assets/asset-api';
import { resolveCompactionAvailability } from '../conversation/conversation-compaction-popover';
import type { SendMessageResult } from '../runtime/operation-outcome';
import type { AgentSkillsApi } from '../skills/agent-skills-api';
import type { ApprovalMode } from './agent-approval-control';
import type { AgentDraft, ReplaceTaskTarget, SendOptions } from './agent-draft-storage';
import type { Attachment, SearchAttachments } from './attachment-picker';
import { buildComposerContextActions } from './composer-slash-command-bar';
import type { ComposerCompactionControl } from './composer-toolbar';
import { parseAgentSlashCommand } from './slash-commands';
import { useComposerAttachments } from './use-composer-attachments';
import { useComposerDraft } from './use-composer-draft';
import { useComposerQuickMenuController } from './use-composer-quick-menu-controller';
import { type ReplaceEditRequest, useComposerReplaceEdit } from './use-composer-replace-edit';
import { type ComposerStarter, useComposerStarter } from './use-composer-starter';
import { useComposerSubmit } from './use-composer-submit';

export interface UseAgentComposerControllerOptions {
  scope: string;
  focusEntry?: 'home' | 'new' | undefined;
  draftSyncSeq?: number | undefined;
  running: boolean;
  available: boolean;
  busy: boolean;
  onSend: (
    operationId: string,
    goal: string,
    options?: SendOptions,
  ) => Promise<SendMessageResult | boolean | 'rejected'>;
  onStage?: ((operationId: string, goal: string, options?: SendOptions, draft?: AgentDraft) => boolean) | undefined;
  concurrentSend?: boolean;
  activeTask?: { id: string; goalRevision: number } | undefined;
  onSearch?: SearchAttachments | undefined;
  onSearchCaptures?: SearchAttachments | undefined;
  onLoadTargetDocument?: ((id: string, signal: AbortSignal) => Promise<Attachment & { revision: number }>) | undefined;
  currentDocument?: (Attachment & { revision: number }) | undefined;
  startWithDocument?: boolean;
  currentCapture?: (Attachment & { revision: number }) | undefined;
  initialCaptures?: Attachment[] | undefined;
  approvalControl?:
    | {
        mode: ApprovalMode;
        onChange: (next: ApprovalMode) => void | Promise<unknown>;
        busy?: boolean | undefined;
        error?: string | null | undefined;
      }
    | undefined;
  compactionControl?: ComposerCompactionControl | undefined;
  selectionRevision?: number | undefined;
  starter?: ComposerStarter | undefined;
  onStarterConsumed?: (() => void) | undefined;
  replaceEditRequest?: ReplaceEditRequest | undefined;
  onReplaceEditConsumed?: (() => void) | undefined;
  canStillReplaceTask?: ((target: ReplaceTaskTarget) => boolean) | undefined;
  onSelectionTaskSubmitted?: ((operationId: string, documentId: string) => void) | undefined;
  skillsApi?: AgentSkillsApi | undefined;
  skillsScope: string;
  assetApi?: AssetApi | undefined;
  maxInputAssets: number;
  maxFileBytes: number;
}

export function useAgentComposerController({
  scope,
  focusEntry,
  draftSyncSeq,
  running,
  available,
  busy,
  onSend,
  onStage,
  concurrentSend = false,
  activeTask,
  onSearch,
  onSearchCaptures,
  onLoadTargetDocument,
  currentDocument,
  startWithDocument = false,
  currentCapture,
  initialCaptures,
  approvalControl,
  compactionControl,
  selectionRevision,
  starter,
  onStarterConsumed,
  replaceEditRequest,
  onReplaceEditConsumed,
  canStillReplaceTask,
  onSelectionTaskSubmitted,
  skillsApi,
  skillsScope,
  assetApi,
  maxInputAssets,
  maxFileBytes,
}: UseAgentComposerControllerOptions) {
  const [sending, setSending] = useState(false);
  const [compactingLocal, setCompactingLocal] = useState(false);
  const composing = useRef(false);
  const [isComposingState, setIsComposingState] = useState(false);
  const input = useRef<HTMLTextAreaElement>(null);
  useEffect(() => {
    if (focusEntry && matchesMediaQuery('(hover: hover) and (pointer: fine)')) {
      input.current?.focus({ preventScroll: true });
    }
  }, [focusEntry]);

  const [picker, setPicker] = useState<'page' | 'capture' | null>(null);
  const draftCallbacksRef = useRef({
    onPersist: () => {},
    onScopeReset: (_restoredText: string) => {},
    onNewScopeTransition: (_previousScope: string, _nextScope: string, _nextText?: string) => {},
  });
  const { draft, setDraft, draftRef, scopeRef, storageError, persist } = useComposerDraft({
    scope,
    draftSyncSeq,
    initialDocument:
      startWithDocument &&
      !initialCaptures?.length &&
      !starter?.workflow &&
      !starter?.articleAction &&
      !starter?.targetRef
        ? currentDocument
        : undefined,
    onPersist: () => draftCallbacksRef.current.onPersist(),
    onScopeReset: restoredText => draftCallbacksRef.current.onScopeReset(restoredText),
    onNewScopeTransition: (previousScope, nextScope, nextText) =>
      draftCallbacksRef.current.onNewScopeTransition(previousScope, nextScope, nextText),
  });

  const contexts = draft.options?.contexts ?? [];
  const captures = draft.options?.captures ?? [];
  const inputAssets = draft.inputAssets ?? [];
  const selectedSkills = draft.selectedSkills ?? [];
  const full = contexts.length + captures.length >= 5;
  const executionInputs = draft.options?.executionInputs;
  const workflow = draft.options?.workflow;

  const compactingNow = Boolean(compactionControl?.compacting || compactingLocal);
  const compactionAvailability = resolveCompactionAvailability(
    compactionControl ? { ...compactionControl, compacting: compactingNow } : undefined,
  );
  const parsedSlashCommand = parseAgentSlashCommand(draft.text);
  const isCompactCommand = parsedSlashCommand?.kind === 'compact';

  const frozenInput = !!draft.operationId || (!onStage && sending);

  const attachments = useComposerAttachments({
    assetApi,
    draftRef,
    persist,
    focusInput: () => input.current?.focus({ preventScroll: true }),
    contexts,
    full,
    frozenInput,
    blocked: frozenInput || !!workflow,
    maxInputAssets,
    maxFileBytes,
  });

  const hasPendingUploads = attachments.pendingUploads.length > 0;
  const starterState = useComposerStarter({
    scope,
    draft,
    draftRef,
    persist,
    frozenInput,
    full,
    storageError,
    available,
    busy,
    sending,
    hasPendingUploads,
    approvalMode: approvalControl?.mode,
    selectionRevision,
    currentDocument,
    currentCapture,
    initialCaptures,
    starter,
    onStarterConsumed,
    onSearch,
    onLoadTargetDocument,
    inputRef: input,
  });

  const quickMenuState = useComposerQuickMenuController({
    draft,
    frozenInput,
    isComposingState,
    full,
    skillsApi,
    skillsScope,
    hasSystemCommands: true,
    commandAvailability: {
      compactDisabled: !compactionAvailability.canCompact,
      compactDisabledReason: compactionAvailability.disabledReason,
    },
    onSearch,
    onSearchCaptures,
    persist,
    setAttachmentError: attachments.setAttachmentError,
    inputRef: input,
  });

  const replaceEdit = useComposerReplaceEdit({
    scope,
    scopeRef,
    draft,
    draftRef,
    persist,
    frozenInput,
    storageError,
    inputRef: input,
    setCaret: quickMenuState.setCaret,
    setDismissedTrigger: quickMenuState.setDismissedTrigger,
    replaceEditRequest,
    onReplaceEditConsumed,
    canStillReplaceTask,
  });

  const filesFull = inputAssets.length + attachments.pendingUploads.length >= maxInputAssets;
  const targetRef = draft.options?.targetRef;
  const targetRefMeta = draft.options?.targetRefMeta;
  const outputContext = draft.options?.outputContext;
  const documentDraft = draft.options?.documentDraft;
  const isRework = Boolean(draft.options?.rework);
  const canSupplement =
    !!activeTask &&
    !replaceEdit.replaceTask &&
    !isCompactCommand &&
    !frozenInput &&
    !isComposingState &&
    !!draft.text.trim() &&
    !workflow &&
    !draft.selection &&
    !hasPendingUploads &&
    contexts.length + captures.length + inputAssets.length + selectedSkills.length === 0 &&
    (!executionInputs || (!!executionInputs.readOnly && !executionInputs.inputAssetIds?.length)) &&
    !targetRef &&
    !outputContext &&
    !documentDraft &&
    !isRework;

  const { send, handlePrefillCompact } = useComposerSubmit({
    draftRef,
    scopeRef,
    composing,
    inputRef: input,
    setDraft,
    persist,
    setCaret: quickMenuState.setCaret,
    setDismissedTrigger: quickMenuState.setDismissedTrigger,
    frozenInput,
    running,
    available,
    busy,
    concurrentSend,
    hasPendingUploads,
    hasArticleTargetSource: Boolean(starterState.articleTargetSource),
    canSupplement,
    activeTask,
    approvalMode: approvalControl?.mode,
    selectionRevision,
    compactionControl,
    compactionAvailability,
    compactingLocal,
    setCompactingLocal,
    setSending,
    onSend,
    onStage,
    onSelectionTaskSubmitted,
    onSubmitted: replaceEdit.clearReplaceBackup,
  });

  draftCallbacksRef.current = {
    onPersist: starterState.clearAutoSendStarter,
    onScopeReset: restoredText => {
      replaceEdit.clearReplaceBackup();
      starterState.resetStarterState();
      quickMenuState.setDismissedTrigger(null);
      setPicker(null);
      attachments.resetAttachments();
      quickMenuState.setCaret(restoredText.length);
    },
    onNewScopeTransition: (previousScope, nextScope, nextText) => {
      starterState.migrateInitialCapturesScope(previousScope, nextScope);
      if (nextText !== undefined) {
        quickMenuState.setCaret(current => Math.min(current, nextText.length));
      }
    },
  };

  const contextActions = buildComposerContextActions({
    persist,
    frozenInput,
    full,
    onAfterAdd: () => {
      setPicker(null);
      input.current?.focus({ preventScroll: true });
    },
  });

  // 现代浏览器由 Textarea 的 field-sizing: content 原生自适应高度，仅在不支持时回退到 JS 测量。
  useEffect(() => {
    if (!input.current) return;
    if (typeof CSS !== 'undefined' && typeof CSS.supports === 'function' && CSS.supports('field-sizing', 'content')) {
      input.current.style.height = '';
      return;
    }
    input.current.style.height = 'auto';
    input.current.style.height = `${Math.min(input.current.scrollHeight, 184)}px`;
  }, [draft.text]);

  const sendLabel = draft.operationId
    ? '核实并重试'
    : replaceEdit.replaceTask
      ? '发送'
      : running
        ? '排队为新任务'
        : '发送';
  const hasSendTarget = !!draft.text.trim() || !!starterState.articlePrompt;
  const compactTooLong = parsedSlashCommand?.kind === 'compact' && parsedSlashCommand.tooLong;
  const sendDisabled = isCompactCommand
    ? compactTooLong || compactingNow || frozenInput || storageError
    : (sending && !concurrentSend) ||
      (busy && !concurrentSend) ||
      !available ||
      !hasSendTarget ||
      storageError ||
      !!starterState.articleTargetSource ||
      hasPendingUploads;

  return {
    input,
    composing,
    setIsComposingState,
    picker,
    setPicker,
    draft,
    draftRef,
    storageError,
    persist,
    sending,
    compactingLocal,
    compactingNow,
    compactionAvailability,
    parsedSlashCommand,
    frozenInput,
    contexts,
    captures,
    inputAssets,
    selectedSkills,
    full,
    filesFull,
    executionInputs,
    workflow,
    targetRef,
    targetRefMeta,
    outputContext,
    documentDraft,
    isRework,
    hasPendingUploads,
    canSupplement,
    sendLabel,
    hasSendTarget,
    sendDisabled,
    send,
    handlePrefillCompact,
    contextActions,
    attachments,
    starterState,
    quickMenuState,
    replaceEdit,
  };
}

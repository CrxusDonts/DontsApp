import type { AssetApi } from '../../assets/asset-api';
import { Composer } from '../designme/composer';
import type { SendMessageResult } from '../runtime/operation-outcome';
import type { AgentSkillsApi } from '../skills/agent-skills-api';
import { MAX_SELECTED_SKILLS } from '../skills/skill-frontmatter';
import type { ApprovalMode } from './agent-approval-control';
import type { AgentDraft, ReplaceTaskTarget, SendOptions } from './agent-draft-storage';
import type { AgentModelChoice } from './agent-model-control';
import { type Attachment, AttachmentPicker, type SearchAttachments } from './attachment-picker';
import { ComposerContextArea, ComposerStatusNotices } from './composer-context-chips';
import { ComposerQuickMenu } from './composer-quick-menu';
import {
  ComposerArticleTargetPicker,
  ComposerSlashCommandBar,
  handleComposerTextareaKeyDown,
} from './composer-slash-command-bar';
import { type ComposerCompactionControl, ComposerToolbar } from './composer-toolbar';
import { ComposerDropOverlay } from './file-upload-bar';
import { useAgentComposerController } from './use-agent-composer-controller';
import type { ReplaceEditRequest } from './use-composer-replace-edit';
import type { ComposerStarter } from './use-composer-starter';

export type { ReplaceTaskTarget, SendOptions } from './agent-draft-storage';
export { DONTSAPP_DOCUMENT_DRAG_MIME } from './use-composer-attachments';
export type { ReplaceEditRequest } from './use-composer-replace-edit';

export function AgentComposer({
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
  modelName,
  modelChoice,
  approvalControl,
  compactionControl,
  selectionRevision,
  onStop,
  stopLabel = '停止',
  starter,
  onStarterConsumed,
  replaceEditRequest,
  onReplaceEditConsumed,
  canStillReplaceTask,
  onSelectionTaskSubmitted,
  skillsApi,
  skillsScope = scope,
  assetApi,
  maxInputAssets = 5,
  maxFileBytes = 6 * 1024 * 1024,
}: {
  focusEntry?: 'home' | 'new' | undefined;
  draftSyncSeq?: number | undefined;
  skillsApi?: AgentSkillsApi | undefined;
  skillsScope?: string | undefined;
  assetApi?: AssetApi | undefined;
  maxInputAssets?: number | undefined;
  maxFileBytes?: number | undefined;
  scope: string;
  running: boolean;
  available: boolean;
  busy: boolean;
  onSend: (
    operationId: string,
    goal: string,
    options?: SendOptions,
  ) => Promise<SendMessageResult | boolean | 'rejected'>;
  onStage?: (operationId: string, goal: string, options?: SendOptions, draft?: AgentDraft) => boolean;
  concurrentSend?: boolean;
  activeTask?: { id: string; goalRevision: number } | undefined;
  onSearch?: SearchAttachments | undefined;
  onSearchCaptures?: SearchAttachments | undefined;
  onLoadTargetDocument?: ((id: string, signal: AbortSignal) => Promise<Attachment & { revision: number }>) | undefined;
  currentDocument?: (Attachment & { revision: number }) | undefined;
  currentCapture?: (Attachment & { revision: number }) | undefined;
  startWithDocument?: boolean;
  initialCaptures?: Attachment[] | undefined;
  modelName?: string | undefined;
  selectionRevision?: number | undefined;
  modelChoice?: AgentModelChoice | undefined;
  approvalControl?:
    | {
        mode: ApprovalMode;
        onChange: (next: ApprovalMode) => void | Promise<unknown>;
        busy?: boolean | undefined;
        error?: string | null | undefined;
      }
    | undefined;
  compactionControl?: ComposerCompactionControl | undefined;
  onStop?: (() => void) | undefined;
  stopLabel?: string | undefined;
  onSelectionTaskSubmitted?: ((operationId: string, documentId: string) => void) | undefined;
  starter?: ComposerStarter | undefined;
  onStarterConsumed?: (() => void) | undefined;
  replaceEditRequest?: ReplaceEditRequest | undefined;
  onReplaceEditConsumed?: (() => void) | undefined;
  canStillReplaceTask?: ((target: ReplaceTaskTarget) => boolean) | undefined;
}) {
  const controller = useAgentComposerController({
    scope,
    focusEntry,
    draftSyncSeq,
    running,
    available,
    busy,
    onSend,
    onStage,
    concurrentSend,
    activeTask,
    onSearch,
    onSearchCaptures,
    onLoadTargetDocument,
    currentDocument,
    startWithDocument,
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
  });

  const {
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
  } = controller;

  return (
    <div className="designme-agent @container shrink-0 px-3 pb-3 pt-1 @min-[420px]:px-4">
      <Composer
        ref={attachments.zone.root.ref}
        onDragEnter={attachments.handleDragEnter}
        onDragOver={attachments.handleDragOver}
        onDragLeave={attachments.handleDragLeave}
        onDrop={attachments.handleDrop}
        data-over={attachments.dragMode ? true : undefined}
        onSubmit={refocus => void send(false, refocus)}
        busy={running}
        stopLabel={stopLabel}
        onStop={onStop}
        stopDisabled={busy}
        showSend={!running || hasSendTarget}
        canSend={!sendDisabled}
        sendLabel={sendLabel}
        textarea={{
          'ref': input,
          'aria-label': '给 Agent 发送消息',
          'aria-expanded': quickMenuState.quickTrigger ? true : undefined,
          'aria-activedescendant':
            quickMenuState.quickTrigger && quickMenuState.quickMenu.activeIndex >= 0
              ? quickMenuState.quickMenuId + '-option-' + quickMenuState.quickMenu.activeIndex
              : undefined,
          'aria-controls': quickMenuState.quickTrigger ? quickMenuState.quickMenuId : undefined,
          'rows': 1,
          'maxLength': 18000,
          'value': draft.text,
          'readOnly': frozenInput,
          'placeholder':
            starterState.articlePrompt ||
            (workflow?.type === 'replace_article_diagram'
              ? '描述你想怎样修改这张图…'
              : running
                ? '输入新的任务…'
                : '输入消息… @ 引用，/ 命令或技能'),
          'onPaste': attachments.handlePaste,
          'onChange': event => {
            const nextValue = event.target.value;
            const nextCaret = event.target.selectionStart ?? nextValue.length;
            quickMenuState.setCaret(nextCaret);
            persist(prev => ({ ...prev, text: nextValue }));
            starterState.setAdjustmentTooLong(false);
          },
          'onSelect': event => {
            quickMenuState.setCaret(event.currentTarget.selectionStart ?? event.currentTarget.value.length);
          },
          'onClick': event => {
            quickMenuState.setCaret(event.currentTarget.selectionStart ?? event.currentTarget.value.length);
          },
          'onCompositionStart': () => {
            composing.current = true;
            setIsComposingState(true);
          },
          'onCompositionEnd': event => {
            composing.current = false;
            setIsComposingState(false);
            quickMenuState.setCaret(event.currentTarget.selectionStart ?? event.currentTarget.value.length);
          },
          'onKeyDown': event =>
            handleComposerTextareaKeyDown({
              event,
              composing: composing.current,
              quickTrigger: quickMenuState.quickTrigger,
              activeQuickItem: quickMenuState.quickMenu.activeItem,
              navigate: quickMenuState.quickMenu.navigation.onKeyDown,
              dismissTrigger: quickMenuState.setDismissedTrigger,
              selectQuickItem: quickMenuState.selectQuickMenuItem,
            }),
        }}
        toolbar={
          <ComposerToolbar
            readOnly={!!executionInputs?.readOnly}
            onToggleReadOnly={
              !executionInputs?.readOnly &&
              (workflow || documentDraft || isRework || executionInputs?.deliveries?.length)
                ? undefined
                : () =>
                    persist(prev => {
                      const next = { ...prev.options?.executionInputs };
                      if (next.readOnly) delete next.readOnly;
                      else next.readOnly = true;
                      return {
                        ...prev,
                        options: { ...prev.options, executionInputs: Object.keys(next).length ? next : undefined },
                      };
                    })
            }
            frozenInput={frozenInput}
            hasWorkflow={!!workflow}
            filesFull={filesFull}
            canUpload={attachments.canUpload}
            maxInputAssets={maxInputAssets}
            full={full}
            canSearchPages={!!onSearch}
            canSearchCaptures={!!onSearchCaptures}
            pickerOpen={!!picker}
            canSupplement={canSupplement}
            sendDisabled={sendDisabled}
            running={running}
            hasSendTarget={hasSendTarget}
            approvalControl={approvalControl}
            modelChoice={modelChoice}
            modelName={modelName}
            compactionControl={compactionControl}
            compactingLocal={compactingLocal}
            onPrefillCompact={handlePrefillCompact}
            onSelectLocalFiles={() => attachments.zone.fileInput.current?.click()}
            onOpenPicker={kind => setPicker(kind)}
            onSupplement={() => void send(true)}
          />
        }
      >
        <input {...attachments.zone.input} aria-label="选择本地文件" />
        <ComposerDropOverlay visible={attachments.dragMode !== null} mode={attachments.dragMode ?? 'file'} />
        {quickMenuState.quickTrigger && (
          <ComposerQuickMenu
            id={quickMenuState.quickMenuId}
            mode={quickMenuState.quickTrigger.mode}
            query={quickMenuState.quickTrigger.query}
            items={quickMenuState.quickMenu.items}
            loading={quickMenuState.quickMenu.loading}
            error={quickMenuState.quickMenu.error}
            hasSkillsCapability={Boolean(skillsApi)}
            navigation={quickMenuState.quickMenu.navigation}
            activeIndex={quickMenuState.quickMenu.activeIndex}
            contextLimitReached={full}
            skillLimitReached={selectedSkills.length >= MAX_SELECTED_SKILLS}
            onHoverIndex={quickMenuState.quickMenu.setActiveIndex}
            onSelect={quickMenuState.selectQuickMenuItem}
          />
        )}
        {parsedSlashCommand && (
          <ComposerSlashCommandBar
            parsedSlashCommand={parsedSlashCommand}
            compactingNow={compactingNow}
            compactionAvailability={compactionAvailability}
          />
        )}
        <ComposerContextArea
          replaceTask={replaceEdit.replaceTask}
          onCancelReplaceTask={replaceEdit.cancelReplaceTask}
          workflow={workflow}
          currentDocument={currentDocument}
          currentCapture={currentCapture}
          contexts={contexts}
          captures={captures}
          inputAssets={inputAssets}
          pendingUploads={attachments.pendingUploads}
          selectedSkills={selectedSkills}
          outputContext={outputContext}
          documentDraft={documentDraft}
          targetRef={targetRef}
          targetRefMeta={targetRefMeta}
          isRework={isRework}
          selection={draft.selection}
          frozenInput={frozenInput}
          full={full}
          canSelectArticleTarget={!!(onSearch && onLoadTargetDocument)}
          onQuickAttach={contextActions.addAttachment}
          onClearWorkflow={contextActions.clearWorkflow}
          onClearOutputContext={contextActions.clearOutputContext}
          onOpenArticleTargetPicker={source => starterState.setArticleTargetSource({ source, autoSend: false })}
          onClearDocumentDraft={contextActions.clearDocumentDraft}
          onToggleRework={contextActions.toggleRework}
          onClearTargetRef={contextActions.clearTargetRef}
          onRemoveAttachment={contextActions.removeAttachment}
          onClearSelection={contextActions.clearSelection}
          onRemoveSkill={contextActions.removeSelectedSkill}
          onRemoveUploadedFile={attachments.removeUploadedFile}
          onRetryPendingUpload={attachments.retryPendingUpload}
          onRemovePendingUpload={attachments.removePendingUpload}
        />
      </Composer>
      <ComposerStatusNotices
        attachmentError={attachments.attachmentError}
        adjustmentTooLong={starterState.adjustmentTooLong}
        selectionError={starterState.selectionError}
        hasWorkflowStarter={!!starter?.workflow}
        storageError={storageError}
        onRetrySaveDraft={() => persist(prev => prev)}
      />
      {picker && (
        <AttachmentPicker
          key={picker}
          kind={picker}
          search={(picker === 'page' ? onSearch : onSearchCaptures)!}
          onAdd={item => contextActions.addAttachment(picker, item)}
          onClose={() => setPicker(null)}
          onRestoreFocus={() => input.current?.focus({ preventScroll: true })}
        />
      )}
      {starterState.articleTargetSource && onSearch && onLoadTargetDocument && (
        <ComposerArticleTargetPicker
          source={starterState.articleTargetSource.source}
          autoSend={starterState.articleTargetSource.autoSend}
          onSearch={onSearch}
          onLoadTargetDocument={onLoadTargetDocument}
          draftRef={draftRef}
          available={available}
          busy={busy}
          sending={sending}
          hasPendingUploads={hasPendingUploads}
          bypassApproval={starterState.bypassApproval}
          selectArticleDraft={starterState.selectArticleDraft}
          queueArticleDraftAutoSend={starterState.queueArticleDraftAutoSend}
          onClearArticleTargetSource={() => starterState.setArticleTargetSource(undefined)}
          inputRef={input}
        />
      )}
    </div>
  );
}

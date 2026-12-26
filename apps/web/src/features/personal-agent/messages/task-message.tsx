import type { BackendComponents } from '@dontsapp/api-client';
import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { memo, type ReactNode, useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type { AgentInsertMode } from '../../editor/selection/ask-agent-context';
import { LiveAnswer, Message, MessageActions, MessageContent } from '../designme/message';
import { SourceStack } from '../designme/sources';
import type { PersonalAgentApi } from '../personal-agent-api';
import { articleReceipt, hasArticleReceipt, isArticleProposal } from '../proposals/document-receipt';
import type { ActionOutcome } from '../runtime/operation-outcome';
import type { ConversationMessage, PersonalTask, WorkRef, WorkRefSummary } from '../runtime/task-stream';
import { ScheduleRunEvent } from '../schedules/schedule-run-event';
import { partitionChatDeliverableOutputs } from '../workspace/workspace-state';
import type { WorkspaceOutputSelection } from '../workspace/workspace-types';
import { prepareAgentCitations } from './citation-markdown';
import { ConversationForkMenu } from './conversation-fork-menu';
import type { ExecutionApi } from './execution-item';
import { WorkRefContext } from './inline-work-ref-chip';
import { InstructionEditor } from './instruction-editor';
import { extractInteractiveAnswer } from './interactive-answer';
import { InteractiveAnswerView } from './interactive-answer-view';
import { MarkdownStreamingContext } from './markdown-code-block';
import { MaterialViewer } from './material-viewer';
import { ClosedMessage, InterimMarkdown, mergeMessages } from './message-history';
import { SentReferences } from './sent-references';
import {
  CopyButton,
  type QuickVisualFollowUp,
  QuickVisualFollowUpMenu,
  type SaveAnswerCapturePayload,
  SaveAnswerMenu,
} from './task-answer-actions';
import { TaskBanner } from './task-banner';
import { TaskFiles } from './task-files';
import { CitationContext, describeSource, TaskAnswerMarkdown } from './task-message-citations';
import { TaskMessageAttachments, TaskMessageDeliveryLinks } from './task-message-deliveries';
import { TaskProgress } from './task-progress';

const NOOP = () => {};

export const TaskMessage = memo(function TaskMessage({
  task,
  triggerMessage,
  busy,
  pending,
  save,
  read,
  cancel,
  resume,
  createdSchedules,
  executionActions,
  executionApi,
  approvalScope,
  delegatedTasks,
  articleProposals,
  assistantExtras,
  recovery,
  onOpenWorkspaceOutput,
  onModifyOutput,
  onOpenWorkspaceFiles,
  onOpenWorkspaceFile,
  onOpenWorkspaceTrace,
  onOpenWorkRef,
  activeWorkspaceOutput,
  references,
  onInsertToDocument,
  onCreatePageFromAnswer,
  onSaveCapture,
  onOpenCapture,
  onOpenDocument,
  onQuickVisualFollowUp,
  onEditLatest,
  canReplaceSelection = false,
  isLatest = false,
}: {
  task: PersonalTask;
  createdSchedules?: number | undefined;
  triggerMessage?: ConversationMessage | undefined;
  approvalScope?: string | undefined;
  delegatedTasks?: ReactNode;
  articleProposals?: ReactNode;
  assistantExtras?: ReactNode;
  recovery?: ReactNode;
  onOpenWorkspaceOutput?: ((selection: WorkspaceOutputSelection) => void) | undefined;
  onOpenWorkspaceFiles?: (() => void) | undefined;
  onOpenWorkspaceFile?: ((filePath: string) => void) | undefined;
  onOpenWorkspaceTrace?: (() => void) | undefined;
  onOpenWorkRef?: ((ref: WorkRef) => void) | undefined;
  onModifyOutput?:
    | ((output: BackendComponents['schemas']['AgentWorkspaceOutput'], rework?: boolean) => void)
    | undefined;
  activeWorkspaceOutput?: WorkspaceOutputSelection | null | undefined;
  references?: readonly WorkRefSummary[] | undefined;
  onInsertToDocument?: ((markdown: string, mode: AgentInsertMode) => void | Promise<void>) | undefined;
  onCreatePageFromAnswer?: ((markdown: string) => string | void | Promise<string | void>) | undefined;
  onSaveCapture?: ((payload: SaveAnswerCapturePayload) => Promise<{ id: string }>) | undefined;
  onOpenCapture?: ((captureId: string) => void) | undefined;
  onOpenDocument?: ((documentId: string) => void) | undefined;
  onQuickVisualFollowUp?: QuickVisualFollowUp | undefined;
  onEditLatest?: (() => void) | undefined;
  canReplaceSelection?: boolean | undefined;
  isLatest?: boolean | undefined;
  busy: boolean;
  pending: string | null;
  save: (goal: string) => Promise<ActionOutcome>;
  read: PersonalAgentApi['material'];
  cancel?: (() => void) | undefined;
  resume?: (() => void) | undefined;
  executionActions?: ReactNode;
  executionApi?: ExecutionApi | undefined;
}) {
  const [selected, setSelected] = useState<{ taskId: string; materialId: string } | null>(null);
  const openSource = useCallback(
    (materialId: string) => {
      const source = task.usedSources?.find(item => item.material.id === materialId);
      if (source) setSelected({ taskId: source.sourceTaskId, materialId });
    },
    [task.usedSources],
  );
  const [editing, setEditing] = useState(false);
  const editTrigger = useRef<HTMLButtonElement>(null);
  const restoreEditFocus = useRef(false);
  const closeEdit = useCallback(() => {
    restoreEditFocus.current = true;
    setEditing(false);
  }, []);
  const openEdit = useCallback(() => setEditing(true), []);
  const closeSelected = useCallback(() => setSelected(null), []);
  useEffect(() => {
    if (editing) restoreEditFocus.current = true;
    setEditing(false);
  }, [task.goalRevision]);
  useEffect(() => {
    if (!editing && restoreEditFocus.current) {
      editTrigger.current?.focus({ preventScroll: true });
      restoreEditFocus.current = false;
    }
  }, [editing]);
  const active = task.status === 'running' || task.status === 'stopping';
  const rawText = task.answer ?? (active && task.currentMessageId ? (task.currentText ?? '') : '');
  const { markdown: text, interactive } = useMemo(
    () => extractInteractiveAnswer(rawText, task.status === 'completed' && Boolean(task.answer)),
    [rawText, task.status, task.answer],
  );
  const closedMessages = useMemo(() => {
    if (rawText) return [];
    const merged = mergeMessages(task.messageHistory?.items ?? [], task.closedMessages ?? []);
    return merged.filter(item => item.text.trim().length > 0);
  }, [rawText, task.messageHistory?.items, task.closedMessages]);
  const unclosedText =
    !rawText &&
    !active &&
    task.currentText &&
    (task.currentMessageId ? !closedMessages.some(item => item.id === task.currentMessageId) : !closedMessages.length)
      ? task.currentText
      : '';
  const usedMaterials = useMemo(() => task.usedSources?.map(item => item.material) ?? [], [task.usedSources]);
  const { numbers, ordered, displayText, copyText } = useMemo(() => {
    const titles = new Map(usedMaterials.map(material => [material.id, describeSource(material).primary]));
    const citations = prepareAgentCitations(text, titles, active);
    const nextNumbers = citations.numbers;
    const nextOrdered = [...usedMaterials].sort(
      (a, b) => (nextNumbers.get(a.id) ?? Infinity) - (nextNumbers.get(b.id) ?? Infinity),
    );
    for (const material of nextOrdered) {
      if (!nextNumbers.has(material.id)) nextNumbers.set(material.id, nextNumbers.size + 1);
    }
    return { ...citations, ordered: nextOrdered };
  }, [text, usedMaterials, active]);
  const citationContextValue = useMemo(
    () => ({ numbers, materials: usedMaterials, open: openSource }),
    [numbers, usedMaterials, openSource],
  );
  const deliveries = task.deliveries ?? [];
  const { primaryOutputs, secondaryOutputs, outputDeliveries } = useMemo(
    () => partitionChatDeliverableOutputs(task.id, task.workspaceOutputs ?? [], deliveries),
    [task.id, task.workspaceOutputs, deliveries],
  );
  const hasDeliverableFiles = primaryOutputs.length > 0 || outputDeliveries.length > 0;
  const workRefContextValue = useMemo(
    () => ({
      taskId: task.id,
      outputs: task.workspaceOutputs,
      deliveries,
      references,
      activeOutput: activeWorkspaceOutput,
      onOpenWorkspaceOutput,
      onOpenWorkRef,
    }),
    [
      task.id,
      task.workspaceOutputs,
      deliveries,
      references,
      activeWorkspaceOutput,
      onOpenWorkspaceOutput,
      onOpenWorkRef,
    ],
  );
  const openableNonOutputDeliveries = useMemo(
    () =>
      deliveries.filter(
        item =>
          (item.status === 'delivered' || item.status === 'draft') &&
          item.ref != null &&
          (!articleProposals || !hasArticleReceipt(item, task.proposals ?? [])) &&
          (item.ref.refType === 'document' || item.ref.refType === 'capture'),
      ),
    [deliveries, articleProposals, task.proposals],
  );
  const hasPrimaryObject =
    openableNonOutputDeliveries.length > 0 ||
    !!task.proposals?.some(
      proposal =>
        isArticleProposal(proposal) &&
        (proposal.status === 'pending' ||
          proposal.status === 'executing' ||
          proposal.status === 'unknown' ||
          !!articleReceipt(proposal)),
    );
  const sourceRef =
    task.sourceRef?.ref.refType === 'output' &&
    !triggerMessage?.sentReferences?.some(item => item.ref.refType === 'output' && item.purpose === 'edit_target')
      ? task.sourceRef
      : null;
  const sourceRefActive = ['queued', 'running', 'stopping', 'waiting_confirmation'].includes(task.status);
  const sourceRefLabel = sourceRef
    ? `${sourceRefActive ? '正在修改' : '基于'}《${sourceRef.title}》${sourceRef.versionLabel ?? ''}`
    : null;
  const question =
    task.wakeStartedAt && triggerMessage ? null : (
      <Message
        from={task.scheduleTrigger ? 'system' : triggerMessage ? 'user' : 'task'}
        className={cn('flex-col gap-1.5', triggerMessage && !task.scheduleTrigger && 'items-end')}
      >
        {task.scheduleTrigger && <ScheduleRunEvent task={task} trigger={task.scheduleTrigger} />}
        {!task.scheduleTrigger && !triggerMessage && <span className="text-xs text-muted-foreground">任务目标</span>}
        <TaskMessageAttachments
          task={task}
          sourceRef={sourceRef}
          sourceRefLabel={sourceRefLabel}
          onOpenWorkRef={onOpenWorkRef}
        />
        {!task.scheduleTrigger && (!editing || task.status !== 'queued') && (
          <MessageContent className="whitespace-pre-wrap break-words [overflow-wrap:anywhere]">
            {triggerMessage?.content ?? task.goal}
          </MessageContent>
        )}
        {task.readOnly && <span className="text-xs text-muted-foreground">仅本次任务只读</span>}
        <SentReferences references={triggerMessage?.sentReferences} open={onOpenWorkRef} />
        {task.status === 'queued' && !task.workflow && (
          <div hidden={!editing} className="w-full">
            <InstructionEditor
              key={task.goalRevision}
              inline
              active={editing}
              initialGoal={task.goal}
              pending={pending}
              busy={busy}
              save={save}
              close={closeEdit}
            />
          </div>
        )}
        <MessageActions
          className={
            task.status === 'queued'
              ? 'opacity-100'
              : onEditLatest
                ? 'opacity-55 group-hover/message:opacity-100 group-focus-within/message:opacity-100 pointer-coarse:opacity-100'
                : undefined
          }
        >
          {task.status === 'queued' && !task.workflow && !editing && (
            <Button
              size="sm"
              variant="ghost"
              ref={editTrigger}
              aria-label="编辑消息"
              className="h-6 px-1.5 text-[11px] text-da-fg-muted hover:text-da-fg"
              disabled={busy}
              onClick={() => setEditing(true)}
            >
              编辑
            </Button>
          )}
          {task.status !== 'queued' && onEditLatest && (
            <Button
              type="button"
              size="sm"
              variant="ghost"
              aria-label="编辑消息"
              data-slot="edit-latest-message-button"
              className="h-6 px-1.5 text-[11px] text-da-fg-muted hover:text-da-fg"
              disabled={busy}
              onClick={onEditLatest}
            >
              编辑
            </Button>
          )}
          <CopyButton
            text={task.scheduleTrigger ? task.goal : (triggerMessage?.content ?? task.goal)}
            label={triggerMessage && !task.scheduleTrigger ? '复制消息' : '复制任务目标'}
            compact
          />
          {!editing && (
            <ConversationForkMenu anchor={{ kind: 'task_goal', id: task.id, goalRevision: task.goalRevision }} />
          )}
        </MessageActions>
      </Message>
    );
  return (
    <>
      {question}
      <Message from="assistant">
        <MessageContent>
          {task.status === 'queued' ? (
            <TaskBanner
              status={task.status}
              blocker={task.blocker}
              blockerMessage={task.blockerMessage}
              busy={busy}
              cancel={cancel ?? NOOP}
              resume={task.canResume ? resume : undefined}
              workflow={task.workflow}
              recovery={recovery}
            />
          ) : (
            <TaskProgress
              task={task}
              hasText={!!text}
              createdSchedules={createdSchedules}
              executionActions={executionActions}
              api={executionApi}
              scope={approvalScope}
              onOpenWorkspaceFile={onOpenWorkspaceFile}
              onOpenWorkspaceTrace={onOpenWorkspaceTrace}
            />
          )}
          {delegatedTasks}
          {(closedMessages.length > 0 ||
            unclosedText ||
            text ||
            interactive ||
            articleProposals ||
            openableNonOutputDeliveries.length > 0 ||
            hasDeliverableFiles ||
            secondaryOutputs.length > 0 ||
            ordered.length > 0) && (
            <div className="group grid min-w-0 grid-cols-1 gap-3">
              {(closedMessages.length > 0 || unclosedText) && (
                <WorkRefContext.Provider value={workRefContextValue}>
                  <div data-slot="interim-prose" className="space-y-2.5">
                    {closedMessages.map(message => (
                      <ClosedMessage key={message.id} message={message} />
                    ))}
                    {unclosedText && <InterimMarkdown text={unclosedText} />}
                  </div>
                </WorkRefContext.Provider>
              )}
              {text || interactive ? (
                <div className="min-w-0">
                  <LiveAnswer data-streaming={active}>
                    <MarkdownStreamingContext.Provider value={active}>
                      <CitationContext.Provider value={citationContextValue}>
                        <WorkRefContext.Provider value={workRefContextValue}>
                          <TaskAnswerMarkdown text={displayText} />
                          {interactive && <InteractiveAnswerView key={rawText} demo={interactive} />}
                        </WorkRefContext.Provider>
                      </CitationContext.Provider>
                    </MarkdownStreamingContext.Provider>
                  </LiveAnswer>
                  {active && (
                    <span
                      aria-label="正在输出"
                      className="mt-1 inline-block size-2.5 rounded-full bg-da-accent-fg align-middle motion-safe:animate-pulse"
                    />
                  )}
                </div>
              ) : null}
              {articleProposals}
              <TaskMessageDeliveryLinks deliveries={openableNonOutputDeliveries} onOpenWorkRef={onOpenWorkRef} />
              <TaskFiles
                key={task.id}
                taskId={task.id}
                outputs={primaryOutputs}
                secondaryOutputs={secondaryOutputs}
                deliveries={outputDeliveries}
                hasPrimaryObject={hasPrimaryObject}
                activeOutput={activeWorkspaceOutput}
                openOutput={onOpenWorkspaceOutput}
                modifyOutput={onModifyOutput}
                openWorkspaceFiles={onOpenWorkspaceFiles}
                openWorkspaceFile={onOpenWorkspaceFile}
              />
              {(text || ordered.length > 0) && (
                <div className="min-w-0">
                  <MessageActions data-latest={isLatest}>
                    {text && <CopyButton text={copyText} label="复制回答" />}
                    {text && !active && task.status === 'completed' && (
                      <SaveAnswerMenu
                        markdown={text}
                        canReplaceSelection={canReplaceSelection}
                        onInsertToDocument={onInsertToDocument}
                        onCreatePageFromAnswer={onCreatePageFromAnswer}
                        onSaveCapture={onSaveCapture}
                        onOpenCapture={onOpenCapture}
                        onOpenDocument={onOpenDocument}
                      />
                    )}
                    {text && !active && task.status === 'completed' && onQuickVisualFollowUp && (
                      <QuickVisualFollowUpMenu
                        onQuickVisualFollowUp={onQuickVisualFollowUp}
                        markdown={copyText}
                        sources={task.usedSources}
                        disabled={busy}
                      />
                    )}
                    {!active && task.answer?.trim() && (
                      <ConversationForkMenu
                        anchor={{ kind: 'task_answer', id: task.id, goalRevision: task.goalRevision }}
                      />
                    )}
                  </MessageActions>
                  {ordered.length > 0 && (
                    <SourceStack
                      className="mt-2"
                      onSelect={openSource}
                      sources={ordered.map(material => {
                        const { primary, secondary, fullLabel } = describeSource(material);
                        const kind =
                          material.card?.kind ??
                          (material.documentId ? 'document' : material.captureId ? 'capture' : 'text');
                        return { id: material.id, kind, title: primary, detail: secondary, label: fullLabel };
                      })}
                    />
                  )}
                </div>
              )}
            </div>
          )}
          {task.status !== 'queued' && (
            <TaskBanner
              status={task.status}
              blocker={task.blocker}
              blockerMessage={task.blockerMessage}
              deliveries={deliveries}
              hasAnswer={Boolean(text.trim() || closedMessages.length || unclosedText.trim())}
              editProgress={task.editProgress}
              busy={busy}
              cancel={cancel ?? NOOP}
              resume={task.canResume ? resume : undefined}
              workflow={task.workflow}
              recovery={recovery}
              onEdit={openEdit}
              compact={!!text || hasDeliverableFiles}
            />
          )}
          {assistantExtras}
        </MessageContent>
      </Message>
      {selected && (
        <MaterialViewer
          key={selected.taskId + selected.materialId}
          taskId={selected.taskId}
          materialId={selected.materialId}
          read={read}
          close={closeSelected}
        />
      )}
    </>
  );
});

import type { BackendComponents } from '@dontsapp/api-client';
import { useCallback, useEffect, useMemo, useReducer, useRef, useState } from 'react';
import { notify } from '../../ui/notifications';
import type { ExternalReviewHost } from './approval/review-host';
import type { ExternalStarterPayload } from './conversation/agent-conversation';
import { normalizeWorkspacePath } from './messages/execution-semantics';
import {
  buildConversationOverview,
  type OverviewOutputsTarget,
  type OverviewReviewTarget,
} from './overview/overview-summary';
import type { PersonalTask } from './runtime/task-stream';
import type { usePersonalAgent } from './runtime/use-personal-agent';
import { buildWorkspaceTaskData, taskHasWorkspaceContent } from './workspace/workspace-state';
import {
  matchesWorkspaceOutput,
  selectWorkspaceOutput,
  type WorkspaceOutputItem,
  type WorkspaceOutputSelection,
  type WorkspaceSelection,
  type WorkspaceTab,
} from './workspace/workspace-types';

interface PaneSnapshot {
  open: boolean;
  taskId: string | null;
  tab: WorkspaceTab;
  selection: WorkspaceSelection | null;
}

type WorkspacePaneAction =
  | { type: 'reset_scope'; scope: string }
  | { type: 'close' }
  | { type: 'collapse_mobile' }
  | {
      type: 'open_pane';
      scope: string;
      tab: WorkspaceTab;
      taskId: string;
      selection?: WorkspaceSelection | null | undefined;
    }
  | { type: 'open_review'; scope: string; proposalId: string; taskId?: string | undefined; incrementReq?: boolean }
  | { type: 'restore_review'; scope: string; snapshot: PaneSnapshot | null }
  | { type: 'select_task'; scope: string; taskId: string }
  | { type: 'change_tab'; scope: string; tab: WorkspaceTab }
  | { type: 'select_item'; scope: string; selection: WorkspaceSelection };

interface PaneViewState {
  scope: string;
  open: boolean;
  mounted: boolean;
  activeTab: WorkspaceTab;
  selectedTaskId: string | null;
  selection: WorkspaceSelection | null;
  activeReviewProposalId: string | null;
  externalReviewReq: { id: string | null; seq: number };
}

function createInitialPaneViewState(scope: string): PaneViewState {
  return {
    scope,
    open: false,
    mounted: false,
    activeTab: 'outputs',
    selectedTaskId: null,
    selection: null,
    activeReviewProposalId: null,
    externalReviewReq: { id: null, seq: 0 },
  };
}

function clearReviewFields(state: PaneViewState) {
  if (!state.activeReviewProposalId) return {};
  return {
    activeReviewProposalId: null,
    externalReviewReq: { id: null, seq: state.externalReviewReq.seq + 1 },
  };
}

function paneReducer(state: PaneViewState, action: WorkspacePaneAction): PaneViewState {
  const base = 'scope' in action && action.scope !== state.scope ? createInitialPaneViewState(action.scope) : state;
  switch (action.type) {
    case 'reset_scope':
      return createInitialPaneViewState(action.scope);
    case 'collapse_mobile':
      return base.open && !base.activeReviewProposalId ? { ...base, open: false } : base;
    case 'close':
      return {
        ...base,
        open: false,
        ...clearReviewFields(base),
      };
    case 'open_pane':
      return {
        ...base,
        open: true,
        mounted: true,
        selectedTaskId: action.taskId,
        activeTab: action.tab,
        ...(action.selection !== undefined ? { selection: action.selection } : {}),
        ...clearReviewFields(base),
      };
    case 'open_review':
      return {
        ...base,
        open: true,
        mounted: true,
        ...(action.taskId !== undefined ? { selectedTaskId: action.taskId } : {}),
        activeTab: 'outputs',
        selection: { kind: 'proposal', id: action.proposalId },
        activeReviewProposalId: action.proposalId,
        ...(action.incrementReq
          ? { externalReviewReq: { id: action.proposalId, seq: base.externalReviewReq.seq + 1 } }
          : {}),
      };
    case 'restore_review':
      if (!action.snapshot) {
        return { ...base, activeReviewProposalId: null };
      }
      return {
        ...base,
        open: action.snapshot.open,
        mounted: action.snapshot.open || base.mounted,
        selectedTaskId: action.snapshot.taskId,
        activeTab: action.snapshot.tab,
        selection: action.snapshot.selection,
        activeReviewProposalId: null,
      };
    case 'select_task':
      return {
        ...base,
        selectedTaskId: action.taskId,
        selection: null,
        ...clearReviewFields(base),
      };
    case 'change_tab':
      return {
        ...base,
        activeTab: action.tab,
        ...(action.tab !== 'outputs' ? clearReviewFields(base) : {}),
      };
    case 'select_item':
      return {
        ...base,
        selection: action.selection,
        ...(action.selection.kind === 'output' ? clearReviewFields(base) : {}),
      };
  }
}

export function useAgentWorkspaceController({
  agent,
  tasks,
  splitViewport,
}: {
  agent: ReturnType<typeof usePersonalAgent>;
  tasks: PersonalTask[];
  splitViewport: boolean;
}) {
  const workspaceActionScope = JSON.stringify([agent.origin, agent.owner, agent.conversationId ?? '__new__']);
  const accountScope = JSON.stringify([agent.origin, agent.owner]);
  const [rawPaneState, dispatchPane] = useReducer(paneReducer, workspaceActionScope, createInitialPaneViewState);
  const pane =
    rawPaneState.scope === workspaceActionScope ? rawPaneState : createInitialPaneViewState(workspaceActionScope);

  const [reviewPortalTarget, setReviewPortalTarget] = useState<HTMLDivElement | null>(null);
  const [externalStarter, setExternalStarter] = useState<ExternalStarterPayload | undefined>();
  const [scrollToTaskReq, setScrollToTaskReq] = useState<{
    taskId: string;
    proposalId?: string | undefined;
    seq: number;
  } | null>(null);
  const workspaceStarterAfterClose = useRef<ExternalStarterPayload | undefined>(undefined);
  const [workspaceDetails, setWorkspaceDetails] = useState<
    Record<string, BackendComponents['schemas']['AgentTaskWorkspace']>
  >({});
  const [workspaceRead, setWorkspaceRead] = useState<{ key: string; failed: boolean } | null>(null);
  const [workspaceAttempt, setWorkspaceAttempt] = useState(0);
  const workspaceBeforeReview = useRef<(PaneSnapshot & { scope: string }) | null>(null);
  const lastAccountScopeRef = useRef(accountScope);

  useEffect(() => {
    const accountChanged = lastAccountScopeRef.current !== accountScope;
    lastAccountScopeRef.current = accountScope;
    dispatchPane({ type: 'reset_scope', scope: workspaceActionScope });
    setWorkspaceRead(null);
    if (accountChanged) setWorkspaceDetails({});
    workspaceBeforeReview.current = null;
  }, [workspaceActionScope, accountScope]);

  const workspaceTasks = useMemo(
    () => tasks.map(item => buildWorkspaceTaskData(item, workspaceDetails[item.id])),
    [tasks, workspaceDetails],
  );

  const tasksWithContent = useMemo(
    () =>
      workspaceTasks.filter(
        item =>
          taskHasWorkspaceContent(item) ||
          (pane.selection?.kind === 'output' && pane.selection.taskId === item.taskId) ||
          (pane.activeTab === 'trace' && item.taskId === pane.selectedTaskId),
      ),
    [workspaceTasks, pane.selection, pane.activeTab, pane.selectedTaskId],
  );
  const visibleWorkspaceTasks = tasksWithContent.length > 0 ? tasksWithContent : workspaceTasks;

  const currentWorkspaceTask = useMemo(() => {
    if (pane.selectedTaskId) {
      const matched = visibleWorkspaceTasks.find(item => item.taskId === pane.selectedTaskId);
      if (matched || pane.selection?.kind === 'output') return matched ?? null;
    }
    return visibleWorkspaceTasks.at(-1) ?? null;
  }, [visibleWorkspaceTasks, pane.selectedTaskId, pane.selection?.kind]);

  const prevSplitRef = useRef(splitViewport);
  useEffect(() => {
    if (prevSplitRef.current && !splitViewport) {
      // Do not cover mobile conversation with an unexpected modal sheet when shrinking viewport.
      dispatchPane({ type: 'collapse_mobile' });
    }
    prevSplitRef.current = splitViewport;
  }, [splitViewport]);

  // Lazy-fetch full task workspace details (files + terminal commands) only when open and task uses sandbox.
  const currentRawTask = tasks.find(item => item.id === currentWorkspaceTask?.taskId);
  const shouldFetchWorkspace =
    pane.open &&
    !!currentRawTask &&
    !!agent.workspaceApi &&
    ((currentRawTask.sandbox !== undefined && currentRawTask.sandbox.status !== 'not_started') ||
      (currentRawTask.workspaceOutputs?.length ?? 0) > 0 ||
      (currentRawTask.inputAssets?.length ?? 0) > 0);
  const workspaceRefreshKey = `${currentRawTask?.id ?? ''}:${currentRawTask?.goalRevision ?? ''}:${currentRawTask?.status ?? ''}:${currentRawTask?.workspaceOutputs?.length ?? 0}:${currentRawTask?.sandboxCommands?.length ?? 0}:${workspaceAttempt}`;
  const workspaceReadRef = useRef(workspaceRead);
  workspaceReadRef.current = workspaceRead;

  useEffect(() => {
    if (!shouldFetchWorkspace || !currentRawTask || !agent.workspaceApi) return;
    if (workspaceReadRef.current?.key === workspaceRefreshKey && !workspaceReadRef.current.failed) return;
    const controller = new AbortController();
    setWorkspaceRead(prev => (prev?.failed ? null : prev));
    void agent
      .workspaceApi(currentRawTask.id, controller.signal)
      .then(detail => {
        if (controller.signal.aborted) return;
        setWorkspaceDetails(prev => ({ ...prev, [currentRawTask.id]: detail }));
        setWorkspaceRead({ key: workspaceRefreshKey, failed: false });
      })
      .catch(() => {
        if (!controller.signal.aborted) setWorkspaceRead({ key: workspaceRefreshKey, failed: true });
      });
    return () => controller.abort();
  }, [shouldFetchWorkspace, workspaceRefreshKey, agent.workspaceApi]);

  const schedulesCount = useMemo(() => {
    let count = 0;
    if (agent.schedulesByTask) {
      for (const items of agent.schedulesByTask.values()) count += items.length;
    }
    return count;
  }, [agent.schedulesByTask]);

  const overviewSummary = useMemo(
    () =>
      buildConversationOverview({
        tasks,
        cachedWorkspaceDetails: workspaceDetails,
        approvalMode: agent.approvalMode,
        schedulesCount,
      }),
    [tasks, workspaceDetails, agent.approvalMode, schedulesCount],
  );

  const activeWorkspaceOutput = useMemo(() => {
    if (!pane.open || pane.activeTab !== 'outputs' || pane.activeReviewProposalId || !currentWorkspaceTask) return null;
    const selected =
      pane.selection?.kind === 'output'
        ? currentWorkspaceTask.outputs.find(item =>
            matchesWorkspaceOutput(pane.selection as WorkspaceOutputSelection, currentWorkspaceTask.taskId, item),
          )
        : currentWorkspaceTask.outputs[0];
    return selected ? selectWorkspaceOutput(currentWorkspaceTask.taskId, selected) : null;
  }, [pane.open, pane.activeTab, pane.activeReviewProposalId, currentWorkspaceTask, pane.selection]);

  const activeDelegatedTask = useMemo(() => {
    if (!pane.open || pane.activeTab !== 'subagents' || pane.activeReviewProposalId || !currentWorkspaceTask)
      return null;
    const delegated = currentWorkspaceTask.delegatedTasks ?? [];
    if (!delegated.length) return null;
    const matched =
      pane.selection?.kind === 'subagent' && pane.selection.taskId === currentWorkspaceTask.taskId
        ? delegated.find(item => item.id === (pane.selection as { childId: string }).childId)
        : delegated[0];
    return matched ? { taskId: currentWorkspaceTask.taskId, childId: matched.id } : null;
  }, [pane.open, pane.activeTab, pane.activeReviewProposalId, currentWorkspaceTask, pane.selection]);

  const closeWorkspace = useCallback(() => {
    workspaceBeforeReview.current = null;
    dispatchPane({ type: 'close' });
  }, []);

  const openPane = useCallback(
    (tab: WorkspaceTab, taskId: string, selection?: WorkspaceSelection | null) => {
      dispatchPane({ type: 'open_pane', scope: workspaceActionScope, tab, taskId, selection });
    },
    [workspaceActionScope],
  );

  const openWorkspaceOutput = useCallback(
    (output: WorkspaceOutputSelection) => openPane('outputs', output.taskId, output),
    [openPane],
  );
  const openWorkspaceFiles = useCallback((taskId: string) => openPane('files', taskId), [openPane]);
  const openWorkspaceTerminal = useCallback((taskId: string) => openPane('terminal', taskId), [openPane]);
  const openWorkspaceTrace = useCallback((taskId: string) => openPane('trace', taskId), [openPane]);
  const openOverviewOutputsOrFiles = useCallback(
    (target: OverviewOutputsTarget) =>
      openPane(target.kind === 'open-outputs' ? 'outputs' : 'files', target.taskId, null),
    [openPane],
  );
  const openDelegatedTask = useCallback(
    (taskId: string, childId: string) => openPane('subagents', taskId, { kind: 'subagent', taskId, childId }),
    [openPane],
  );

  const openWorkspaceFile = useCallback(
    (taskId: string, filePath: string) => {
      const normalized = normalizeWorkspacePath(filePath);
      const ownerTask = workspaceTasks.find(item => item.taskId === taskId);
      const deliverableMatch = ownerTask?.outputs.find(
        output =>
          output.relativePath === normalized ||
          output.fileName === normalized ||
          output.relativePath.endsWith(`/${normalized}`),
      );
      if (deliverableMatch) {
        openPane('outputs', taskId, selectWorkspaceOutput(taskId, deliverableMatch));
      } else {
        openPane('files', taskId, { kind: 'file', path: normalized || filePath });
      }
    },
    [workspaceTasks, openPane],
  );

  const triggerReview = useCallback(
    (proposalId: string, incrementReq: boolean) => {
      if (!pane.activeReviewProposalId) {
        workspaceBeforeReview.current = {
          scope: workspaceActionScope,
          open: pane.open,
          taskId: pane.selectedTaskId,
          tab: pane.activeTab,
          selection: pane.selection,
        };
      }
      const ownerTask = tasks.find(item => item.proposals?.some(p => p.id === proposalId));
      dispatchPane({
        type: 'open_review',
        scope: workspaceActionScope,
        proposalId,
        taskId: ownerTask?.id,
        incrementReq,
      });
    },
    [
      pane.activeReviewProposalId,
      pane.open,
      pane.selectedTaskId,
      pane.activeTab,
      pane.selection,
      workspaceActionScope,
      tasks,
    ],
  );

  const openReview = useCallback((proposalId: string) => triggerReview(proposalId, false), [triggerReview]);
  const handleOpenProposalFromWorkspace = useCallback(
    (proposalId: string) => triggerReview(proposalId, true),
    [triggerReview],
  );

  const openOverviewReview = useCallback(
    (target: OverviewReviewTarget) => {
      if (target.kind === 'scroll-proposal') {
        setScrollToTaskReq(prev => ({
          taskId: target.taskId,
          proposalId: target.proposalId,
          seq: (prev?.seq ?? 0) + 1,
        }));
        return;
      }
      handleOpenProposalFromWorkspace(target.proposalId);
    },
    [handleOpenProposalFromWorkspace],
  );

  const externalReviewHost: ExternalReviewHost = useMemo(
    () => ({
      target: reviewPortalTarget,
      requestOpenId: pane.externalReviewReq.id,
      requestOpenSeq: pane.externalReviewReq.seq,
      onOpen: openReview,
      onClose: () => {
        const previous = workspaceBeforeReview.current;
        workspaceBeforeReview.current = null;
        dispatchPane({
          type: 'restore_review',
          scope: workspaceActionScope,
          snapshot: previous?.scope === workspaceActionScope ? previous : null,
        });
      },
    }),
    [reviewPortalTarget, pane.externalReviewReq, openReview, workspaceActionScope],
  );

  const dispatchWorkspaceStarter = useCallback(
    (starter: ExternalStarterPayload, toastMessage?: string) => {
      if (!splitViewport) {
        workspaceStarterAfterClose.current = starter;
        closeWorkspace();
      } else {
        setExternalStarter(starter);
        if (toastMessage) {
          notify({ topic: 'agent-workspace-starter', message: toastMessage, tone: 'success' });
        }
      }
    },
    [splitViewport, closeWorkspace],
  );

  const handleArticleAction = useCallback(
    (mode: 'create' | 'insert', output: WorkspaceOutputItem) => {
      dispatchWorkspaceStarter({
        id: crypto.randomUUID(),
        scope: workspaceActionScope,
        text: '',
        articleAction: {
          kind: mode,
          autoSend: true,
          source: {
            ref: {
              refType: 'output',
              sourceTaskId: output.taskId,
              outputId: output.id,
              version: output.version,
              sha256: output.sha256,
              relativePath: output.relativePath,
            },
            title: output.fileName,
          },
        },
      });
    },
    [workspaceActionScope, dispatchWorkspaceStarter],
  );

  const handleModifyWorkspaceOutput = useCallback(
    (output: WorkspaceOutputItem, rework = false) => {
      const version = output.version;
      dispatchWorkspaceStarter(
        {
          id: crypto.randomUUID(),
          scope: workspaceActionScope,
          text: '',
          targetRef: {
            refType: 'output',
            sourceTaskId: output.taskId,
            outputId: output.id,
            version,
            sha256: output.sha256,
            relativePath: output.relativePath,
          },
          targetRefMeta: {
            title: output.fileName,
            versionLabel: `v${version}`,
          },
          rework,
        },
        rework ? `已标记返工《${output.fileName}》v${version}` : `已选定修改《${output.fileName}》v${version}`,
      );
    },
    [workspaceActionScope, dispatchWorkspaceStarter],
  );

  const handleLocateTask = useCallback(
    (taskId: string) => {
      setScrollToTaskReq(prev => ({ taskId, seq: (prev?.seq ?? 0) + 1 }));
      if (!splitViewport) closeWorkspace();
    },
    [splitViewport, closeWorkspace],
  );

  const handlePrefillDelegatedPrompt = useCallback(
    (text: string, mode: 'retry' | 'adjust' | 'followup') => {
      dispatchWorkspaceStarter(
        {
          id: crypto.randomUUID(),
          scope: workspaceActionScope,
          text,
          append: true,
        },
        mode === 'followup'
          ? '已将追问草稿写入输入框'
          : mode === 'adjust'
            ? '已将调整要求草稿写入输入框'
            : '已将重新委派草稿写入输入框',
      );
    },
    [workspaceActionScope, dispatchWorkspaceStarter],
  );

  const handlePaneSelectTask = useCallback(
    (taskId: string) => dispatchPane({ type: 'select_task', scope: workspaceActionScope, taskId }),
    [workspaceActionScope],
  );
  const handlePaneTabChange = useCallback(
    (tab: WorkspaceTab) => dispatchPane({ type: 'change_tab', scope: workspaceActionScope, tab }),
    [workspaceActionScope],
  );
  const handlePaneSelectItem = useCallback(
    (next: WorkspaceSelection) => dispatchPane({ type: 'select_item', scope: workspaceActionScope, selection: next }),
    [workspaceActionScope],
  );

  const loadingWorkspace = shouldFetchWorkspace && workspaceRead?.key !== workspaceRefreshKey;
  const retryWorkspace =
    shouldFetchWorkspace && workspaceRead?.key === workspaceRefreshKey && workspaceRead.failed
      ? () => setWorkspaceAttempt(value => value + 1)
      : undefined;

  return {
    workspaceOpen: pane.open,
    keepWorkspaceMounted: pane.open || pane.mounted,
    activeTab: pane.activeTab,
    selection: pane.selection,
    activeReviewProposalId: pane.activeReviewProposalId,
    setReviewPortalTarget,
    externalStarter,
    setExternalStarter,
    scrollToTaskReq,
    workspaceStarterAfterClose,
    workspaceActionScope,
    visibleWorkspaceTasks,
    currentWorkspaceTask,
    overviewSummary,
    activeWorkspaceOutput,
    activeDelegatedTask,
    loadingWorkspace,
    retryWorkspace,
    externalReviewHost,
    closeWorkspace,
    openWorkspaceOutput,
    openWorkspaceFiles,
    openWorkspaceTerminal,
    openWorkspaceTrace,
    openOverviewOutputsOrFiles,
    openDelegatedTask,
    openWorkspaceFile,
    handleOpenProposalFromWorkspace,
    openOverviewReview,
    handleArticleAction,
    handleModifyWorkspaceOutput,
    handleLocateTask,
    handlePrefillDelegatedPrompt,
    handlePaneSelectTask,
    handlePaneTabChange,
    handlePaneSelectItem,
  };
}

import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@dontsapp/ui/kit/tabs';
import { TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { useId } from 'react';
import { InlineNotice } from '../../../ui/inline-notice';
import { Artifact } from '../designme/artifact';
import type { ExecutionApi } from '../messages/execution-item';
import type { PersonalAgentApi } from '../personal-agent-api';
import type { DelegatedTaskControls } from '../runtime/use-agent-task-actions';
import { FilesTab, TerminalTab } from './files-terminal-tab';
import { OutputActionBar } from './output-action-bar';
import { OutputsTab } from './outputs-tab';
import { SubagentsTab } from './subagents-tab';
import { TraceTab } from './trace-tab';
import { useWorkspacePaneState } from './use-workspace-pane-state';
import { WorkspacePaneContextStrip } from './workspace-pane-context-strip';
import { WorkspacePaneCompactBar, WorkspacePaneTitle } from './workspace-pane-header';
import type { WorkspaceOutputItem, WorkspaceSelection, WorkspaceTab, WorkspaceTaskData } from './workspace-types';

export interface WorkspacePaneProps extends DelegatedTaskControls {
  compact?: boolean;
  tasks: WorkspaceTaskData[];
  selectedTaskId: string | null;
  onSelectTask: (taskId: string) => void;
  onLocateTask?: ((taskId: string) => void) | undefined;
  activeTab: WorkspaceTab;
  onTabChange: (tab: WorkspaceTab) => void;
  selection: WorkspaceSelection | null;
  onSelectItem: (selection: WorkspaceSelection) => void;
  activeReviewProposalId: string | null;
  reviewPortalRef: (node: HTMLDivElement | null) => void;
  onOpenProposalReview?: ((proposalId: string) => void) | undefined;
  onClose: () => void;
  loadingWorkspace?: boolean | undefined;
  retryWorkspace?: (() => void) | undefined;
  internetEnabled?: boolean | undefined;
  approvalMode?: 'default' | 'bypass' | undefined;
  approvalScope?: string | undefined;
  executionApi?: ExecutionApi | undefined;
  onOpenWorkspaceFile?: ((taskId: string, filePath: string) => void) | undefined;
  readMaterial?: PersonalAgentApi['material'] | undefined;
  readDelegatedTaskDetail?: PersonalAgentApi['delegatedTaskDetail'] | undefined;
  onPrefillDelegatedPrompt?: ((prompt: string, mode: 'retry' | 'adjust' | 'followup') => void) | undefined;
  onArticleAction?: ((mode: 'create' | 'insert', output: WorkspaceOutputItem) => void) | undefined;
  onModifyOutput?: ((output: WorkspaceOutputItem, rework?: boolean) => void) | undefined;
}

export function WorkspacePane({
  compact = false,
  tasks,
  selectedTaskId,
  onSelectTask,
  onLocateTask,
  activeTab,
  onTabChange,
  selection,
  onSelectItem,
  activeReviewProposalId,
  reviewPortalRef,
  onOpenProposalReview,
  onClose,
  loadingWorkspace,
  retryWorkspace,
  internetEnabled,
  approvalMode = 'default',
  approvalScope,
  executionApi,
  onOpenWorkspaceFile,
  readMaterial,
  readDelegatedTaskDetail,
  onCancelDelegatedTask,
  onSteerDelegatedTask,
  onPrefillDelegatedPrompt,
  onArticleAction,
  onModifyOutput,
}: WorkspacePaneProps) {
  const panelPrefix = useId();
  const pane = useWorkspacePaneState({
    tasks,
    selectedTaskId,
    activeTab,
    selection,
    activeReviewProposalId,
    internetEnabled,
    onTabChange,
    onSelectItem,
  });

  const modeToggle = pane.canToggleMode && (
    <div className={cn('shrink-0', compact && '[&_button]:min-h-11')}>
      <Segmented
        aria-label="预览模式"
        size="sm"
        value={pane.viewMode}
        onValueChange={pane.setViewMode}
        options={[
          { value: 'preview', label: '预览' },
          { value: 'source', label: '源码' },
        ]}
      />
    </div>
  );

  const tabsNav = !compact && pane.showTabsRow && (
    <TabsList
      aria-label="右侧视图"
      variant="pill"
      className="h-7 w-max shrink-0 gap-0.5 rounded-full border-0 bg-da-well p-[2px]"
    >
      {pane.visibleTabs.map(tab => (
        <TabsTrigger
          key={tab.value}
          value={tab.value}
          aria-controls={panelPrefix + tab.value}
          aria-label={tab.label}
          className="min-h-6 h-6 whitespace-nowrap rounded-da-ribbon px-2 text-[11px] font-medium"
        >
          <span>
            {tab.shortLabel}
            {tab.countSuffix && (
              <span
                className={cn(pane.visibleTabs.length >= 4 && tab.value !== pane.effectiveTab && '@max-[560px]:hidden')}
              >
                {tab.countSuffix}
              </span>
            )}
          </span>
          {tab.running && (
            <span
              aria-hidden
              className="inline-flex size-1.5 shrink-0 rounded-full bg-da-accent-fg motion-safe:animate-pulse"
            />
          )}
        </TabsTrigger>
      ))}
    </TabsList>
  );

  return (
    <TooltipProvider delayDuration={150} skipDelayDuration={300}>
      <Tabs
        value={pane.effectiveTab}
        onValueChange={value => onTabChange(value as WorkspaceTab)}
        className="designme-agent flex min-h-0 min-w-0 flex-1 flex-col gap-0"
      >
        <Artifact
          aria-label={pane.sectionAriaLabel}
          compact={compact}
          data-agent-workspace-pane
          onClose={onClose}
          className={cn('@container h-full min-w-0 w-full flex-1', compact && 'rounded-none border-0')}
          headerBar={tabsNav || <span className="text-[12px] font-medium text-da-ink-2">工作区</span>}
          title={
            <WorkspacePaneTitle
              compact={compact}
              showingReview={pane.showingReview}
              effectiveTab={pane.effectiveTab}
              activeProposal={pane.activeProposal}
              selectedOutput={pane.selectedOutput}
              missingOutput={pane.missingOutput}
              docProposalsLength={pane.docProposals.length}
              selectedMaterial={pane.selectedMaterial}
              selectedFile={pane.selectedFile}
              selectedSubagent={pane.selectedSubagent}
              running={pane.running}
            />
          }
          actions={
            <div className="ml-auto flex min-w-0 shrink-0 flex-nowrap items-center justify-end gap-1">
              {!compact && modeToggle}
              <div className="flex shrink-0 items-center gap-0">
                {!pane.showingReview && pane.effectiveTab === 'outputs' && pane.selectedOutput && (
                  <OutputActionBar
                    compact={compact}
                    approvalMode={approvalMode}
                    output={pane.selectedOutput}
                    loaded={
                      pane.loadedOutput.assetId === pane.selectedOutput.assetId ? pane.loadedOutput.payload : null
                    }
                    onArticleAction={onArticleAction}
                    onModifyOutput={onModifyOutput}
                  />
                )}
                {pane.downloadableFile && (
                  <OutputActionBar
                    compact={compact}
                    output={pane.downloadableFile}
                    loaded={pane.loadedFile.key === pane.selectedFile?.path ? pane.loadedFile.payload : null}
                  />
                )}
              </div>
            </div>
          }
        >
          {compact &&
            (pane.canToggleMode || pane.showOutputSwitcher || pane.showSubagentSwitcher || pane.showTabsRow) && (
              <WorkspacePaneCompactBar
                modeToggle={modeToggle}
                showOutputSwitcher={pane.showOutputSwitcher}
                showSubagentSwitcher={pane.showSubagentSwitcher}
                showTabsRow={pane.showTabsRow}
                currentTaskId={pane.current?.taskId}
                delegatedTasks={pane.delegatedTasks}
                selectedSubagentIndex={pane.selectedSubagentIndex}
                docProposals={pane.docProposals}
                outputs={pane.outputs}
                visibleTabs={pane.visibleTabs}
                onTabChange={onTabChange}
                onSelectItem={onSelectItem}
                onOpenProposalReview={onOpenProposalReview}
              />
            )}
          {((!compact && pane.showContextStrip) || pane.showTaskSwitcher) && (
            <WorkspacePaneContextStrip
              panelId={panelPrefix + pane.effectiveTab}
              compact={compact}
              showOutputSwitcher={pane.showOutputSwitcher}
              showSubagentSwitcher={pane.showSubagentSwitcher}
              showTaskSwitcher={pane.showTaskSwitcher}
              current={pane.current}
              tasks={tasks}
              docProposals={pane.docProposals}
              outputs={pane.outputs}
              delegatedTasks={pane.delegatedTasks}
              selection={selection}
              activeReviewProposalId={activeReviewProposalId}
              showingReview={pane.showingReview}
              selectedOutput={pane.selectedOutput}
              selectedSubagent={pane.selectedSubagent}
              onSelectItem={onSelectItem}
              onOpenProposalReview={onOpenProposalReview}
              onSelectTask={onSelectTask}
              onLocateTask={onLocateTask}
            />
          )}

          {(pane.effectiveTab === 'files' || pane.effectiveTab === 'terminal') && retryWorkspace && (
            <InlineNotice
              tone="error"
              action={
                <Button size="sm" variant="ghost" onClick={retryWorkspace}>
                  重新读取工作区
                </Button>
              }
            >
              无法读取任务工作区。
            </InlineNotice>
          )}

          <TabsContent
            id={panelPrefix + 'outputs'}
            value="outputs"
            forceMount
            className="flex min-h-0 min-w-0 w-full flex-1 flex-col overflow-hidden data-[state=inactive]:hidden"
          >
            <OutputsTab
              selectedOutput={pane.selectedOutput}
              missingSelection={pane.missingOutput}
              docProposals={pane.docProposals}
              showingReview={pane.showingReview}
              reviewPortalRef={reviewPortalRef}
              viewMode={pane.outputViewMode}
              onViewModeChange={mode => pane.setViewModeForKey(pane.outputViewKey, mode)}
              onLoaded={(assetId, payload) => pane.setLoadedOutput({ assetId, payload })}
              onOpenProposalReview={onOpenProposalReview}
              onOpenFilesTab={() => onTabChange('files')}
              workspaceFileCount={pane.workspaceFileCount}
              sourceFileCount={pane.sourceFileCount}
            />
          </TabsContent>

          <TabsContent
            id={panelPrefix + 'files'}
            value="files"
            forceMount={pane.hasVisitedTab('files') ? true : undefined}
            className="flex min-h-0 min-w-0 w-full flex-1 flex-col overflow-hidden data-[state=inactive]:hidden"
          >
            {pane.hasVisitedTab('files') && (!retryWorkspace || pane.fileItemCount > 0) && (
              <FilesTab
                taskId={pane.current?.taskId ?? ''}
                files={pane.files}
                materials={pane.materials}
                loading={loadingWorkspace}
                selectedFile={pane.selectedFile}
                selectedMaterial={pane.selectedMaterial}
                onSelectFile={path => onSelectItem({ kind: 'file', path })}
                onSelectMaterial={id => onSelectItem({ kind: 'material', id })}
                readMaterial={readMaterial}
                viewMode={pane.fileViewMode}
                onViewModeChange={mode => pane.setViewModeForKey(pane.fileViewKey, mode)}
                onLoaded={(key, payload) => pane.setLoadedFile({ key, payload })}
              />
            )}
          </TabsContent>

          <TabsContent
            id={panelPrefix + 'subagents'}
            value="subagents"
            forceMount={pane.hasVisitedTab('subagents') ? true : undefined}
            className="flex min-h-0 min-w-0 w-full flex-1 flex-col overflow-hidden data-[state=inactive]:hidden"
          >
            {pane.hasVisitedTab('subagents') && (
              <SubagentsTab
                taskId={pane.current?.taskId ?? ''}
                selectedSubagent={pane.selectedSubagent}
                compact={compact}
                readDetail={readDelegatedTaskDetail}
                onCancelDelegatedTask={onCancelDelegatedTask}
                onSteerDelegatedTask={onSteerDelegatedTask}
                onPrefillPrompt={onPrefillDelegatedPrompt}
                onOpenMaterial={pane.handleOpenDelegatedMaterial}
              />
            )}
          </TabsContent>

          <TabsContent
            id={panelPrefix + 'trace'}
            value="trace"
            forceMount={pane.hasVisitedTab('trace') ? true : undefined}
            className="flex min-h-0 min-w-0 w-full flex-1 flex-col overflow-hidden data-[state=inactive]:hidden"
          >
            {pane.hasVisitedTab('trace') && (
              <TraceTab
                task={pane.rawTask}
                active={pane.effectiveTab === 'trace'}
                scope={approvalScope}
                executionApi={executionApi}
                readDelegatedTaskDetail={readDelegatedTaskDetail}
                onSelectSubagent={(taskId, childId) => {
                  onSelectTask(taskId);
                  onTabChange('subagents');
                  onSelectItem({ kind: 'subagent', taskId, childId });
                }}
                onOpenWorkspaceFile={
                  onOpenWorkspaceFile
                    ? (taskId, filePath) => onOpenWorkspaceFile(taskId, filePath)
                    : (_taskId, filePath) => {
                        onTabChange('files');
                        onSelectItem({ kind: 'file', path: filePath });
                      }
                }
                onOpenMaterial={(_taskId, materialId) => {
                  onTabChange('files');
                  onSelectItem({ kind: 'material', id: materialId });
                }}
              />
            )}
          </TabsContent>

          <TabsContent
            id={panelPrefix + 'terminal'}
            value="terminal"
            forceMount={pane.hasVisitedTab('terminal') ? true : undefined}
            className="flex min-h-0 min-w-0 w-full flex-1 flex-col overflow-hidden data-[state=inactive]:hidden"
          >
            {pane.hasVisitedTab('terminal') && (!retryWorkspace || pane.commandCount > 0) && (
              <TerminalTab
                commands={pane.commands}
                loading={loadingWorkspace}
                sandboxStatus={pane.sandboxStatus}
                sandboxLabel={pane.sandboxLabel}
                networkAllowed={pane.networkAllowed}
              />
            )}
          </TabsContent>
        </Artifact>
      </Tabs>
    </TooltipProvider>
  );
}

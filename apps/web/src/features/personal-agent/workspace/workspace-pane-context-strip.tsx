import type { BackendComponents } from '@dontsapp/api-client';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { FileName } from '@dontsapp/ui/kit/file-name';
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@dontsapp/ui/kit/select';
import { ScrollableTabsList, Tabs, TabsTrigger } from '@dontsapp/ui/kit/tabs';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { Ban, Check, FilePenLine, LocateFixed, X } from 'lucide-react';
import type { ReactNode } from 'react';
import { type AgentDelegatedTask, delegatedRoleLabel } from '../messages/delegated-task-meta';
import { itemIconForFile, proposalTabLabel } from './workspace-pane-header';
import {
  selectWorkspaceOutput,
  type WorkspaceOutputItem,
  type WorkspaceSelection,
  type WorkspaceTaskData,
} from './workspace-types';

type AgentProposal = BackendComponents['schemas']['AgentProposal'];

interface SwitchOption {
  id: string;
  name: string;
  active: boolean;
  danger?: boolean;
  content: ReactNode;
  select: () => void;
}

function WorkspaceSwitcher({ options, panelId, label }: { options: SwitchOption[]; panelId: string; label: string }) {
  return (
    <Tabs
      className="min-w-0 flex-1"
      activationMode="manual"
      value={options.find(option => option.active)?.id ?? ''}
      onValueChange={id => options.find(option => option.id === id)?.select()}
    >
      <ScrollableTabsList aria-label={label} className="gap-1">
        {options.map(option => (
          <TabsTrigger
            key={option.id}
            value={option.id}
            aria-label={option.name}
            aria-controls={panelId}
            className={cn(
              'min-h-6 gap-1.5 px-2.5 py-0.5 text-[11.5px] [&_svg]:size-3',
              option.danger && 'data-[state=active]:text-da-danger',
            )}
          >
            {option.content}
          </TabsTrigger>
        ))}
      </ScrollableTabsList>
    </Tabs>
  );
}

export function WorkspacePaneContextStrip({
  panelId,
  compact,
  showOutputSwitcher,
  showSubagentSwitcher,
  showTaskSwitcher,
  current,
  tasks,
  docProposals,
  outputs,
  delegatedTasks,
  selection,
  activeReviewProposalId,
  showingReview,
  selectedOutput,
  selectedSubagent,
  onSelectItem,
  onOpenProposalReview,
  onSelectTask,
  onLocateTask,
}: {
  panelId: string;
  compact: boolean;
  showOutputSwitcher: boolean;
  showSubagentSwitcher: boolean;
  showTaskSwitcher: boolean;
  current: WorkspaceTaskData | null;
  tasks: WorkspaceTaskData[];
  docProposals: AgentProposal[];
  outputs: WorkspaceOutputItem[];
  delegatedTasks: AgentDelegatedTask[];
  selection: WorkspaceSelection | null;
  activeReviewProposalId: string | null;
  showingReview: boolean;
  selectedOutput: WorkspaceOutputItem | null;
  selectedSubagent: AgentDelegatedTask | null;
  onSelectItem: (selection: WorkspaceSelection) => void;
  onOpenProposalReview?: ((proposalId: string) => void) | undefined;
  onSelectTask: (taskId: string) => void;
  onLocateTask?: ((taskId: string) => void) | undefined;
}) {
  return (
    <div
      data-canvas-context-strip
      className="flex min-h-9 min-w-0 shrink-0 flex-wrap items-center gap-x-2.5 gap-y-1 border-b-[0.5px] border-da-hairline bg-transparent px-4 @[480px]:flex-nowrap"
    >
      {!compact && showOutputSwitcher && (
        <WorkspaceSwitcher
          label="产物列表"
          panelId={panelId}
          options={[
            ...docProposals.map(proposal => {
              const name = proposalTabLabel(proposal, docProposals.length);
              const active =
                activeReviewProposalId === proposal.id ||
                (selection?.kind === 'proposal' && selection.id === proposal.id);
              return {
                id: 'proposal:' + proposal.id,
                name,
                active,
                select: () => {
                  onSelectItem({ kind: 'proposal', id: proposal.id });
                  onOpenProposalReview?.(proposal.id);
                },
                content: (
                  <>
                    <FilePenLine aria-hidden className={cn(active && 'text-da-accent-fg')} />
                    <span className="max-w-36 truncate" title={name}>
                      {name}
                    </span>
                  </>
                ),
              };
            }),
            ...outputs.map(output => {
              const Icon = itemIconForFile(output.fileName, output.contentType);
              const name = output.title || output.fileName;
              const version = typeof output.version === 'number' && output.version > 1 ? 'v' + output.version : '';
              const draft = output.deliveryStatus === 'draft';
              return {
                id: 'output:' + output.id,
                name: [name, version, draft && '草稿'].filter(Boolean).join(' '),
                active: !showingReview && selectedOutput?.id === output.id,
                select: () => onSelectItem(selectWorkspaceOutput(output.taskId, output)),
                content: (
                  <>
                    <Icon aria-hidden />
                    <FileName name={name} className="max-w-36" />
                    {version && <span className="da-tabular shrink-0 text-[10.5px] opacity-75">{version}</span>}
                    {draft && <span className="shrink-0 text-[10.5px] text-da-warning">草稿</span>}
                  </>
                ),
              };
            }),
          ]}
        />
      )}

      {!compact && showSubagentSwitcher && current && (
        <WorkspaceSwitcher
          label="同批子任务"
          panelId={panelId}
          options={delegatedTasks.map((item, idx) => {
            const role = delegatedRoleLabel(item);
            return {
              id: 'subagent:' + item.id,
              name: [idx + 1, role].join(' '),
              active: selectedSubagent?.id === item.id,
              danger: item.status === 'failed',
              select: () => onSelectItem({ kind: 'subagent', taskId: current.taskId, childId: item.id }),
              content: (
                <>
                  <span className="da-tabular font-mono text-[10.5px] opacity-70">{idx + 1}</span>
                  <span className="max-w-28 truncate" title={role}>
                    {role}
                  </span>
                  {item.status === 'running' && (
                    <span
                      aria-hidden
                      className="inline-flex size-1.5 shrink-0 rounded-full bg-da-accent-fg motion-safe:animate-pulse"
                    />
                  )}
                  {item.status === 'succeeded' && <Check aria-hidden className="text-da-success" />}
                  {item.status === 'failed' && <X aria-hidden className="text-da-danger" />}
                  {item.status === 'cancelled' && <Ban aria-hidden className="text-da-ink-3" />}
                </>
              ),
            };
          })}
        />
      )}

      {showTaskSwitcher && current ? (
        <div
          className={cn(
            'flex min-w-0 items-center gap-1 py-1',
            showOutputSwitcher || showSubagentSwitcher ? 'ml-auto shrink-0' : 'w-full',
          )}
        >
          <Select value={current.taskId} onValueChange={onSelectTask}>
            <SelectTrigger
              aria-label="切换任务"
              size="sm"
              className={cn(
                'h-6 min-w-0 gap-1 rounded-da-ribbon border-0 bg-da-well px-2.5 text-[11.5px] shadow-none [&>[data-slot=select-value]]:block [&>[data-slot=select-value]]:min-w-0 [&>[data-slot=select-value]]:truncate',
                showOutputSwitcher || showSubagentSwitcher ? 'max-w-36 @[520px]:max-w-44' : 'max-w-full flex-1',
              )}
            >
              <SelectValue />
            </SelectTrigger>
            <SelectContent align="end" className="max-w-80">
              {tasks
                .filter(task => !!task.taskId)
                .map((task, idx) => {
                  const summary = (task.goal ?? '').trim();
                  return (
                    <SelectItem key={task.taskId} value={task.taskId} title={summary}>
                      #{idx + 1} {summary.length > 44 ? `${summary.slice(0, 44)}…` : summary || '未命名任务'}
                    </SelectItem>
                  );
                })}
            </SelectContent>
          </Select>
          {onLocateTask && (
            <TooltipProvider delayDuration={150} skipDelayDuration={300}>
              <Tooltip content="定位到对话">
                <IconButton
                  size="sm"
                  variant="ghost"
                  label="定位到对话"
                  icon={<LocateFixed aria-hidden />}
                  className="size-6 [&_svg]:size-3.5"
                  onClick={() => onLocateTask(current.taskId)}
                />
              </Tooltip>
            </TooltipProvider>
          )}
        </div>
      ) : (
        !compact &&
        showSubagentSwitcher &&
        onLocateTask &&
        current && (
          <Button
            size="sm"
            variant="ghost"
            aria-label="定位到对话"
            className="ml-auto h-6 shrink-0 gap-1 px-2.5 text-[11.5px] text-da-fg-muted hover:text-da-fg"
            onClick={() => onLocateTask(current.taskId)}
          >
            <LocateFixed aria-hidden className="size-3.5" />
            定位到对话
          </Button>
        )
      )}
    </div>
  );
}

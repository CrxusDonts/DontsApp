import type { BackendComponents } from '@dontsapp/api-client';
import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { useModalReturnFocus } from '@dontsapp/ui/kit/dialog';
import { Sheet, SheetContent, SheetTitle } from '@dontsapp/ui/kit/sheet';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import {
  BellDot,
  CalendarClock,
  ChevronRight,
  History,
  LoaderCircle,
  MoreHorizontal,
  Pencil,
  Plus,
  SlidersHorizontal,
  Trash2,
} from 'lucide-react';
import type { ReactNode, RefObject } from 'react';
import type { ExternalStarterPayload } from './conversation/agent-conversation';
import { AgentDeleteDialog } from './conversation/agent-delete-dialog';
import { AgentRenameDialog } from './conversation/agent-rename-dialog';
import type { ConversationAttention } from './conversation/conversation-attention';
import { AgentOverviewHub } from './overview/agent-overview-hub';
import type {
  ConversationOverviewSummary,
  OverviewOutputsTarget,
  OverviewReviewTarget,
} from './overview/overview-summary';
import type { WorkspaceTab } from './workspace/workspace-types';

type AgentConversationItem = BackendComponents['schemas']['AgentConversation'] & {
  attention?: ConversationAttention[] | undefined;
};

export function AgentPageTopBar({
  home,
  c,
  isEmptyConversation,
  conversation,
  approvalScope,
  desktopViewport,
  mobileRenameOpen,
  setMobileRenameOpen,
  mobileDeleteOpen = false,
  setMobileDeleteOpen,
  mobileOpeningDialogRef,
  overviewSummary,
  workspaceOpen,
  canDockOverview,
  overviewDocked,
  onToggleOverviewDock,
  activeDelegatedTask,
  onRenameConversation,
  onDeleteConversation,
  onOpenReview,
  onOpenOutputsOrFiles,
  onOpenTerminal,
  onOpenTrace,
  onOpenSubagent,
  onOpenSkills,
  onOpenConnections,
  onOpenSchedules,
  onOpenSettings,
  onCloseWorkspace,
  onCreateConversation,
}: {
  home: boolean;
  c?: string | undefined;
  isEmptyConversation: boolean;
  conversation: BackendComponents['schemas']['AgentConversation'] | undefined;
  approvalScope: string;
  desktopViewport: boolean;
  mobileRenameOpen: boolean;
  setMobileRenameOpen: (open: boolean) => void;
  mobileDeleteOpen?: boolean | undefined;
  setMobileDeleteOpen?: ((open: boolean) => void) | undefined;
  mobileOpeningDialogRef: RefObject<boolean>;
  overviewSummary: ConversationOverviewSummary;
  workspaceOpen: boolean;
  canDockOverview: boolean;
  overviewDocked: boolean;
  onToggleOverviewDock: () => void;
  activeDelegatedTask: { taskId: string; childId: string } | null;
  onRenameConversation: (id: string, title: string) => Promise<void>;
  onDeleteConversation?: ((id: string) => Promise<void>) | undefined;
  onOpenReview: (target: OverviewReviewTarget) => void;
  onOpenOutputsOrFiles: (target: OverviewOutputsTarget) => void;
  onOpenTerminal: (taskId: string) => void;
  onOpenTrace: (taskId: string) => void;
  onOpenSubagent: (taskId: string, childId: string) => void;
  onOpenSkills: () => void;
  onOpenConnections: () => void;
  onOpenSchedules: () => void;
  onOpenSettings: () => void;
  onCloseWorkspace: () => void;
  onCreateConversation: () => void;
}) {
  return (
    <TooltipProvider delayDuration={150} skipDelayDuration={300}>
      <header
        data-agent-header=""
        data-header-border={isEmptyConversation ? 'transparent' : 'visible'}
        className={cn(
          'designme-agent flex h-[48px] shrink-0 items-center gap-1.5 border-b-[0.5px] bg-transparent px-2.5 transition-colors duration-(--da-dur-fast) sm:gap-2 sm:px-4',
          isEmptyConversation ? 'border-transparent' : 'border-da-hairline',
        )}
      >
        <div className="flex min-w-0 flex-1 items-center gap-1">
          <h1
            className={cn(
              'min-w-0 truncate text-[15px]',
              isEmptyConversation ? 'font-medium text-da-ink-2' : 'font-semibold text-da-ink',
            )}
          >
            {home ? '新对话' : (conversation?.title ?? (c ? 'Agent' : '新对话'))}
          </h1>
          {conversation && desktopViewport && (
            <>
              <AgentRenameDialog
                key={JSON.stringify(['rename', approvalScope, conversation.id])}
                title={conversation.title}
                onSave={title => onRenameConversation(conversation.id, title)}
              />
              {onDeleteConversation && (
                <AgentDeleteDialog
                  key={JSON.stringify(['delete', approvalScope, conversation.id])}
                  tooltip
                  title={conversation.title}
                  onConfirm={() => onDeleteConversation(conversation.id)}
                />
              )}
            </>
          )}
          {conversation && !desktopViewport && (
            <>
              <AgentRenameDialog
                key={JSON.stringify(['rename', approvalScope, conversation.id])}
                open={mobileRenameOpen}
                onOpenChange={setMobileRenameOpen}
                hideTrigger
                title={conversation.title}
                onSave={title => onRenameConversation(conversation.id, title)}
              />
              {onDeleteConversation && setMobileDeleteOpen && (
                <AgentDeleteDialog
                  key={JSON.stringify(['delete', approvalScope, conversation.id])}
                  open={mobileDeleteOpen}
                  onOpenChange={setMobileDeleteOpen}
                  hideTrigger
                  title={conversation.title}
                  onConfirm={() => onDeleteConversation(conversation.id)}
                />
              )}
            </>
          )}
        </div>
        {!home && (
          <div className="flex shrink-0 items-center gap-1.5">
            <div
              aria-hidden={overviewDocked || undefined}
              inert={overviewDocked}
              className={cn(
                'flex shrink-0 items-center motion-safe:transition-opacity motion-safe:duration-(--da-dur-fast) motion-safe:ease-out',
                overviewDocked && 'pointer-events-none opacity-0',
              )}
            >
              <AgentOverviewHub
                summary={overviewSummary}
                workspaceOpen={workspaceOpen}
                compact={!desktopViewport}
                dockMode={canDockOverview}
                docked={overviewDocked}
                onToggleDock={onToggleOverviewDock}
                activeSubagent={activeDelegatedTask}
                onOpenReview={onOpenReview}
                onOpenOutputsOrFiles={onOpenOutputsOrFiles}
                onOpenTerminal={onOpenTerminal}
                onOpenTrace={onOpenTrace}
                onOpenSubagent={onOpenSubagent}
                onOpenSkills={onOpenSkills}
                onOpenConnections={onOpenConnections}
                onOpenSchedules={onOpenSchedules}
                onOpenSettings={onOpenSettings}
                onCloseWorkspace={onCloseWorkspace}
              />
            </div>
            {!desktopViewport && (
              <DropdownMenu>
                <DropdownMenuTrigger asChild>
                  <IconButton
                    size="md"
                    variant="ghost"
                    label="更多操作"
                    icon={<MoreHorizontal aria-hidden />}
                    className="min-h-11 min-w-11 text-da-ink-2 hover:text-da-ink"
                  />
                </DropdownMenuTrigger>
                <DropdownMenuContent
                  align="end"
                  className="designme-agent rounded-da-tile p-1.5"
                  onCloseAutoFocus={event => {
                    if (mobileOpeningDialogRef.current) {
                      event.preventDefault();
                      mobileOpeningDialogRef.current = false;
                    }
                  }}
                >
                  {conversation && (
                    <DropdownMenuItem
                      className="min-h-11"
                      onSelect={() => {
                        mobileOpeningDialogRef.current = true;
                        setMobileRenameOpen(true);
                      }}
                    >
                      <Pencil aria-hidden />
                      重命名对话
                    </DropdownMenuItem>
                  )}
                  {conversation && onDeleteConversation && setMobileDeleteOpen && (
                    <DropdownMenuItem
                      className="min-h-11 text-da-danger focus:text-da-danger"
                      onSelect={() => {
                        mobileOpeningDialogRef.current = true;
                        setMobileDeleteOpen(true);
                      }}
                    >
                      <Trash2 aria-hidden />
                      删除对话
                    </DropdownMenuItem>
                  )}
                  <DropdownMenuItem className="min-h-11" onSelect={onCreateConversation}>
                    <Plus aria-hidden />
                    新对话
                  </DropdownMenuItem>
                </DropdownMenuContent>
              </DropdownMenu>
            )}
          </div>
        )}
        {home && (
          <>
            <Button
              size="sm"
              variant="ghost"
              className="bg-da-surface ring-1 ring-inset ring-da-hairline hover:bg-da-well"
              onClick={onOpenSchedules}
            >
              <CalendarClock aria-hidden />
              定时任务
            </Button>
            <Tooltip content="Agent 设置">
              <IconButton
                size="md"
                variant="ghost"
                label="Agent 设置"
                icon={<SlidersHorizontal aria-hidden />}
                className="bg-da-surface text-da-ink-2 ring-1 ring-inset ring-da-hairline hover:bg-da-well hover:text-da-ink"
                onClick={onOpenSettings}
              />
            </Tooltip>
          </>
        )}
      </header>
    </TooltipProvider>
  );
}

export function AgentRecentConversations({
  recent,
  onSelect,
  onLocate,
}: {
  recent: AgentConversationItem[];
  onSelect: (id: string) => void;
  onLocate: (id: string, target: ConversationAttention) => void;
}) {
  if (!recent.length) return null;

  return (
    <section aria-label="继续最近对话" className="mx-4 mt-6 sm:mx-6">
      <h3 className="dm-label m-0 mb-2 px-1">继续最近对话</h3>
      <div className="da-glass-panel grid min-w-0 grid-cols-1 gap-0.5 rounded-da-panel p-1.5">
        {recent.map(item => {
          const approval = item.attention?.find(entry => entry.kind === 'approval');
          const target = approval ?? item.attention?.find(entry => entry.kind === 'task');
          const Icon = approval ? BellDot : target ? LoaderCircle : History;
          const status = approval
            ? '待确认'
            : target?.status === 'queued'
              ? '已排队'
              : target?.status === 'stopping'
                ? '停止中'
                : '进行中';
          return (
            <button
              key={item.id}
              type="button"
              onClick={() => (target ? onLocate(item.id, target) : onSelect(item.id))}
              className="flex min-h-12 min-w-0 cursor-pointer items-center gap-3 rounded-da-tile border-0 px-3 py-2 text-left text-sm text-da-ink transition-colors hover:bg-da-well focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-da-ring"
            >
              <span
                className={cn(
                  'grid size-8 shrink-0 place-items-center rounded-da-ribbon',
                  approval
                    ? 'bg-da-warning-tint text-da-warning'
                    : target
                      ? 'bg-da-accent-soft text-da-accent-fg'
                      : 'dm-inset text-da-fg-muted',
                )}
              >
                <Icon
                  aria-hidden
                  className={cn('size-4', target?.status === 'running' && 'motion-safe:animate-spin')}
                />
              </span>
              <span className="grid min-w-0 flex-1 grid-cols-1 gap-0.5">
                <span className="truncate font-medium">{item.title}</span>
                {target?.title && target.title !== item.title && (
                  <span className="truncate text-xs text-da-fg-muted">{target.title}</span>
                )}
              </span>
              {target ? (
                <span
                  className={cn('shrink-0 text-xs font-medium', approval ? 'text-da-warning' : 'text-da-accent-fg')}
                >
                  {status}
                </span>
              ) : (
                <time dateTime={item.updatedAt} className="shrink-0 text-xs tabular-nums text-da-fg-muted">
                  {new Date(item.updatedAt).toLocaleDateString('zh-CN')}
                </time>
              )}
              <ChevronRight aria-hidden className="size-3.5 text-da-fg-muted" />
            </button>
          );
        })}
      </div>
    </section>
  );
}

export function AgentWorkspaceSheet({
  open,
  activeTab,
  activeReviewProposalId,
  workspaceActionScope,
  workspaceStarterAfterClose,
  onClose,
  onApplyStarter,
  children,
}: {
  open: boolean;
  activeTab: WorkspaceTab;
  activeReviewProposalId: string | null;
  workspaceActionScope: string;
  workspaceStarterAfterClose: RefObject<ExternalStarterPayload | undefined>;
  onClose: () => void;
  onApplyStarter: (starter: ExternalStarterPayload) => void;
  children: ReactNode;
}) {
  const focus = useModalReturnFocus('[data-slot="agent-overview-trigger"]');
  return (
    <Sheet
      open={open}
      onOpenChange={nextOpen => {
        if (!nextOpen) onClose();
      }}
    >
      <SheetContent
        showCloseButton={false}
        side="right"
        aria-describedby={undefined}
        className="designme-agent w-full max-w-none sm:max-w-[640px] gap-0 p-0 pb-[env(safe-area-inset-bottom)] "
        onOpenAutoFocus={focus.remember}
        onCloseAutoFocus={event => {
          const starter = workspaceStarterAfterClose.current;
          workspaceStarterAfterClose.current = undefined;
          if (starter?.scope === workspaceActionScope) {
            event.preventDefault();
            onApplyStarter(starter);
          } else focus.restore(event);
        }}
        onEscapeKeyDown={event => {
          if (isImeComposing(event)) {
            event.preventDefault();
            return;
          }
          if (
            event.target instanceof Element &&
            event.target.closest('[role="dialog"], dialog')?.getAttribute('data-slot') !== 'sheet-content'
          ) {
            event.preventDefault();
          }
        }}
      >
        <SheetTitle className="sr-only">
          {activeReviewProposalId
            ? '变更审阅'
            : activeTab === 'trace'
              ? '执行轨迹'
              : activeTab === 'subagents'
                ? '子任务详情'
                : activeTab === 'files' || activeTab === 'terminal'
                  ? '文件与终端'
                  : '产物预览'}
        </SheetTitle>
        {children}
      </SheetContent>
    </Sheet>
  );
}

import { PanelRightClose } from 'lucide-react';
import { useState } from 'react';
import { Tooltip, TooltipContent, TooltipProvider, TooltipTrigger } from '../designme/tooltip';
import { BreathingAmberDot, OverviewHubContent } from './overview-hub-content';
import type { ConversationOverviewSummary, OverviewOutputsTarget, OverviewReviewTarget } from './overview-summary';

export const OVERVIEW_RAIL_COLLAPSED_KEY = 'dontsapp:agent:overview-rail-collapsed';
export const OVERVIEW_RAIL_WIDTH = 272;

export function readOverviewRailCollapsed(): boolean {
  try {
    return window.localStorage.getItem(OVERVIEW_RAIL_COLLAPSED_KEY) === 'true';
  } catch {
    return false;
  }
}

export function writeOverviewRailCollapsed(collapsed: boolean): void {
  try {
    window.localStorage.setItem(OVERVIEW_RAIL_COLLAPSED_KEY, collapsed ? 'true' : 'false');
  } catch {
    // Ignore storage quota or privacy-mode errors.
  }
}

export interface AgentOverviewRailProps {
  summary: ConversationOverviewSummary;
  activeSubagent?: { taskId: string; childId: string } | null | undefined;
  onCollapse: () => void;
  onOpenReview: (target: OverviewReviewTarget) => void;
  onOpenOutputsOrFiles: (target: OverviewOutputsTarget) => void;
  onOpenTerminal: (taskId: string) => void;
  onOpenTrace: (taskId: string) => void;
  onOpenSubagent: (taskId: string, childId: string) => void;
  onOpenSkills: () => void;
  onOpenConnections: () => void;
  onOpenSchedules: () => void;
  onOpenSettings: () => void;
}

export function AgentOverviewRail({
  summary,
  activeSubagent = null,
  onCollapse,
  onOpenReview,
  onOpenOutputsOrFiles,
  onOpenTerminal,
  onOpenTrace,
  onOpenSubagent,
  onOpenSkills,
  onOpenConnections,
  onOpenSchedules,
  onOpenSettings,
}: AgentOverviewRailProps) {
  const [skillsOpen, setSkillsOpen] = useState(false);
  const [subagentsExpanded, setSubagentsExpanded] = useState(true);
  const [showAllSubagents, setShowAllSubagents] = useState(false);

  return (
    <TooltipProvider>
      <div
        data-agent-overview-rail=""
        className="designme-agent da-glass-panel flex h-fit max-h-full min-h-0 w-full min-w-0 flex-col overflow-hidden rounded-da-panel text-da-ink"
      >
        <header className="flex h-10 shrink-0 items-center justify-between gap-2 border-b-[0.5px] border-da-hairline px-3.5">
          <div className="flex min-w-0 items-center gap-2">
            <span className="text-[13px] font-semibold text-da-ink-2">概览</span>
            {summary.pendingTotal > 0 ? (
              <span className="da-tabular inline-flex shrink-0 items-center gap-1 rounded-full bg-da-accent-soft px-2 py-0.5 text-[11px] font-medium text-da-accent-fg">
                <span aria-hidden className="size-1.5 shrink-0 rounded-full bg-da-amber" />
                {summary.pendingTotal} 待确认
              </span>
            ) : summary.runningCount > 0 ? (
              <span className="da-tabular inline-flex shrink-0 items-center gap-1 rounded-full bg-da-well px-2 py-0.5 text-[11px] font-medium text-da-amber">
                <BreathingAmberDot />
                {summary.runningCount} 运行中
              </span>
            ) : null}
          </div>
          <Tooltip>
            <TooltipTrigger asChild>
              <button
                type="button"
                aria-label="收起概览"
                title="收起概览"
                onClick={onCollapse}
                className="grid size-7 shrink-0 cursor-pointer place-items-center rounded-full text-da-ink-2 outline-none transition-[background-color,color,scale] duration-(--da-dur-fast) hover:bg-da-well hover:text-da-ink focus-visible:ring-[3px] focus-visible:ring-da-ring motion-safe:active:scale-[0.97] [&_svg]:size-3.5"
              >
                <PanelRightClose aria-hidden />
              </button>
            </TooltipTrigger>
            <TooltipContent>收起概览</TooltipContent>
          </Tooltip>
        </header>
        <div className="min-h-0 min-w-0 overflow-x-hidden overflow-y-auto overscroll-contain p-1.5">
          <OverviewHubContent
            hideHeader
            summary={summary}
            workspaceOpen={false}
            compact={false}
            activeSubagent={activeSubagent}
            skillsOpen={skillsOpen}
            onToggleSkills={() => setSkillsOpen(value => !value)}
            subagentsExpanded={subagentsExpanded}
            onToggleSubagents={() => setSubagentsExpanded(value => !value)}
            showAllSubagents={showAllSubagents}
            onShowAllSubagents={() => setShowAllSubagents(true)}
            closeAndRun={fn => fn()}
            onOpenReview={onOpenReview}
            onOpenOutputsOrFiles={onOpenOutputsOrFiles}
            onOpenTerminal={onOpenTerminal}
            onOpenTrace={onOpenTrace}
            onOpenSubagent={onOpenSubagent}
            onOpenSkills={onOpenSkills}
            onOpenConnections={onOpenConnections}
            onOpenSchedules={onOpenSchedules}
            onOpenSettings={onOpenSettings}
          />
        </div>
      </div>
    </TooltipProvider>
  );
}

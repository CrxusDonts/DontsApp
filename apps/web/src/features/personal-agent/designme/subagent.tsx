import { cn } from '@dontsapp/ui/kit/cn';
import { Ban, Check, ChevronDown, ChevronRight, CircleAlert, Clock, LoaderCircle, Users } from 'lucide-react';
import type { ReactNode } from 'react';
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from './collapsible';
import { TextShimmer } from './text-shimmer';

interface ParallelAgentsProps {
  open?: boolean;
  defaultOpen?: boolean;
  onOpenChange?: (open: boolean) => void;
  collapsible?: boolean;
  header: ReactNode;
  headerTitle?: string;
  headerAction?: ReactNode;
  trailing?: ReactNode;
  quiet?: boolean;
  children: ReactNode;
}

export function ParallelAgents({
  open,
  defaultOpen = true,
  onOpenChange,
  collapsible = true,
  header,
  headerTitle,
  headerAction,
  trailing,
  quiet,
  children,
}: ParallelAgentsProps) {
  const headerClass =
    'flex min-h-8 w-full min-w-0 max-w-full items-center gap-2.5 text-left text-sm font-medium text-da-ink';
  const contents = (
    <>
      {quiet ? (
        <Check aria-hidden className="size-4 shrink-0 text-da-success" />
      ) : (
        <Users aria-hidden className="size-4 shrink-0 text-da-ink-2" />
      )}
      <span className="min-w-0 flex-1 truncate">{header}</span>
      {trailing && <span className="shrink-0 text-[12.5px] text-da-fg-muted tabular-nums">{trailing}</span>}
    </>
  );
  return (
    <Collapsible
      open={collapsible ? open : true}
      defaultOpen={defaultOpen}
      onOpenChange={onOpenChange}
      data-slot="subagent-group"
      data-dm="parallel-agents"
      className="grid min-w-0 max-w-full grid-cols-1"
    >
      {collapsible ? (
        <div className="flex min-w-0 items-center gap-2">
          <CollapsibleTrigger
            data-slot="subagent-group-trigger"
            title={headerTitle}
            className={cn(
              headerClass,
              'group/parallel cursor-pointer rounded-da-ribbon px-1.5 transition-colors hover:bg-da-hover focus-visible:ring-2 focus-visible:ring-da-ring pointer-coarse:min-h-11',
              quiet && 'text-[13px] font-normal text-da-ink-2',
            )}
          >
            {contents}
            <ChevronDown
              aria-hidden
              className="size-3.5 shrink-0 text-da-ink-2 group-aria-expanded/parallel:rotate-180 motion-safe:transition-transform motion-safe:duration-(--da-spring-snappy-dur) motion-safe:ease-(--da-spring-snappy)"
            />
          </CollapsibleTrigger>
          {headerAction}
        </div>
      ) : (
        <h3 aria-label={headerTitle} title={headerTitle} className={headerClass}>
          {contents}
        </h3>
      )}
      <CollapsibleContent className="min-w-0 max-w-full">
        <div className="px-1 pt-2 pb-3">
          <div
            data-slot="subagent-group-panel"
            className="dm-panel @container/subagent grid min-w-0 max-w-full grid-cols-1 overflow-hidden px-2 py-1"
          >
            {children}
          </div>
        </div>
      </CollapsibleContent>
    </Collapsible>
  );
}

const statuses = {
  running: { label: '运行中', icon: LoaderCircle, tone: 'text-da-accent-fg' },
  done: { label: '已完成', icon: Check, tone: 'text-da-success' },
  error: { label: '失败', icon: CircleAlert, tone: 'text-da-danger' },
  cancelled: { label: '已取消', icon: Ban, tone: 'text-da-ink-2' },
};
export type SubagentStatus = keyof typeof statuses;

interface LaneProps {
  title: string;
  status: SubagentStatus;
  isTimeout?: boolean;
  activity?: string | undefined;
  subtitle?: ReactNode;
  iterationMetric?: string | undefined;
  durationMetric?: string | undefined;
  iterations?: number | null | undefined;
  limit?: number | null | undefined;
  actions?: ReactNode;
  selected?: boolean;
  triggerAriaLabel?: string;
  onOpen?: (() => void) | undefined;
  footer?: ReactNode;
}

export function AgentLane({
  title,
  status,
  isTimeout,
  activity,
  subtitle,
  iterationMetric,
  durationMetric,
  iterations,
  limit,
  actions,
  selected,
  triggerAriaLabel,
  onOpen,
  footer,
}: LaneProps) {
  const running = status === 'running';
  const done = status === 'done';
  const Icon = isTimeout ? Clock : statuses[status].icon;
  const label = isTimeout ? '超时' : statuses[status].label;
  const tone = statuses[status].tone;
  const ratio =
    running && iterations != null && limit && limit > 0 ? Math.max(0, Math.min(1, iterations / limit)) : null;
  const detailClass =
    'pointer-events-none m-0 min-w-0 max-w-full [overflow-wrap:anywhere] @max-[380px]/subagent:text-balance @max-[380px]/subagent:line-clamp-2 @min-[380px]/subagent:truncate text-[12.5px] leading-5';
  const titleClass =
    'block w-full min-w-0 max-w-full truncate text-left text-[13.5px] leading-5 font-medium text-da-ink';

  return (
    <div
      data-slot="subagent-row"
      data-status={status}
      data-selected={selected || undefined}
      className={cn(
        'relative grid min-w-0 max-w-full grid-cols-1 rounded-da-ribbon px-2 py-3 transition-colors',
        selected ? 'bg-da-accent-soft' : onOpen && 'hover:bg-da-hover',
      )}
    >
      <div className="flex min-w-0 items-center gap-2 @max-[450px]/subagent:flex-wrap @min-[380px]/subagent:gap-3">
        <span
          aria-hidden
          className={cn(
            'relative grid size-[34px] shrink-0 place-items-center rounded-da-ribbon',
            tone,
            running ? 'bg-da-surface ring-1 ring-current/25' : 'bg-current/10',
          )}
        >
          <Icon
            data-status-icon={isTimeout ? 'timeout' : status}
            data-part={done ? 'done' : undefined}
            className={cn('size-[17px]', running && 'motion-safe:animate-spin')}
          />
        </span>
        <div className="grid min-w-0 flex-1 grid-cols-1 gap-0.5">
          {onOpen ? (
            <button
              type="button"
              onClick={onOpen}
              aria-pressed={Boolean(selected)}
              aria-label={
                triggerAriaLabel ?? [title, label, iterationMetric, durationMetric].filter(Boolean).join('，')
              }
              title={title}
              className={cn(
                titleClass,
                'cursor-pointer outline-none after:absolute after:inset-0 after:rounded-da-ribbon focus-visible:after:ring-2 focus-visible:after:ring-da-ring',
              )}
            >
              {title}
            </button>
          ) : (
            <span title={title} className={titleClass}>
              {title}
            </span>
          )}
          {running && activity && (
            <TextShimmer title={activity} className={detailClass}>
              {activity}
            </TextShimmer>
          )}
          {!running && !done && subtitle && <p className={cn(detailClass, tone)}>{subtitle}</p>}
        </div>
        {ratio != null && (
          <span
            role="meter"
            aria-label="已使用迭代轮次"
            aria-valuenow={Math.round(ratio * 100)}
            aria-valuetext={iterationMetric}
            className={cn(
              'hidden h-2 w-[15%] overflow-hidden rounded-full bg-current/15 @min-[500px]/subagent:block',
              tone,
            )}
          >
            <span
              className="block h-full origin-left rounded-full bg-current motion-safe:transition-transform motion-safe:duration-(--da-spring-fluid-dur) motion-safe:ease-(--da-spring-fluid)"
              style={{ transform: `scaleX(${ratio})` }}
            />
          </span>
        )}
        {(iterationMetric || durationMetric) && (
          <span className="pointer-events-none inline-flex shrink-0 items-center text-xs text-da-ink-2 tabular-nums">
            {iterationMetric && (
              <span className={durationMetric ? '@max-[380px]/subagent:hidden' : undefined}>
                {iterationMetric}
                {durationMetric ? ' ·\u00a0' : ''}
              </span>
            )}
            {durationMetric && <span>{durationMetric}</span>}
          </span>
        )}
        <span
          className={cn(
            'inline-flex shrink-0 items-center gap-1 rounded-da-ribbon bg-current/10 px-2 py-1 text-[11.5px] leading-none @max-[420px]/subagent:sr-only',
            tone,
          )}
        >
          {label}
        </span>
        {actions && (
          <div className="relative z-10 flex shrink-0 flex-wrap items-center gap-1 @max-[450px]/subagent:order-last @max-[450px]/subagent:basis-full @max-[450px]/subagent:ps-11">
            {actions}
          </div>
        )}
        {onOpen && (
          <ChevronRight
            aria-hidden
            data-slot="subagent-drill-in"
            className="pointer-events-none size-3.5 shrink-0 text-da-ink-2"
          />
        )}
      </div>
      {footer && <div className="relative z-10 mt-1 ps-11">{footer}</div>}
    </div>
  );
}

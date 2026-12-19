import { cn } from '@dontsapp/ui/kit/cn';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { Activity, ChevronRight, Clock, SparklesIcon, Workflow, WrenchIcon } from 'lucide-react';
import * as React from 'react';
import { formatCompactTokenCount, formatStepDurationMs } from '../../../ui/format-utils';
import { usePrefersReducedMotion } from '../../../ui/use-media-query';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';

type SpanKind = 'agent' | 'llm' | 'tool';

export type TraceSpan<TMeta = unknown> = {
  id: string;
  name: string;
  subtitle?: string | undefined;
  kind: SpanKind;
  /** Seconds from the start of the run. */
  start: number;
  /** Omit while running. A finished span without a measured duration has a null end. */
  end?: number | null | undefined;
  tokens?: number | undefined;
  error?: boolean | undefined;
  cancelled?: boolean | undefined;
  isTimeout?: boolean | undefined;
  tooltipDetail?: string | undefined;
  /** True when the span can be expanded to lazily load nested children. */
  expandable?: boolean | undefined;
  disclosureOnly?: boolean;
  loadingChildren?: boolean | undefined;
  meta?: TMeta | undefined;
  children?: TraceSpan<TMeta>[] | undefined;
};

type TraceViewProps<TMeta = unknown> = Omit<React.ComponentProps<'div'>, 'children'> & {
  spans: TraceSpan<TMeta>[];
  /** Current time in seconds for running spans; ticks on a throttled interval when omitted and active. */
  now?: number | undefined;
  /** Pause live ticker when the enclosing tab or panel is hidden. */
  active?: boolean | undefined;
  selectedSpanId?: string | null | undefined;
  onSelectSpan?: ((span: TraceSpan<TMeta>) => void) | undefined;
  onToggleSpan?: ((span: TraceSpan<TMeta>, open: boolean) => void) | undefined;
  titleText?: string | undefined;
  statusText?: string | undefined;
  elapsed?: string | undefined;
  startedAt?: number | null | undefined;
  onCloseDetail?: (() => void) | undefined;
  emptyLabel?: string | undefined;
};

const ICON: Record<SpanKind, React.ComponentType<{ className?: string }>> = {
  agent: Workflow,
  llm: SparklesIcon,
  tool: WrenchIcon,
};

const BAR: Record<SpanKind, string> = {
  agent: 'bg-da-ink-2',
  llm: 'bg-da-amber',
  tool: 'bg-da-success',
};

const LEGEND_LABEL: Record<SpanKind, string> = {
  agent: '智能体',
  llm: '模型',
  tool: '工具',
};

const RULER_STEPS = [
  0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 14400, 28800, 43200, 86400,
] as const;

function pickRulerStep(domainSec: number, width: number): number {
  const maxIntervals = Math.max(2, Math.min(5, Math.floor(width / 46)));
  const matched = RULER_STEPS.find(candidate => domainSec / candidate <= maxIntervals);
  if (matched !== undefined) return matched;
  const rawHours = Math.ceil(domainSec / maxIntervals / 3600);
  return Math.max(24, Math.ceil(rawHours / 24) * 24) * 3600;
}

const ROW_GRID_CLASS =
  'grid min-w-0 max-w-full grid-cols-[minmax(0,11fr)_minmax(0,8fr)_52px] items-center gap-2 @min-[480px]/trace:grid-cols-[minmax(0,11fr)_minmax(0,8fr)_52px_52px]';

function collectAllSpans<TMeta>(spans: readonly TraceSpan<TMeta>[]): TraceSpan<TMeta>[] {
  const result: TraceSpan<TMeta>[] = [];
  const visit = (list: readonly TraceSpan<TMeta>[]) => {
    for (const span of list) {
      result.push(span);
      if (span.children?.length) visit(span.children);
    }
  };
  visit(spans);
  return result;
}

function flattenVisible<TMeta>(
  spans: readonly TraceSpan<TMeta>[],
  collapsedIds: ReadonlySet<string>,
  depth = 0,
): { span: TraceSpan<TMeta>; depth: number }[] {
  const rows: { span: TraceSpan<TMeta>; depth: number }[] = [];
  for (const span of spans) {
    rows.push({ span, depth });
    if (span.children?.length && !collapsedIds.has(span.id)) {
      rows.push(...flattenVisible(span.children, collapsedIds, depth + 1));
    }
  }
  return rows;
}

function formatTickLabel(seconds: number): string {
  if (seconds === 0) return '0s';
  if (seconds >= 86400 && seconds % 86400 === 0) return `${seconds / 86400}d`;
  if (seconds >= 3600 && seconds % 3600 === 0) return `${seconds / 3600}h`;
  if (seconds >= 60 && seconds % 60 === 0) return `${seconds / 60}m`;
  return Number.isInteger(seconds) ? `${seconds}s` : `${seconds.toFixed(1)}s`;
}

function totalTokens<T>(spans: TraceSpan<T>[]): number {
  return spans.reduce((count, span) => count + (span.tokens ?? totalTokens(span.children ?? [])), 0);
}

function useClock(running: boolean, startedAt: number | null | undefined, minimum: number) {
  const reduced = usePrefersReducedMotion();
  const [time, setTime] = React.useState(minimum);
  React.useEffect(() => {
    if (!running) return;
    const origin = startedAt && startedAt > 0 ? startedAt : Date.now() - minimum * 1000;
    const update = () => setTime(Math.max(0, (Date.now() - origin) / 1000));
    update();
    const id = setInterval(update, reduced ? 1000 : 250);
    return () => clearInterval(id);
  }, [running, startedAt, reduced, minimum]);
  return Math.max(minimum, time);
}

function useAxisWidth(visible: boolean) {
  const ref = React.useRef<HTMLDivElement>(null);
  const [width, setWidth] = React.useState(240);
  React.useLayoutEffect(() => {
    const axis = ref.current;
    if (!visible || !axis || typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver(entries => {
      const w = entries[0]?.contentRect.width;
      if (w) setWidth(w);
    });
    observer.observe(axis);
    return () => observer.disconnect();
  }, [visible]);
  return { ref, width };
}

export function TraceView<T>({
  spans,
  now: controlledTime,
  startedAt,
  active = true,
  selectedSpanId,
  onSelectSpan,
  onToggleSpan,
  onCloseDetail,
  titleText,
  statusText,
  elapsed,
  emptyLabel = '暂无执行轨迹',
  className,
  ...props
}: TraceViewProps<T>) {
  const [collapsed, setCollapsed] = React.useState<ReadonlySet<string>>(() => new Set());
  const all = React.useMemo(() => collectAllSpans(spans), [spans]);
  const rows = React.useMemo(() => flattenVisible(spans, collapsed), [spans, collapsed]);
  const running = all.some(span => span.end === undefined);
  const recorded = all.reduce((end, span) => Math.max(end, span.end ?? span.start), 0);
  const tick = useClock(running && active && controlledTime === undefined, startedAt, recorded);
  const now = Math.max(recorded, controlledTime ?? tick);
  const { ref: axis, width } = useAxisWidth(all.length > 0);
  const [focused, setFocused] = React.useState<string>();
  const stop = rows.some(({ span }) => span.id === focused) ? focused : rows[0]?.span.id;
  const tokens = totalTokens(spans);

  if (!all.length) {
    return (
      <div
        data-slot="trace-waterfall"
        className={cn('dm-panel flex min-w-0 flex-col items-center gap-2 px-6 py-10 text-sm text-da-ink-2', className)}
        {...props}
      >
        <Activity aria-hidden className="size-6" />
        {emptyLabel}
      </div>
    );
  }

  const end = running ? now : recorded;
  const domain = Math.max(1, end) * 1.08;
  const step = pickRulerStep(domain, width);
  const ticks = Array.from({ length: Math.floor(domain / step) + 1 }, (_, i) => i * step);
  const labels = ticks.filter(t => t <= domain * 0.92);
  const current = `${(end / domain) * 100}%`;
  const rowTime = formatStepDurationMs(end * 1000);

  function toggle(span: TraceSpan<T>) {
    if (span.loadingChildren) return;
    const open = Boolean(span.children?.length) && !collapsed.has(span.id);
    const next = new Set(collapsed);
    if (open) next.add(span.id);
    else next.delete(span.id);
    onToggleSpan?.(span, !open);
    setCollapsed(next);
  }

  function select(span: TraceSpan<T>) {
    if (span.disclosureOnly) toggle(span);
    else onSelectSpan?.(span);
  }

  function handleKey(event: React.KeyboardEvent<HTMLDivElement>, index: number) {
    if (event.target !== event.currentTarget || event.altKey || event.ctrlKey || event.metaKey) return;
    const { span, depth } = rows[index]!;
    const expanded = Boolean(span.children?.length) && !collapsed.has(span.id);
    let target: number | undefined;
    switch (event.key) {
      case 'Home':
        target = 0;
        break;
      case 'End':
        target = rows.length - 1;
        break;
      case 'ArrowUp':
        target = index - 1;
        break;
      case 'ArrowDown':
        target = index + 1;
        break;
      case 'ArrowLeft':
        if (expanded) toggle(span);
        else if (depth > 0) {
          target = index - 1;
          while (target > 0 && rows[target]!.depth >= depth) target--;
        }
        break;
      case 'ArrowRight':
        if (expanded) target = index + 1;
        else if (span.expandable || span.children?.length) toggle(span);
        break;
      case 'Enter':
      case ' ':
        select(span);
        break;
      case 'Escape':
        if (!selectedSpanId || !onCloseDetail) return;
        event.stopPropagation();
        onCloseDetail();
        break;
      default:
        return;
    }
    event.preventDefault();
    if (target != null)
      event.currentTarget.parentElement?.querySelectorAll<HTMLElement>('[role="treeitem"]')[target]?.focus();
  }

  return (
    <div
      data-slot="trace-waterfall"
      data-dm="trace-view"
      className={cn(
        'dm-panel @container/trace flex min-w-0 max-w-full shrink-0 flex-col overflow-hidden px-4 pt-4 pb-3 text-[13px] tabular-nums',
        className,
      )}
      {...props}
    >
      <div className="flex min-w-0 items-center gap-3">
        <span className="grid size-8 shrink-0 place-items-center rounded-[9px] bg-da-well text-da-ink-2">
          <Activity aria-hidden className="size-4" />
        </span>
        <div className="min-w-0 flex-1">
          <div className="truncate text-sm font-medium" title={titleText}>
            {titleText || '执行过程'}
          </div>
          <div className="truncate text-xs text-da-fg-muted" title={statusText}>
            {statusText || `${all.length} 条记录`}
          </div>
        </div>
        <div className="flex shrink-0 flex-wrap items-baseline justify-end gap-x-2 gap-y-1 @max-[350px]/trace:flex-col">
          {tokens > 0 && <span className="text-xs text-da-fg-muted">{tokens.toLocaleString('zh-CN')} tok</span>}
          <span className="font-medium" title={elapsed ? `总耗时 ${elapsed}` : undefined}>
            {elapsed || rowTime}
          </span>
        </div>
      </div>
      <div
        aria-label="执行记录类型"
        role="list"
        className="flex min-w-0 flex-wrap gap-x-3 gap-y-1 pt-2 pb-3 text-xs text-da-fg-muted @min-[360px]/trace:ps-11"
      >
        {(['agent', 'llm', 'tool'] as const).map(kind => (
          <span role="listitem" key={kind} className="inline-flex items-center gap-1.5">
            <span aria-hidden className={cn('size-2 rounded-[2px]', BAR[kind])} />
            {LEGEND_LABEL[kind]}
            <span className="font-medium text-da-ink-2">{all.filter(span => span.kind === kind).length}</span>
          </span>
        ))}
      </div>
      <div data-slot="trace-rows-scroll" className="-mx-2 min-h-0 flex-1 overflow-x-hidden overflow-y-auto">
        <div
          className={cn(
            ROW_GRID_CLASS,
            'sticky top-0 z-10 h-[30px] border-t border-da-hairline bg-da-surface px-2 text-[11px] text-da-fg-muted',
          )}
        >
          <span className="ps-2 @min-[360px]/trace:ps-11">执行步骤</span>
          <div ref={axis} className="relative h-4 min-w-0 overflow-hidden">
            {labels.map(value => (
              <span
                key={value}
                data-slot="trace-ruler-tick"
                style={{ left: `${(value / domain) * 100}%` }}
                className="absolute whitespace-nowrap not-first:-translate-x-1/2"
              >
                {formatTickLabel(value)}
              </span>
            ))}
          </div>
          <span className="hidden text-right @min-[480px]/trace:block">Token</span>
          <span className="text-right">耗时</span>
        </div>
        <div role="tree" aria-label="执行轨迹" className="relative min-w-0">
          <div aria-hidden className={cn(ROW_GRID_CLASS, 'pointer-events-none absolute inset-0 px-2')}>
            <div data-slot="trace-gridlines" className="relative col-start-2 h-full min-w-0">
              {ticks.map(t => (
                <span
                  key={t}
                  className="absolute inset-y-0 w-px bg-da-hairline/60"
                  style={{ left: `${(t / domain) * 100}%` }}
                />
              ))}
              {running && (
                <span
                  data-slot="trace-now"
                  className="absolute inset-y-0 w-px bg-da-accent/60"
                  style={{ left: current }}
                />
              )}
            </div>
          </div>
          <TooltipProvider delayDuration={150} skipDelayDuration={300}>
            {rows.map(({ span, depth }, index) => {
              const Icon = span.isTimeout ? Clock : ICON[span.kind];
              const live = span.end === undefined;
              const start = Math.max(0, span.start);
              const measured = span.end !== null;
              const duration = measured ? Math.max(0, (span.end ?? now) - start) : 0;
              const durationText = measured ? formatStepDurationMs(Math.round(duration * 1000)) : null;
              const expandable = !!(span.expandable || span.children?.length);
              const expanded = Boolean(span.children?.length) && !collapsed.has(span.id);
              const selected = selectedSpanId === span.id;
              const label = [
                span.name,
                span.subtitle,
                span.isTimeout ? '超时' : span.error ? '失败' : span.cancelled ? '已取消' : live ? '执行中' : '',
                !measured ? '未记录耗时' : duration < 0.1 ? durationText : `${duration.toFixed(2)}s`,
                span.tooltipDetail,
                span.tokens ? `${span.tokens.toLocaleString('zh-CN')} tok` : '',
              ]
                .filter(Boolean)
                .join(' · ');
              return (
                <Tooltip key={span.id} content={<span className="tabular-nums [overflow-wrap:anywhere]">{label}</span>}>
                  <div
                    role="treeitem"
                    tabIndex={stop === span.id ? 0 : -1}
                    aria-selected={selected}
                    aria-level={depth + 1}
                    aria-expanded={expandable ? expanded : undefined}
                    aria-label={label}
                    data-span-id={span.id}
                    data-span-kind={span.kind}
                    onFocus={() => setFocused(span.id)}
                    onKeyDown={event => handleKey(event, index)}
                    onClick={event => {
                      event.currentTarget.focus({ preventScroll: true });
                      select(span);
                    }}
                    className={cn(
                      ROW_GRID_CLASS,
                      'relative min-h-8 scroll-mt-8 cursor-pointer rounded-[10px] px-2 text-left transition-colors hover:bg-da-hover/80 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-da-ring aria-selected:bg-da-hover pointer-coarse:min-h-10',
                    )}
                  >
                    <div
                      className="flex min-w-0 items-center gap-1.5"
                      style={{ paddingInlineStart: Math.min(depth, 3) * 12 }}
                    >
                      {expandable ? (
                        <button
                          type="button"
                          tabIndex={-1}
                          aria-label={expanded ? '收起' : '展开'}
                          aria-expanded={expanded}
                          onClick={event => {
                            event.stopPropagation();
                            event.currentTarget.closest<HTMLElement>('[role=treeitem]')?.focus({ preventScroll: true });
                            toggle(span);
                          }}
                          className="relative grid size-4 shrink-0 cursor-pointer place-items-center rounded-md text-da-ink-2 after:absolute after:-inset-1 hover:bg-da-well"
                        >
                          {span.loadingChildren ? (
                            <Spinner size="sm" label="加载步骤" />
                          ) : (
                            <ChevronRight
                              aria-hidden
                              className={cn('size-3.5 motion-safe:transition-transform', expanded && 'rotate-90')}
                            />
                          )}
                        </button>
                      ) : (
                        <span
                          aria-hidden
                          className="h-3 w-2 shrink-0 rounded-es-md border-s border-b border-da-hairline"
                        />
                      )}
                      <Icon
                        aria-hidden
                        className={cn(
                          'size-3.5 shrink-0 @max-[360px]/trace:hidden',
                          span.error ? 'text-da-danger' : 'text-da-ink-2',
                        )}
                      />
                      <span
                        className={cn(
                          'min-w-0 truncate',
                          span.error ? 'text-da-danger' : span.cancelled ? 'text-da-fg-muted' : 'text-da-ink',
                        )}
                      >
                        {span.name}
                      </span>
                      {span.isTimeout && <span className="shrink-0 text-[11px] text-da-danger">超时</span>}
                    </div>
                    <div className="relative h-[10px] min-w-0 overflow-hidden">
                      {measured && (
                        <span
                          className={cn(
                            'absolute inset-y-0 min-w-[3px] overflow-hidden rounded-[4px]',
                            span.error ? 'bg-da-danger' : span.cancelled ? 'bg-da-ink-3' : BAR[span.kind],
                          )}
                          style={{ left: `${(start / domain) * 100}%`, width: `${(duration / domain) * 100}%` }}
                        >
                          {live && (
                            <span className="absolute inset-y-0 end-0 w-4 bg-linear-to-r from-transparent to-white/75 motion-safe:animate-pulse" />
                          )}
                        </span>
                      )}
                    </div>
                    <span className="hidden text-right text-xs text-da-fg-muted @min-[480px]/trace:block">
                      {span.tokens ? formatCompactTokenCount(span.tokens) : '—'}
                    </span>
                    <span
                      className={cn(
                        'truncate text-right text-xs',
                        span.error ? 'text-da-danger' : live ? 'text-da-accent-fg' : 'text-da-ink-2',
                      )}
                    >
                      {durationText ?? '—'}
                    </span>
                  </div>
                </Tooltip>
              );
            })}
          </TooltipProvider>
        </div>
      </div>
    </div>
  );
}

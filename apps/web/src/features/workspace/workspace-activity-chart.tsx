import type { BackendComponents } from '@dontsapp/api-client';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Dialog, DialogTrigger } from '@dontsapp/ui/kit/dialog';
import { DA_DURATIONS, DA_SPRINGS, useMediaQuery, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { RollingNumber } from '@dontsapp/ui/kit/rolling-number';
import { ChevronLeft, ChevronRight } from 'lucide-react';
import { AnimatePresence, motion } from 'motion/react';
import {
  type CSSProperties,
  type KeyboardEvent,
  type PointerEvent as ReactPointerEvent,
  useEffect,
  useId,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
} from 'react';
import { activityDateLabel, activityDateNumber, activityIsoDate } from './workspace-activity-date';
import { WorkspaceActivityDay } from './workspace-activity-day';

type ActivitySummary = BackendComponents['schemas']['WorkspaceActivitySummary'];
type ActivityDay = ActivitySummary['days'][number];

const breakpoint = '(min-width: 1024px)';
const fill = {
  writing: ['bg-da-well', 'bg-da-action/45', 'bg-da-action/75', 'bg-da-accent-fg/75', 'bg-da-accent-fg'],
  agent: ['bg-da-well', 'bg-da-ink-3/50', 'bg-da-ink-2/55', 'bg-da-ink-2/85', 'bg-da-ink'],
};

export function isActivityCount(value: unknown): value is number {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0;
}

function windowDateLabel(date: string, currentYear: string) {
  return activityDateLabel(date, date.slice(0, 4) !== currentYear);
}

function dayCounts(day: ActivityDay | undefined) {
  // 服务端省略范围内活动为零的日期。
  return day ?? { editedPages: 0, newCaptures: 0, activeConversations: 0 };
}

function dayScore(day: ReturnType<typeof dayCounts>): number {
  const edited = isActivityCount(day.editedPages) ? day.editedPages : 0;
  const captures = isActivityCount(day.newCaptures) ? day.newCaptures : 0;
  const chats = isActivityCount(day.activeConversations) ? day.activeConversations : 0;
  return edited + captures + chats;
}

function describeDayParts(day: ReturnType<typeof dayCounts>) {
  const { editedPages, newCaptures, activeConversations } = day;
  if (editedPages === 0 && newCaptures === 0 && activeConversations === 0) {
    return [] as const;
  }
  const items: Array<{ key: string; prefix: string; value: number; suffix: string }> = [];
  if (isActivityCount(editedPages)) items.push({ key: 'edited', prefix: '编辑 ', value: editedPages, suffix: ' 篇' });
  if (isActivityCount(newCaptures)) items.push({ key: 'captures', prefix: '收集 ', value: newCaptures, suffix: ' 条' });
  if (isActivityCount(activeConversations)) {
    items.push({ key: 'conversations', prefix: '会话 ', value: activeConversations, suffix: ' 个' });
  }
  return items;
}

function describeDay(day: ReturnType<typeof dayCounts>) {
  const parts = describeDayParts(day);
  if (parts.length === 0) return '当天没有活动';
  return parts.map(part => `${part.prefix}${part.value}${part.suffix}`).join(' · ');
}

function buildSmoothPath(points: ReadonlyArray<{ x: number; y: number }>): string {
  if (points.length === 0) return '';
  if (points.length === 1) return `M ${points[0]!.x.toFixed(1)} ${points[0]!.y.toFixed(1)}`;
  let d = `M ${points[0]!.x.toFixed(1)} ${points[0]!.y.toFixed(1)}`;
  for (let index = 0; index < points.length - 1; index += 1) {
    const current = points[index]!;
    const next = points[index + 1]!;
    const midX = (current.x + next.x) / 2;
    d += ` C ${midX.toFixed(1)} ${current.y.toFixed(1)}, ${midX.toFixed(1)} ${next.y.toFixed(1)}, ${next.x.toFixed(1)} ${next.y.toFixed(1)}`;
  }
  return d;
}

export function WorkspaceActivityChart({
  summary,
  summaryRange,
  accountId,
  timeZone,
}: {
  summary: ActivitySummary;
  summaryRange: string;
  accountId: string;
  timeZone: string;
}) {
  const wide = useMediaQuery(breakpoint, false);
  const reduced = usePrefersReducedMotion();
  const gradientId = useId();
  const visibleDays = wide ? 30 : 7;
  const first = activityDateNumber(summary.from);
  const last = activityDateNumber(summary.to);
  const [selectedDay, setSelectedDay] = useState<number | null>(null);
  const [detailOpen, setDetailOpen] = useState(false);
  const [scrubbing, setScrubbing] = useState(false);
  const [chartWidth, setChartWidth] = useState(600);
  const chartRef = useRef<HTMLDivElement>(null);
  const scrubbingRef = useRef(false);
  const scrubCleanupRef = useRef<(() => void) | null>(null);

  const selected = selectedDay === null ? last : Math.max(first, Math.min(last, selectedDay));
  const selectedDate = activityIsoDate(selected);
  const currentYear = summary.to.slice(0, 4);
  const selectedLabel = windowDateLabel(selectedDate, currentYear);
  const end = last - Math.floor((last - selected) / visibleDays) * visibleDays;
  const start = Math.max(first, end - visibleDays + 1);
  const shownDays = end - start + 1;
  const dates = Array.from({ length: shownDays }, (_, index) => activityIsoDate(start + index));
  const activityByDate = useMemo(() => new Map(summary.days.map(day => [day.date, day])), [summary.days]);
  const selectedCounts = dayCounts(activityByDate.get(selectedDate));
  const selectedCountItems = describeDayParts(selectedCounts);
  const selectedTotalScore = dayScore(selectedCounts);
  const selectedButton = useRef<HTMLButtonElement>(null);
  const shouldMoveFocus = useRef(false);

  useLayoutEffect(() => {
    if (shouldMoveFocus.current) {
      shouldMoveFocus.current = false;
      selectedButton.current?.focus();
    }
  }, [selected]);

  useLayoutEffect(() => {
    const el = chartRef.current;
    if (!el) return;
    const sync = () => {
      const nextWidth = Math.round(el.getBoundingClientRect().width);
      if (nextWidth > 0) setChartWidth(current => (current === nextWidth ? current : nextWidth));
    };
    sync();
    if (typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver(sync);
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  useEffect(() => () => scrubCleanupRef.current?.(), []);

  function onCalendarKey(event: KeyboardEvent<HTMLButtonElement>) {
    if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
    const positions: Record<string, number | undefined> = {
      ArrowLeft: selected - 1,
      ArrowRight: selected + 1,
      Home: start,
      End: end,
    };
    const next = positions[event.key];
    if (next === undefined) return;
    event.preventDefault();
    if (next >= first && next <= last && next !== selected) {
      shouldMoveFocus.current = true;
      setSelectedDay(next);
    }
  }

  function scrubAtClientX(clientX: number) {
    const el = chartRef.current;
    if (!el || shownDays <= 0) return;
    const rect = el.getBoundingClientRect();
    if (rect.width <= 0) return;
    const ratio = Math.max(0, Math.min(0.999999, (clientX - rect.left) / rect.width));
    const index = Math.min(shownDays - 1, Math.max(0, Math.floor(ratio * shownDays)));
    const nextDay = start + index;
    setSelectedDay(current => (current === nextDay ? current : nextDay));
  }

  function handleChartPointerDown(event: ReactPointerEvent<HTMLDivElement>) {
    if (event.pointerType === 'mouse' && event.button !== 0) return;
    event.preventDefault();
    scrubCleanupRef.current?.();
    scrubbingRef.current = true;
    setScrubbing(true);
    shouldMoveFocus.current = false;
    event.currentTarget.setPointerCapture?.(event.pointerId);
    scrubAtClientX(event.clientX);

    const pointerId = event.pointerId;
    const target = event.currentTarget;
    const onMove = (moveEvent: PointerEvent) => {
      if (!scrubbingRef.current) return;
      scrubAtClientX(moveEvent.clientX);
    };
    const cleanup = () => {
      scrubbingRef.current = false;
      setScrubbing(false);
      if (target.hasPointerCapture?.(pointerId)) {
        target.releasePointerCapture?.(pointerId);
      }
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', cleanup);
      window.removeEventListener('pointercancel', cleanup);
      scrubCleanupRef.current = null;
    };
    scrubCleanupRef.current = cleanup;
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', cleanup);
    window.addEventListener('pointercancel', cleanup);
  }

  const noActivity = summary.days.length === 0 && summary.modelRequests === 0;
  const previous = start > first;
  const next = end < last;
  const svgWidth = chartWidth;
  const svgHeight = 76;
  const drawKey = `${summaryRange}:${start}:${end}`;

  const { travelledPath, areaPath, futurePath, marker } = useMemo(() => {
    const scores = dates.map(date => dayScore(dayCounts(activityByDate.get(date))));
    const max = Math.max(1, ...scores);
    const baseY = 66;
    const topY = 14;
    const points = scores.map((score, index) => ({
      x: ((index + 0.5) / Math.max(1, shownDays)) * svgWidth,
      y: baseY - (score / max) * (baseY - topY),
    }));
    const selectedIndex = Math.max(
      0,
      dates.findIndex(date => date === selectedDate),
    );
    const travelledPoints = points.slice(0, selectedIndex + 1);
    const futurePoints = points.slice(selectedIndex);
    const travelled = buildSmoothPath(travelledPoints);
    const firstPt = travelledPoints[0];
    const lastPt = travelledPoints[travelledPoints.length - 1];
    const area =
      travelled && firstPt && lastPt
        ? `${travelled} L ${lastPt.x.toFixed(1)} ${baseY} L ${firstPt.x.toFixed(1)} ${baseY} Z`
        : '';
    const future = futurePoints.length > 1 ? buildSmoothPath(futurePoints) : '';
    const currentMarker = points[selectedIndex] ?? { x: svgWidth / 2, y: baseY };
    return {
      travelledPath: travelled,
      areaPath: area,
      futurePath: future,
      marker: currentMarker,
    };
  }, [activityByDate, dates, selectedDate, shownDays, svgWidth]);

  return (
    <Dialog open={detailOpen} onOpenChange={setDetailOpen}>
      <div role="group" aria-label="活动轨迹" className="grid gap-3 border-t-[0.5px] border-da-hairline pt-3.5">
        {noActivity && <p className="m-0 text-[13px] text-da-ink-2">所选范围暂无活动</p>}
        {(previous || next) && (
          <div className="flex items-center justify-between gap-2 text-[12px] text-da-ink-2">
            <span>活动轨迹</span>
            <div className="flex min-w-0 items-center gap-1">
              <IconButton
                size="sm"
                label="上一组日期"
                icon={<ChevronLeft size={14} aria-hidden="true" />}
                disabled={!previous}
                onClick={() => setSelectedDay(start - 1)}
              />
              <span className="da-tabular text-right">
                {start === end
                  ? windowDateLabel(activityIsoDate(start), currentYear)
                  : `${windowDateLabel(activityIsoDate(start), currentYear)}–${windowDateLabel(activityIsoDate(end), currentYear)}`}
              </span>
              <IconButton
                size="sm"
                label="下一组日期"
                icon={<ChevronRight size={14} aria-hidden="true" />}
                disabled={!next}
                onClick={() => setSelectedDay(Math.min(last, end + visibleDays))}
              />
            </div>
          </div>
        )}
        <div className="flex min-w-0 items-center justify-between gap-2 rounded-da-ribbon bg-da-well/75 px-3.5 py-2">
          <p
            aria-live="polite"
            aria-atomic="true"
            className="m-0 flex min-w-0 flex-wrap items-baseline gap-x-2.5 gap-y-0.5"
          >
            <time className="da-tabular shrink-0 text-[13.5px] font-semibold text-da-ink" dateTime={selectedDate}>
              {selectedLabel}
            </time>
            <span className="flex flex-wrap items-baseline gap-x-1.5 gap-y-0.5 text-[12.5px] text-da-ink-2">
              {selectedCountItems.length === 0 ? (
                <span>当天没有活动</span>
              ) : (
                selectedCountItems.map((item, index) => (
                  <span key={item.key} className="inline-flex items-baseline gap-1.5 whitespace-nowrap">
                    <RollingNumber prefix={item.prefix} value={item.value} suffix={item.suffix} locales="zh-CN" />
                    {index < selectedCountItems.length - 1 && <span aria-hidden="true">·</span>}
                  </span>
                ))
              )}
            </span>
          </p>
          <DialogTrigger asChild>
            <Button variant="ghost" size="sm" className="shrink-0 text-da-ink">
              查看当天 <ChevronRight size={14} aria-hidden="true" className="text-da-ink-3" />
            </Button>
          </DialogTrigger>
        </div>

        <div role="group" aria-label="按日期查看工作区活动" className="grid gap-2">
          <div
            ref={chartRef}
            data-slot="activity-chart"
            data-scrubbing={scrubbing ? 'true' : undefined}
            aria-hidden="true"
            onPointerDown={handleChartPointerDown}
            onPointerMove={event => {
              if (scrubbingRef.current) scrubAtClientX(event.clientX);
            }}
            className="relative h-[76px] w-full cursor-ew-resize touch-none select-none overflow-visible"
          >
            <AnimatePresence>
              {scrubbing ? (
                <motion.div
                  data-slot="activity-scrub-readout"
                  initial={reduced ? false : { opacity: 0, y: 4, scale: 0.94 }}
                  animate={{ opacity: 1, y: 0, scale: 1 }}
                  exit={
                    reduced
                      ? { opacity: 0, transition: { duration: 0 } }
                      : { opacity: 0, scale: 0.94, transition: { duration: DA_DURATIONS.fast } }
                  }
                  transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
                  style={{ left: `${(marker.x / svgWidth) * 100}%` }}
                  className="da-glass-chrome da-tabular pointer-events-none absolute -top-7 z-10 -translate-x-1/2 whitespace-nowrap rounded-full px-2.5 py-0.5 text-[11.5px] font-medium text-da-ink"
                >
                  {selectedLabel} · <RollingNumber value={selectedTotalScore} suffix=" 次" locales="zh-CN" />
                </motion.div>
              ) : null}
            </AnimatePresence>
            <svg viewBox={`0 0 ${svgWidth} ${svgHeight}`} className="block h-full w-full overflow-visible">
              <defs>
                <linearGradient id={gradientId} x1="0" y1="0" x2="0" y2="1">
                  <stop offset="0%" stopColor="var(--da-action)" stopOpacity="0.42" />
                  <stop offset="100%" stopColor="var(--da-action)" stopOpacity="0.04" />
                </linearGradient>
                <radialGradient id={`${gradientId}-glow`} cx="50%" cy="50%" r="50%">
                  <stop offset="0%" stopColor="var(--da-action)" stopOpacity="0.78" />
                  <stop offset="100%" stopColor="var(--da-action)" stopOpacity="0" />
                </radialGradient>
              </defs>
              <line x1="0" y1="66" x2={svgWidth} y2="66" stroke="var(--da-hairline)" strokeWidth="1" />
              {areaPath && (
                <motion.path
                  key={`area:${drawKey}`}
                  data-slot="activity-area-path"
                  d={areaPath}
                  fill={`url(#${gradientId})`}
                  initial={reduced ? false : { pathLength: 0, opacity: 0 }}
                  animate={{ pathLength: 1, opacity: 1 }}
                  transition={
                    reduced
                      ? { duration: 0 }
                      : {
                          pathLength: DA_SPRINGS.fluid,
                          opacity: { duration: DA_DURATIONS.overlay, ease: 'easeOut' },
                        }
                  }
                />
              )}
              {travelledPath && (
                <motion.path
                  key={`line:${drawKey}`}
                  data-slot="activity-travelled-path"
                  d={travelledPath}
                  fill="none"
                  stroke="var(--da-accent-fg)"
                  strokeWidth="2.5"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                  initial={reduced ? false : { pathLength: 0, opacity: 0.4 }}
                  animate={{ pathLength: 1, opacity: 1 }}
                  transition={
                    reduced
                      ? { duration: 0 }
                      : {
                          pathLength: DA_SPRINGS.fluid,
                          opacity: { duration: DA_DURATIONS.overlay, ease: 'easeOut' },
                        }
                  }
                />
              )}
              {futurePath && (
                <motion.path
                  d={futurePath}
                  fill="none"
                  stroke="var(--da-ink-3)"
                  strokeWidth="2"
                  strokeDasharray="0.1 6"
                  strokeLinecap="round"
                  initial={reduced ? false : { opacity: 0 }}
                  animate={{ opacity: 1 }}
                  transition={reduced ? { duration: 0 } : { duration: DA_DURATIONS.overlay, ease: 'easeOut' }}
                />
              )}
              <motion.g
                data-slot="activity-now-marker"
                initial={false}
                animate={{ x: marker.x, y: marker.y }}
                transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
              >
                <circle cx={0} cy={0} r={24} fill={`url(#${gradientId}-glow)`} opacity="0.9" />
                <circle cx={0} cy={0} r={9} fill="#ffffff" stroke="var(--da-hairline)" strokeWidth="0.75" />
                <circle cx={0} cy={0} r={5.5} fill="var(--da-accent-fg)" />
              </motion.g>
            </svg>
          </div>

          <div
            className="grid grid-cols-[repeat(var(--activity-days),minmax(0,1fr))] gap-1 lg:gap-1.5"
            style={{ '--activity-days': shownDays } as CSSProperties}
          >
            {dates.map((date, index) => {
              const day = dayCounts(activityByDate.get(date));
              const writingFill =
                isActivityCount(day.editedPages) && isActivityCount(day.newCaptures)
                  ? fill.writing[Math.min(4, day.editedPages + day.newCaptures)]
                  : undefined;
              const agentFill = isActivityCount(day.activeConversations)
                ? fill.agent[Math.min(4, day.activeConversations)]
                : undefined;
              const active = date === selectedDate;
              const dateText = [activityDateLabel(date, true), describeDay(day)].filter(Boolean).join('，');
              const markDate =
                !wide || shownDays < 10 || index === shownDays - 1 || (index % 7 === 0 && index <= shownDays - 4);
              const cellClass = 'w-full rounded-[4px] transition-[background-color,transform] duration-(--da-dur-fast)';
              return (
                <button
                  type="button"
                  key={date}
                  ref={active ? selectedButton : undefined}
                  aria-label={dateText}
                  title={dateText}
                  aria-pressed={active}
                  tabIndex={active ? 0 : -1}
                  className="group/heatmap grid min-w-0 cursor-pointer appearance-none grid-cols-[minmax(0,1fr)] items-center gap-1 rounded-da-track border-0 bg-transparent p-0 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-da-accent"
                  onClick={() => setSelectedDay(start + index)}
                  onKeyDown={onCalendarKey}
                >
                  <span
                    aria-hidden="true"
                    className={cn(
                      cellClass,
                      'h-3.5',
                      writingFill,
                      active && 'ring-2 ring-da-accent-fg ring-offset-1 ring-offset-da-canvas',
                    )}
                  />
                  <span aria-hidden="true" className={cn(cellClass, 'h-1.5', agentFill, active && 'opacity-100')} />
                  <span
                    aria-hidden="true"
                    className={cn(
                      'da-tabular h-4 text-[11px] leading-4 text-da-ink-2',
                      active && 'font-bold text-da-ink',
                      wide && shownDays >= 10 && (index === shownDays - 1 ? 'justify-self-end' : 'justify-self-start'),
                    )}
                  >
                    {markDate ? (wide ? date.slice(5).replace('-', '.') : Number(date.slice(8))) : null}
                  </span>
                </button>
              );
            })}
          </div>
        </div>
      </div>
      {detailOpen && (
        <WorkspaceActivityDay
          key={selectedDate}
          date={selectedDate}
          dateLabel={selectedLabel}
          timeZone={timeZone}
          accountId={accountId}
        />
      )}
    </Dialog>
  );
}

import { cn } from '@dontsapp/ui/kit/cn';
import { Popover, PopoverContent, PopoverTrigger } from '@dontsapp/ui/kit/popover';
import { RollingNumber } from '@dontsapp/ui/kit/rolling-number';
import { Sparkles } from 'lucide-react';
import * as React from 'react';
import { formatCompactTokenCount as formatTokenCount } from '../../../ui/format-utils';

export { formatCompactTokenCount as formatTokenCount } from '../../../ui/format-utils';

export interface ContextMeterSlice {
  key: keyof typeof colors;
  label: string;
  tokens: number;
  detail?: string | undefined;
}

export function contextMeterColor(pct: number): string {
  if (pct > 0.9) return 'var(--destructive)';
  if (pct > 0.7) return 'var(--warning)';
  return 'var(--da-amber)';
}

export function ContextMeterRing({
  pct,
  color = contextMeterColor(pct),
  compacting = false,
  className,
}: {
  pct: number;
  color?: string | undefined;
  compacting?: boolean | undefined;
  className?: string | undefined;
}) {
  const clamped = Math.min(1, Math.max(0, Number.isFinite(pct) ? pct : 0));
  const effectivePct = compacting ? Math.max(0.28, Math.min(0.75, clamped)) : clamped;
  const r = 7;
  const c = 2 * Math.PI * r;
  return (
    <svg
      width="18"
      height="18"
      viewBox="0 0 18 18"
      data-compacting={compacting ? 'true' : undefined}
      className={cn(
        '-rotate-90 shrink-0',
        compacting && 'motion-safe:animate-spin motion-reduce:animate-none',
        className,
      )}
      style={compacting ? { animationDuration: '1.6s' } : undefined}
      aria-hidden="true"
    >
      <circle cx="9" cy="9" r={r} fill="none" stroke="currentColor" strokeOpacity="0.16" strokeWidth="2" />
      <circle
        data-part="ring-progress"
        cx="9"
        cy="9"
        r={r}
        fill="none"
        stroke={color}
        strokeWidth="2"
        strokeLinecap="round"
        strokeDasharray={c}
        strokeDashoffset={c * (1 - effectivePct)}
        className="transition-[stroke-dashoffset,stroke] duration-(--da-spring-fluid-dur) ease-(--da-spring-fluid) motion-reduce:transition-none"
      />
    </svg>
  );
}

export interface ContextMeterProps {
  used: number;
  max: number;
  breakdown?: readonly ContextMeterSlice[] | undefined;
  compacting?: boolean | undefined;
  autoCompacting?: boolean | undefined;
  open?: boolean | undefined;
  onOpenChange?: ((open: boolean) => void) | undefined;
  headerBadge?: React.ReactNode | undefined;
  summaryText?: string | undefined;
  subtitle?: React.ReactNode | undefined;
  notice?: React.ReactNode | undefined;
  footer?: React.ReactNode | undefined;
  ariaLabel?: string | undefined;
  triggerTitle?: string | undefined;
  compact?: boolean | undefined;
  hidePercentOnNarrow?: boolean | undefined;
  className?: string | undefined;
  contentClassName?: string | undefined;
  contentProps?: Omit<React.ComponentProps<typeof PopoverContent>, 'children' | 'className'> | undefined;
}

// 按来源映射颜色，压缩摘要和工作集出现或消失时，历史仍是同一色。
const colors = {
  systemAndTools: 'var(--da-amber)',
  compactionSummary: 'var(--da-code-keyword)',
  history: 'var(--da-success)',
  workingSet: 'var(--da-code-function)',
  currentTask: 'var(--da-ink-2)',
};

export function ContextMeter({
  used,
  max,
  breakdown,
  compacting = false,
  autoCompacting = false,
  open,
  onOpenChange,
  headerBadge,
  summaryText,
  subtitle,
  notice,
  footer,
  ariaLabel,
  triggerTitle,
  compact = false,
  hidePercentOnNarrow = false,
  className,
  contentClassName,
  contentProps,
}: ContextMeterProps) {
  const [highlight, setHighlight] = React.useState<string | null>(null);
  const safeMax = Number.isFinite(max) && max > 0 ? max : 0;
  const safeUsed = Number.isFinite(used) && used > 0 ? used : 0;
  const pct = safeMax > 0 ? Math.min(1, Math.max(0, safeUsed / safeMax)) : 0;
  const pctRounded = Math.round(pct * 100);
  const isCompacting = Boolean(compacting || autoCompacting);
  const compactingLabel = autoCompacting ? '正在自动压缩上下文…' : compacting ? '正在压缩上下文…' : undefined;
  const color = contextMeterColor(pct);
  const ringColor = isCompacting ? 'var(--signal)' : color;
  const tone = pct > 0.9 ? 'danger' : pct > 0.7 ? 'warning' : 'normal';
  const resolvedAriaLabel =
    ariaLabel ?? (compactingLabel ? `${compactingLabel}（当前占用 ${pctRounded}%）` : `上下文占用 ${pctRounded}%`);
  const resolvedSummary =
    summaryText ?? (safeMax > 0 ? `${formatTokenCount(safeUsed)} / ${formatTokenCount(safeMax)}` : '统计中…');

  const trigger = (
    <button
      type="button"
      data-slot="context-meter"
      data-tone={tone}
      data-compacting={isCompacting ? (autoCompacting ? 'auto' : 'manual') : undefined}
      aria-label={resolvedAriaLabel}
      aria-expanded={open}
      title={triggerTitle ?? compactingLabel ?? resolvedAriaLabel}
      className={cn(
        "relative inline-flex shrink-0 cursor-pointer items-center rounded-full border-0 bg-transparent text-xs text-muted-foreground outline-none transition-colors duration-(--da-dur-fast) ease-out hover:bg-muted/70 hover:text-foreground focus-visible:ring-3 focus-visible:ring-ring/50 pointer-coarse:after:absolute pointer-coarse:after:-inset-1.5 pointer-coarse:after:content-['']",
        isCompacting && 'text-da-amber hover:text-da-amber',
        compact ? 'h-7 gap-1 px-1.5' : 'h-8 gap-1.5 px-2.5',
        className,
      )}
    >
      <ContextMeterRing pct={pct} color={ringColor} compacting={isCompacting} />
      <span
        className={cn(
          'font-mono text-xs tabular-nums',
          hidePercentOnNarrow ? '@max-[380px]:hidden' : '@max-[350px]:hidden',
        )}
      >
        <RollingNumber value={pctRounded} suffix="%" />
      </span>
    </button>
  );

  const panelBody = (
    <div className="grid gap-3 text-left text-xs">
      <div className="grid gap-1.5">
        <div className="flex items-center justify-between gap-2">
          <div className="flex items-center gap-1.5">
            <span className="font-semibold text-foreground">上下文窗口</span>
            {headerBadge}
          </div>
          <span className="font-mono text-xs tabular-nums text-muted-foreground">{resolvedSummary}</span>
        </div>
        <div
          data-slot="context-meter-bar"
          className="flex h-2 w-full overflow-hidden rounded-full bg-muted"
          aria-hidden="true"
        >
          {breakdown?.length ? (
            breakdown.map(part => (
              <span
                key={part.key}
                data-part={part.key}
                className="motion-safe:transition-[width,opacity] motion-safe:duration-(--da-spring-fluid-dur) motion-safe:ease-(--da-spring-fluid)"
                style={{
                  width: safeMax ? `${(Math.max(0, part.tokens) / Math.max(safeUsed, safeMax)) * 100}%` : '0%',
                  backgroundColor: colors[part.key],
                  opacity: highlight && highlight !== part.key ? 0.25 : 1,
                }}
              />
            ))
          ) : (
            <span
              data-part="bar-fill"
              className="motion-safe:transition-[width,background-color] motion-safe:duration-(--da-spring-fluid-dur) motion-safe:ease-(--da-spring-fluid)"
              style={{ width: `${pctRounded}%`, backgroundColor: ringColor }}
            />
          )}
        </div>
        {subtitle && <p className="m-0 text-left text-[11px] leading-4 text-muted-foreground">{subtitle}</p>}
      </div>

      {compactingLabel && !footer && (
        <div
          role="status"
          data-slot="context-meter-compacting-status"
          className="flex items-center gap-1.5 text-left text-[11.5px] text-da-amber"
        >
          <Sparkles
            aria-hidden="true"
            className="size-3 shrink-0 motion-safe:animate-pulse motion-reduce:animate-none"
          />
          <span>{compactingLabel}</span>
        </div>
      )}

      {breakdown && breakdown.length > 0 && (
        <dl
          data-slot="context-meter-breakdown"
          className="m-0 grid grid-cols-1 text-left text-xs"
          onPointerLeave={() => setHighlight(null)}
        >
          {breakdown.map(slice => (
            <div
              key={slice.key}
              onPointerEnter={() => setHighlight(slice.key)}
              className="flex items-center justify-between gap-3 rounded-da-ribbon px-1 py-1 hover:bg-muted"
            >
              <dt className="min-w-0 truncate text-left text-muted-foreground">
                <span
                  aria-hidden
                  className="mr-2 inline-block size-2 rounded-full"
                  style={{ backgroundColor: colors[slice.key] }}
                />
                {slice.label}
                {slice.detail ? <span className="ms-1 text-[11px] opacity-80">{slice.detail}</span> : null}
              </dt>
              <dd className="m-0 shrink-0 text-right font-mono tabular-nums text-foreground">
                {formatTokenCount(slice.tokens)}
              </dd>
            </div>
          ))}
        </dl>
      )}

      {notice}
      {footer}
    </div>
  );

  return (
    <Popover
      {...(open !== undefined ? { open } : {})}
      onOpenChange={next => {
        if (!next) setHighlight(null);
        onOpenChange?.(next);
      }}
    >
      <PopoverTrigger asChild>{trigger}</PopoverTrigger>
      <PopoverContent
        align="end"
        className={cn(
          'designme-agent bg-da-glass-solid rounded-da-tile w-[312px] max-w-[calc(100vw-1.5rem)] p-3.5 text-left text-xs',
          contentClassName,
        )}
        {...contentProps}
      >
        {panelBody}
      </PopoverContent>
    </Popover>
  );
}

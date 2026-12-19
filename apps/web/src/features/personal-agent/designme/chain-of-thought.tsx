import { cn } from '@dontsapp/ui/kit/cn';
import { Check, ChevronDown, CircleAlert, CircleCheck, Clock3, History, LoaderCircle, Minus } from 'lucide-react';
import type { ComponentProps, ReactNode } from 'react';
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from './collapsible';
import { TextShimmer, ThinkingMark } from './text-shimmer';

type ThinkingProps = Omit<ComponentProps<typeof Collapsible>, 'title'> & {
  title: ReactNode;
  active?: boolean;
  completed?: boolean;
  meta?: ReactNode;
  progress?: number | undefined;
  progressTone?: 'amber' | 'danger' | 'muted';
  actions?: ReactNode;
};

export function ChainOfThought({
  className,
  title,
  active,
  completed,
  meta,
  progress,
  progressTone,
  actions,
  children,
  ...props
}: ThinkingProps) {
  const ratio = progress != null && Number.isFinite(progress) ? Math.min(1, Math.max(0, progress)) : null;
  const rail = ratio != null && (
    <span
      aria-hidden
      data-part="progress-rail"
      className="ms-7 block h-[2px] overflow-hidden rounded-full bg-da-hairline/60"
    >
      <span
        data-part="progress-fill"
        style={{ transform: `scaleX(${ratio})` }}
        className={cn(
          'block h-full origin-left rounded-full motion-safe:transition-transform motion-safe:duration-(--da-spring-fluid-dur) motion-safe:ease-(--da-spring-fluid)',
          progressTone === 'danger'
            ? 'bg-da-danger'
            : progressTone === 'muted'
              ? 'bg-da-ink-3'
              : completed
                ? 'bg-da-success'
                : 'bg-da-accent-fg',
        )}
      />
    </span>
  );
  return (
    <Collapsible
      data-slot="chain-of-thought"
      data-dm="thinking"
      className={cn('grid min-w-0 grid-cols-1 text-sm [overflow-anchor:none]', className)}
      {...props}
    >
      <div className="flex min-w-0 items-center gap-2">
        <CollapsibleTrigger
          data-slot="chain-of-thought-trigger"
          data-reveal-first-step=""
          className="group/think flex min-h-8 min-w-0 flex-1 cursor-pointer items-center gap-2.5 rounded-[10px] py-1.5 pe-2 text-left text-da-ink outline-none focus-visible:ring-2 focus-visible:ring-da-ring pointer-coarse:min-h-11"
        >
          {active ? (
            <ThinkingMark />
          ) : completed ? (
            <CircleCheck aria-hidden className="size-[18px] shrink-0 text-da-success" />
          ) : (
            <History aria-hidden className="size-[18px] shrink-0 text-da-ink-2" />
          )}
          {active ? (
            <TextShimmer role="status" className="min-w-0 flex-1 truncate">
              {title}
            </TextShimmer>
          ) : (
            <span className="min-w-0 flex-1 truncate">{title}</span>
          )}
          {meta && (
            <span aria-hidden className="shrink-0 text-[13px] text-da-ink-2 tabular-nums">
              {meta}
            </span>
          )}
          <ChevronDown
            aria-hidden
            className="size-3.5 shrink-0 rounded-full text-da-ink-2 group-hover/think:bg-da-hover group-hover/think:ring-[6px] group-hover/think:ring-da-hover group-aria-expanded/think:rotate-180 motion-safe:transition-[rotate,box-shadow,background-color] motion-safe:duration-(--da-spring-snappy-dur) motion-safe:ease-(--da-spring-snappy)"
          />
        </CollapsibleTrigger>
        {actions && <div className="flex shrink-0 items-center gap-1">{actions}</div>}
      </div>
      {active && rail}
      <CollapsibleContent className="min-w-0">
        {!active && rail}
        <div className="min-w-0 pt-1.5">{children}</div>
      </CollapsibleContent>
    </Collapsible>
  );
}

const marks = {
  complete: { icon: Check, label: '（完成）', tone: 'bg-da-success/10 text-da-success' },
  active: {
    icon: LoaderCircle,
    label: '（进行中）',
    tone: 'bg-da-accent-soft text-da-accent-fg ring-4 ring-da-accent-soft/50',
  },
  pending: { icon: Clock3, label: '（等待）', tone: 'bg-da-warning/10 text-da-warning' },
  recorded: { icon: Minus, label: '', tone: 'bg-da-well text-da-ink-2' },
  error: { icon: CircleAlert, label: '（失败）', tone: 'bg-da-danger-tint text-da-danger' },
};

type StepProps = ComponentProps<'li'> & { status?: keyof typeof marks; label?: ReactNode; icon?: ReactNode };

export function ChainOfThoughtStep({ status = 'complete', label, icon, className, children, ...props }: StepProps) {
  const { icon: Mark, tone, label: statusLabel } = marks[status];
  return (
    <li
      data-slot="chain-of-thought-step"
      data-status={status}
      className={cn(
        'group/step relative grid min-w-0 grid-cols-[18px_minmax(0,1fr)] gap-2.5 py-1.5 last:pb-0',
        className,
      )}
      {...props}
    >
      <span
        aria-hidden
        className="absolute top-8 -bottom-1.5 left-[8.25px] w-[1.5px] rounded-full bg-da-hairline group-last/step:hidden"
      >
        <span
          data-part="fill"
          className={cn(
            'block h-full origin-top rounded-full bg-da-success/55 motion-safe:transition-transform motion-safe:duration-(--da-spring-fluid-dur) motion-safe:ease-(--da-spring-fluid)',
            status !== 'complete' && 'scale-y-0',
          )}
        />
      </span>
      <span
        aria-hidden
        data-part="marker"
        className={cn(
          'mt-[5px] grid size-[18px] place-items-center rounded-full transition-colors [&_svg]:size-3',
          tone,
        )}
      >
        {icon ?? <Mark className={status === 'active' ? 'motion-safe:animate-spin' : undefined} strokeWidth={2.5} />}
      </span>
      <div data-part="detail" className="grid min-w-0 grid-cols-1 gap-1.5 text-sm text-da-ink-2">
        {label != null && (
          <span className="min-w-0 [overflow-wrap:anywhere]">
            {status === 'active' ? <TextShimmer>{label}</TextShimmer> : label}
            {statusLabel && <span className="sr-only">{statusLabel}</span>}
          </span>
        )}
        {children}
      </div>
    </li>
  );
}

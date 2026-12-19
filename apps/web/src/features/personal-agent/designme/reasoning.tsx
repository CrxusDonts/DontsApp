import { cn } from '@dontsapp/ui/kit/cn';
import { ChevronDown, Lightbulb, ListChecks } from 'lucide-react';
import { type ComponentProps, useState } from 'react';
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from './collapsible';
import { TextShimmer, ThinkingMark } from './text-shimmer';

type ReasoningProps = ComponentProps<typeof Collapsible> & {
  streaming?: boolean;
  duration?: number;
  label?: string;
  view?: 'notes' | 'plan';
};

export function Reasoning({
  view = 'notes',
  streaming = false,
  duration,
  label,
  className,
  children,
  open,
  defaultOpen,
  onOpenChange,
  ...props
}: ReasoningProps) {
  const plan = view === 'plan';
  const [choice, setChoice] = useState(defaultOpen);
  return (
    <Collapsible
      data-slot={plan ? 'plan' : 'reasoning'}
      data-dm="reasoning-trail"
      open={open ?? choice ?? streaming}
      onOpenChange={next => {
        setChoice(next);
        onOpenChange?.(next);
      }}
      className={cn('grid min-w-0 grid-cols-1 text-[13.5px]', className)}
      {...props}
    >
      <CollapsibleTrigger
        data-slot={plan ? 'plan-trigger' : 'reasoning-trigger'}
        className="group/notes flex pointer-coarse:min-h-11 w-full min-w-0 cursor-pointer items-center gap-2.5 rounded-da-ribbon px-2 py-2 text-left text-da-ink-2 transition-colors hover:bg-da-hover focus-visible:ring-2 focus-visible:ring-da-ring"
      >
        {plan ? (
          <ListChecks aria-hidden className="size-4 shrink-0" />
        ) : streaming ? (
          <ThinkingMark />
        ) : (
          <Lightbulb aria-hidden className="size-4 shrink-0" />
        )}
        {streaming ? (
          <TextShimmer role="status" className="min-w-0 flex-1 truncate">
            {label ?? '正在思考…'}
          </TextShimmer>
        ) : (
          <span className="min-w-0 flex-1 truncate">{label ?? '思考过程'}</span>
        )}
        {duration != null && <span className="shrink-0 text-xs tabular-nums">{duration} 秒</span>}
        <ChevronDown
          aria-hidden
          className="size-3.5 shrink-0 -rotate-90 group-aria-expanded/notes:rotate-0 motion-safe:transition-transform motion-safe:duration-(--da-spring-snappy-dur) motion-safe:ease-(--da-spring-snappy)"
        />
      </CollapsibleTrigger>
      <CollapsibleContent role={plan ? 'region' : undefined} aria-label={plan ? label : undefined} className="min-w-0">
        <div className="ms-4 max-h-60 min-w-0 overflow-y-auto border-s border-da-hairline ps-4 py-1.5 leading-relaxed whitespace-pre-wrap text-da-ink-2 [overflow-wrap:anywhere]">
          {children}
        </div>
      </CollapsibleContent>
    </Collapsible>
  );
}

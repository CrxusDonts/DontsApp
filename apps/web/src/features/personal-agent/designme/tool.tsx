import { cn } from '@dontsapp/ui/kit/cn';
import { Ban, Check, ChevronDown, CircleAlert, LoaderCircle } from 'lucide-react';
import { type ComponentProps, useState } from 'react';
import { formatRawJson, formatStepDurationMs } from '../../../ui/format-utils';
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from './collapsible';
import { TextShimmer } from './text-shimmer';

function Payload({ title, value, failed }: { title: string; value: string; failed?: boolean }) {
  return (
    <section className="grid min-w-0 grid-cols-1 gap-1.5">
      <h4 className={cn('dm-label m-0', failed && 'text-da-danger')}>{title}</h4>
      <pre
        className={cn(
          'm-0 max-h-48 min-w-0 overflow-auto rounded-da-ribbon bg-da-surface p-3 font-mono text-xs leading-[1.8] whitespace-pre-wrap text-da-ink [overflow-wrap:anywhere]',
          failed && 'bg-da-danger-tint text-da-danger',
        )}
      >
        {value}
      </pre>
    </section>
  );
}

export function RawPayloadSections({
  input,
  output,
  failed,
}: {
  input: string | undefined;
  output: string | undefined;
  failed: boolean;
}) {
  if (input === undefined && output === undefined) return null;
  return (
    <div data-slot="execution-raw-detail" className="grid min-w-0 grid-cols-1 gap-2.5">
      {input !== undefined && <Payload title="参数" value={input} />}
      {output !== undefined && <Payload title={failed ? '错误' : '结果'} value={output} failed={failed} />}
    </div>
  );
}

const marks = {
  running: { Icon: LoaderCircle, label: '执行中', tone: 'text-da-accent-fg bg-da-accent-soft' },
  success: { Icon: Check, label: '已返回', tone: 'text-da-success bg-da-success-tint' },
  error: { Icon: CircleAlert, label: '失败', tone: 'text-da-danger bg-da-danger-tint' },
  cancelled: { Icon: Ban, label: '已取消', tone: 'text-da-ink-2 bg-da-well' },
};

export type ToolStatus = keyof typeof marks;
type ToolProps = ComponentProps<typeof Collapsible> & {
  name: string;
  description?: string | undefined;
  status: ToolStatus;
  input?: unknown;
  output?: unknown;
  duration?: number | undefined;
};

export function Tool({
  name,
  description,
  status,
  input,
  output,
  duration,
  children,
  className,
  defaultOpen,
  ...props
}: ToolProps) {
  const { Icon, label, tone } = marks[status];
  const failed = status === 'error';
  const running = status === 'running';
  const [choice, setChoice] = useState<{ failed: boolean; open: boolean }>();
  const open = choice?.failed === failed ? choice.open : (defaultOpen ?? failed);
  return (
    <Collapsible
      data-slot="tool"
      data-status={status}
      open={open}
      onOpenChange={next => setChoice({ failed, open: next })}
      className={cn('min-w-0 max-w-full overflow-hidden rounded-da-tile text-[13.5px] text-da-ink', className)}
      {...props}
    >
      <CollapsibleTrigger
        data-slot="tool-trigger"
        aria-label={name}
        aria-description={description ? `${label} · ${description}` : label}
        title={name}
        className="group/tool flex min-h-9 pointer-coarse:min-h-11 w-full min-w-0 cursor-pointer items-center gap-2.5 rounded-da-ribbon px-2 py-1.5 text-left transition-colors hover:bg-da-hover focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-da-ring"
      >
        <span aria-hidden className={cn('grid size-[18px] shrink-0 place-items-center rounded-full', tone)}>
          <Icon className={cn('size-3', running && 'motion-safe:animate-spin')} />
        </span>
        {running ? (
          <TextShimmer className="min-w-0 flex-1 truncate">{name}</TextShimmer>
        ) : (
          <span className="min-w-0 flex-1 truncate">{name}</span>
        )}
        {duration != null && !running && (
          <span className="text-xs text-da-ink-2 tabular-nums">{formatStepDurationMs(duration * 1000)}</span>
        )}
        <ChevronDown
          aria-hidden
          className="size-3.5 shrink-0 text-da-ink-2 group-aria-expanded/tool:rotate-180 motion-safe:transition-transform motion-safe:duration-(--da-spring-snappy-dur) motion-safe:ease-(--da-spring-snappy)"
        />
      </CollapsibleTrigger>
      <CollapsibleContent className="min-w-0">
        <div className="dm-inset grid min-w-0 grid-cols-1 gap-2.5 p-3">
          <RawPayloadSections
            failed={failed}
            input={input !== undefined ? formatRawJson(input) : undefined}
            output={output !== undefined ? formatRawJson(output) : undefined}
          />
          {children}
        </div>
      </CollapsibleContent>
    </Collapsible>
  );
}

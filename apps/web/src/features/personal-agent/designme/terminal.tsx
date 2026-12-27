import { cn } from '@dontsapp/ui/kit/cn';
import { Check, ChevronDown, CircleAlert, Clock, Copy, LoaderCircle, Terminal } from 'lucide-react';
import { type ComponentProps, useLayoutEffect, useRef, useState } from 'react';
import { useCopyState } from '../../../ui/copy-text';
import { formatStepDurationMs } from '../../../ui/format-utils';
import { TextShimmer } from './text-shimmer';

export interface TerminalCommand {
  id: string;
  command: string;
  status: 'running' | 'success' | 'failed' | 'unknown';
  label: string;
  stdout: string;
  stderr: string;
  durationMs?: number | null | undefined;
  truncated?: boolean | undefined;
}

const marks = {
  running: { Icon: LoaderCircle, tone: 'text-da-accent-fg' },
  success: { Icon: Check, tone: 'text-da-success' },
  failed: { Icon: CircleAlert, tone: 'text-da-danger' },
  unknown: { Icon: Clock, tone: 'text-da-warning' },
};

function OutputLines({ text, stderr }: { text: string; stderr?: boolean }) {
  const [open, setOpen] = useState(false);
  const lines = text.replace(/\n$/, '').split('\n');
  const hidden = lines.length > 5 ? lines.length - 4 : 0;
  return (
    <div className="min-w-0 ps-6">
      {stderr && <span className="block text-xs font-medium text-da-danger">标准错误</span>}
      {hidden > 0 && (
        <button
          type="button"
          aria-expanded={open}
          onClick={() => setOpen(!open)}
          className="inline-flex min-h-7 cursor-pointer items-center gap-1 rounded-da-ribbon px-2 text-xs text-da-ink-2 hover:bg-da-hover focus-visible:ring-2 focus-visible:ring-da-ring"
        >
          <ChevronDown
            aria-hidden
            className={cn(
              'size-3.5 motion-safe:transition-transform motion-safe:duration-(--da-spring-snappy-dur) motion-safe:ease-(--da-spring-snappy)',
              open && 'rotate-180',
            )}
          />
          {open ? '收起较早输出' : `显示前 ${hidden} 行`}
        </button>
      )}
      <code
        className={cn(
          'block min-w-0 font-mono text-xs leading-[1.8] whitespace-pre-wrap [overflow-wrap:anywhere]',
          stderr ? 'text-da-danger' : 'text-da-ink-2',
        )}
      >
        {(open ? lines : lines.slice(hidden)).map((line, index) => (
          <span key={index} data-line className="block">
            {line || ' '}
          </span>
        ))}
      </code>
    </div>
  );
}

type StreamProps = ComponentProps<'div'> & { commands: TerminalCommand[] };

export function TerminalStream({ commands, className, ...props }: StreamProps) {
  const log = useRef<HTMLDivElement>(null);
  const pinned = useRef(true);
  const { state, copy } = useCopyState();
  const running = commands.some(entry => entry.status === 'running');

  useLayoutEffect(() => {
    const node = log.current;
    if (!node || !pinned.current) return;
    node.scrollTop = node.scrollHeight;
  }, [commands]);

  function copyAll() {
    const text = commands
      .flatMap(entry => [
        ...(entry.command ? [`$ ${entry.command}`] : []),
        ...(entry.stdout ? [entry.stdout] : []),
        ...(entry.stderr ? [entry.stderr] : []),
      ])
      .join('\n');
    void copy(text);
  }

  return (
    <div
      data-slot="terminal"
      data-dm="terminal-stream"
      className={cn('dm-panel flex max-h-[420px] min-w-0 max-w-full flex-col overflow-hidden', className)}
      {...props}
    >
      <div className="flex shrink-0 items-center gap-2 border-b border-da-hairline px-4 py-3 text-[12.5px] text-da-ink-2">
        <Terminal aria-hidden className="size-4 shrink-0" />
        <span className="truncate">命令与运行日志</span>
        {running && (
          <TextShimmer role="status" className="shrink-0">
            执行中
          </TextShimmer>
        )}
        <button
          type="button"
          aria-label={state === 'copied' ? '已复制' : '复制终端输出'}
          onClick={copyAll}
          className="ms-auto grid size-[30px] shrink-0 cursor-pointer place-items-center rounded-full transition-colors hover:bg-da-hover focus-visible:ring-2 focus-visible:ring-da-ring"
        >
          {state === 'copied' ? <Check className="size-4 text-da-success" /> : <Copy className="size-4" />}
        </button>
      </div>
      {state === 'error' && (
        <span role="alert" className="px-4 pt-2 text-xs text-da-danger">
          复制失败，请重试。
        </span>
      )}
      <div
        ref={log}
        role="log"
        aria-label="终端输出"
        aria-live={running ? 'polite' : 'off'}
        tabIndex={0}
        className="min-h-0 min-w-0 space-y-4 overflow-y-auto px-4 py-3 focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-da-ring"
        onScroll={event => {
          const node = event.currentTarget;
          pinned.current = node.scrollTop + node.clientHeight >= node.scrollHeight - 24;
        }}
      >
        {commands.map(entry => {
          const { Icon, tone } = marks[entry.status];
          const duration = formatStepDurationMs(entry.durationMs);
          return (
            <div key={entry.id} className="min-w-0 space-y-1" data-status={entry.status}>
              <div className="flex min-w-0 flex-wrap items-baseline gap-x-2 gap-y-1">
                <code className="min-w-0 flex-1 ps-6 font-mono text-xs leading-[1.8] font-medium -indent-6 whitespace-pre-wrap text-da-ink [overflow-wrap:anywhere]">
                  {entry.command ? `$ ${entry.command}` : '（命令摘要未记录）'}
                </code>
                <span className={cn('inline-flex shrink-0 items-center gap-1 text-xs tabular-nums', tone)}>
                  <Icon
                    aria-hidden
                    className={cn('size-3.5', entry.status === 'running' && 'motion-safe:animate-spin')}
                  />
                  {entry.label}
                </span>
                {duration && <span className="text-xs text-da-fg-muted tabular-nums">{duration}</span>}
              </div>
              {entry.stdout && <OutputLines text={entry.stdout} />}
              {entry.stderr && <OutputLines text={entry.stderr} stderr />}
              {!entry.stdout && !entry.stderr && (
                <p className="m-0 ps-6 text-xs text-da-fg-muted">
                  {entry.status === 'running' ? '等待命令输出…' : '未记录输出。'}
                </p>
              )}
              {entry.truncated && <p className="m-0 ps-6 text-xs text-da-warning">输出较长，仅保留截断日志。</p>}
            </div>
          );
        })}
      </div>
    </div>
  );
}

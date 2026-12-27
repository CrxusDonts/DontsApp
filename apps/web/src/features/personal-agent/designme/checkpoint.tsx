import { cn } from '@dontsapp/ui/kit/cn';
import { BookmarkIcon, ChevronDownIcon, EyeIcon, RotateCcwIcon } from 'lucide-react';
import type { Ref } from 'react';

type CheckpointProps = {
  label: string;
  time?: string | undefined;
  inspectRef: Ref<HTMLButtonElement>;
  onInspect: () => void;
} & (
  | { variant: 'group'; expanded: boolean; detailsId: string; onToggle: () => void }
  | {
      variant: 'single' | 'revision';
      title?: string;
      earlier?: boolean;
      onRestore: () => void;
      restoring: boolean;
      restored: boolean;
      error: string | null;
    }
);

const actionClass =
  'relative inline-flex h-6 shrink-0 cursor-pointer items-center gap-1 rounded-da-control border-0 bg-transparent px-2 font-medium text-da-ink outline-none transition-colors hover:bg-da-well focus-visible:ring-[3px] focus-visible:ring-da-ring disabled:cursor-not-allowed disabled:opacity-50 pointer-coarse:min-h-11';

export function Checkpoint(props: CheckpointProps) {
  const { label, time, inspectRef, onInspect } = props;
  const revision = props.variant === 'revision';
  const grouped = props.variant === 'group';
  return (
    <div
      data-slot={revision ? 'checkpoint-revision' : grouped ? 'checkpoint-group-header' : 'checkpoint'}
      role={revision ? undefined : 'group'}
      aria-label={revision ? undefined : '自动编辑记录'}
      className="@container/checkpoint w-full min-w-0 text-xs text-da-ink-2"
    >
      <div
        data-slot={revision ? undefined : grouped ? 'checkpoint-group-pill' : 'checkpoint-pill'}
        className={cn(
          'grid w-full min-w-0 grid-cols-1 items-center gap-x-3 gap-y-1 px-3 py-2 @min-[510px]/checkpoint:grid-cols-[minmax(0,1fr)_auto]',
          !revision && 'rounded-da-ribbon border-[0.5px] border-da-hairline bg-da-well/40',
        )}
      >
        <div className="flex min-w-0 items-center gap-2">
          {!revision && <BookmarkIcon aria-hidden className="size-3.5 shrink-0 text-da-accent-fg" />}
          <span
            title={revision ? (props.title ?? label) : label}
            className="min-w-0 font-medium leading-5 text-da-ink [overflow-wrap:anywhere] @max-[510px]/checkpoint:line-clamp-2 @min-[510px]/checkpoint:truncate"
          >
            {label}
          </span>
          {revision && props.earlier && (
            <span className="ml-auto shrink-0 rounded-da-ribbon bg-da-well px-2 py-0.5 text-[11px]">较早修订</span>
          )}
        </div>
        <div className="flex min-w-0 flex-wrap items-center gap-x-2">
          {time && <span className="da-tabular shrink-0 font-mono text-[11px]">{time}</span>}
          <div className="ml-auto flex flex-wrap items-center justify-end gap-0.5">
            <button
              type="button"
              ref={inspectRef}
              onClick={onInspect}
              className={cn(actionClass, 'text-da-ink-2 hover:text-da-ink')}
            >
              <EyeIcon aria-hidden className="size-3" />
              查看变更
            </button>
            {grouped ? (
              <button
                type="button"
                aria-expanded={props.expanded}
                aria-controls={props.detailsId}
                onClick={props.onToggle}
                className={actionClass}
              >
                {props.expanded ? '收起明细' : '展开明细'}
                <ChevronDownIcon
                  aria-hidden
                  className={cn(
                    'size-3 shrink-0 text-da-ink-2 motion-safe:transition-transform motion-safe:duration-(--da-spring-snappy-dur) motion-safe:ease-(--da-spring-snappy)',
                    props.expanded && 'rotate-180',
                  )}
                />
              </button>
            ) : (
              <button
                type="button"
                onClick={props.onRestore}
                disabled={props.restoring || props.restored}
                className={actionClass}
              >
                <RotateCcwIcon aria-hidden className={cn('size-3', props.restoring && 'motion-safe:animate-spin')} />
                {props.restored ? '已恢复改前' : props.restoring ? '恢复中…' : '恢复改前'}
              </button>
            )}
          </div>
        </div>
      </div>
      {!grouped && props.error && (
        <p
          role="alert"
          className={cn('m-0 text-xs text-da-danger [overflow-wrap:anywhere]', revision ? 'px-3 pb-2' : 'pt-1')}
        >
          {props.error}
        </p>
      )}
    </div>
  );
}

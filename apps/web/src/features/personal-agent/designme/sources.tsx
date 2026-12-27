import { cn } from '@dontsapp/ui/kit/cn';
import { ArrowUpRight, ChevronDown, FileText, Globe, Inbox, Plug, Search } from 'lucide-react';
import { useState } from 'react';
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from './collapsible';

const kinds = {
  document: { icon: FileText, label: '文章' },
  capture: { icon: Inbox, label: '收集箱' },
  web_page: { icon: Globe, label: '网页' },
  web_search: { icon: Search, label: '网络搜索' },
  mcp: { icon: Plug, label: '外部服务' },
  text: { icon: FileText, label: '文本' },
};

export type SourceKind = keyof typeof kinds;
type Source = { id: string; kind: SourceKind; title: string; detail?: string | undefined; label: string };

export function SourceTile({ kind, small }: { kind: SourceKind; small?: boolean }) {
  const { icon: Icon } = kinds[kind];
  return (
    <span
      aria-hidden
      data-part="tile"
      className={cn(
        'grid shrink-0 place-items-center bg-da-accent-soft text-da-accent-fg',
        small ? 'size-[18px] rounded-full' : 'size-[22px] rounded-[7px]',
      )}
    >
      <Icon className={small ? 'size-2.5' : 'size-3'} />
    </span>
  );
}

export function SourceStack({
  sources,
  onSelect,
  className,
}: {
  sources: Source[];
  onSelect: (id: string) => void;
  className?: string;
}) {
  const [choice, setChoice] = useState<SourceKind | null>(null);
  const available = [...new Set(sources.map(source => source.kind))];
  const filter = choice && available.includes(choice) ? choice : null;
  return (
    <Collapsible data-slot="sources" data-dm="source-stack" className={cn('grid min-w-0 grid-cols-1', className)}>
      <CollapsibleTrigger
        data-slot="sources-trigger"
        className="dm-chip group/sources inline-flex min-h-[30px] w-fit min-w-0 max-w-full cursor-pointer items-center gap-2 py-1 ps-1.5 pe-2.5 text-[12.5px] transition-colors hover:bg-da-hover focus-visible:ring-2 focus-visible:ring-da-ring pointer-coarse:min-h-10"
      >
        <span className="flex gap-0.5">
          {sources.slice(0, 3).map(source => (
            <SourceTile key={source.id} kind={source.kind} small />
          ))}
        </span>
        <span className="min-w-0 truncate">本回答引用了 {sources.length} 份来源</span>
        <ChevronDown
          aria-hidden
          className="size-3.5 shrink-0 group-aria-expanded/sources:rotate-180 motion-safe:transition-transform motion-safe:duration-(--da-spring-snappy-dur) motion-safe:ease-(--da-spring-snappy)"
        />
      </CollapsibleTrigger>
      <CollapsibleContent role="region" aria-label="来源" className="min-w-0">
        {available.length > 1 && (
          <div role="group" aria-label="按来源类型筛选" className="flex flex-wrap gap-2 px-1 pt-3 pb-1">
            {[null, ...available].map(kind => (
              <button
                type="button"
                key={kind ?? 'all'}
                aria-pressed={filter === kind}
                onClick={() => setChoice(kind)}
                className="cursor-pointer rounded-da-ribbon bg-da-surface px-2.5 py-1 text-xs text-da-ink-2 ring-1 ring-da-hairline transition-colors hover:ring-da-ink-3 focus-visible:ring-2 focus-visible:ring-da-ring aria-pressed:bg-da-accent-soft aria-pressed:text-da-accent-fg aria-pressed:ring-da-accent-fg/60"
              >
                {kind ? kinds[kind].label : '全部'}
              </button>
            ))}
          </div>
        )}
        <ul className="m-0 grid min-w-0 list-none grid-cols-1 gap-0.5 pt-2 ps-0">
          {sources.map((source, index) =>
            filter && source.kind !== filter ? null : (
              <li key={source.id} className="min-w-0">
                <button
                  type="button"
                  aria-label={`来源 ${index + 1}：${source.label}`}
                  title={source.label}
                  onClick={event => {
                    event.currentTarget.focus({ preventScroll: true });
                    onSelect(source.id);
                  }}
                  className="group/source flex w-full min-w-0 cursor-pointer items-center gap-2.5 rounded-[10px] px-1.5 py-[7px] text-left transition-colors hover:bg-da-hover focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-da-ring"
                >
                  <SourceTile kind={source.kind} />
                  <span className="text-xs text-da-ink-2 tabular-nums">{index + 1}</span>
                  <span className="min-w-0 flex-1 truncate text-[13.5px] text-da-ink">{source.title}</span>
                  {source.detail && (
                    <span className="min-w-0 max-w-[42%] truncate text-xs text-da-fg-muted">{source.detail}</span>
                  )}
                  <ArrowUpRight
                    aria-hidden
                    className="size-3.5 shrink-0 text-da-ink-2 transition-opacity group-hover/source:opacity-100 group-focus-visible/source:opacity-100 [@media(hover:hover)]:opacity-0"
                  />
                </button>
              </li>
            ),
          )}
        </ul>
      </CollapsibleContent>
    </Collapsible>
  );
}

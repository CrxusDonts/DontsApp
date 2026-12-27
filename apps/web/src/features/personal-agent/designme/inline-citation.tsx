import { cn } from '@dontsapp/ui/kit/cn';
import { ArrowUpRightIcon } from 'lucide-react';
import { HoverCard, HoverCardContent, HoverCardTrigger } from './hover-card';
import { type SourceKind, SourceTile } from './sources';

interface InlineCitationSource {
  title: string;
  kind: SourceKind;
  detail?: string | undefined;
  excerpt?: string | undefined;
  url?: string | undefined;
}

interface InlineCitationProps {
  index: number;
  source: InlineCitationSource;
  ariaLabel?: string | undefined;
  onSelect?: (() => void) | undefined;
}

function safeExternalUrl(raw?: string) {
  if (!raw) return;
  try {
    const url = new URL(raw);
    if (url.protocol === 'http:' || url.protocol === 'https:') return url;
  } catch {
    return;
  }
}

const badgeClass =
  'mx-[3px] inline-flex h-[18px] min-w-[18px] cursor-pointer items-center justify-center rounded-da-ribbon bg-da-well px-1.5 align-[2px] text-[11px] font-medium leading-none text-da-ink-2 tabular-nums no-underline transition-colors hover:bg-da-accent-soft hover:text-da-accent-fg focus-visible:ring-2 focus-visible:ring-da-ring data-[state=open]:bg-da-accent-soft data-[state=open]:text-da-accent-fg';

export function InlineCitation({ index, source, ariaLabel, onSelect }: InlineCitationProps) {
  const safeUrl = safeExternalUrl(source.url);
  const subtitle = source.detail?.trim() || safeUrl?.hostname.replace(/^www\./, '');
  const label = ariaLabel ?? `引用 ${index}：${source.title}`;

  const trigger = onSelect ? (
    <button
      type="button"
      data-slot="inline-citation"
      aria-label={label}
      className={badgeClass}
      onClick={event => {
        event.currentTarget.focus({ preventScroll: true });
        onSelect();
      }}
    >
      {index}
    </button>
  ) : safeUrl ? (
    <a
      data-slot="inline-citation"
      href={safeUrl.href}
      target="_blank"
      rel="noopener noreferrer"
      referrerPolicy="no-referrer"
      aria-label={label}
      className={badgeClass}
    >
      {index}
    </a>
  ) : (
    <span data-slot="inline-citation" aria-label={label} className={cn(badgeClass, 'cursor-default')}>
      {index}
    </span>
  );

  return (
    <span data-dm="citation-hover-card">
      <HoverCard openDelay={180} closeDelay={120}>
        <HoverCardTrigger asChild>{trigger}</HoverCardTrigger>
        <HoverCardContent
          side="bottom"
          align="start"
          collisionPadding={12}
          className="w-[min(290px,calc(100vw-24px))] p-4 text-left [overflow-wrap:anywhere]"
        >
          <div className="flex items-center gap-2">
            <SourceTile kind={source.kind} />
            {subtitle ? (
              <span className="min-w-0 flex-1 truncate text-xs text-da-ink-2">{subtitle}</span>
            ) : (
              <span className="min-w-0 flex-1 text-xs text-da-ink-2">来源 {index}</span>
            )}
            {(onSelect || safeUrl) && (
              <ArrowUpRightIcon aria-hidden="true" className="size-3.5 shrink-0 text-muted-foreground" />
            )}
          </div>
          <p className="m-0 mt-1.5 text-[13px] font-medium leading-snug text-foreground">{source.title}</p>
          {source.excerpt && (
            <blockquote className="m-0 mt-1.5 line-clamp-4 border-s-2 border-da-hairline ps-2.5 text-[12.5px] leading-relaxed text-da-ink-2">
              {source.excerpt}
            </blockquote>
          )}
          {onSelect && (
            <button
              type="button"
              onClick={onSelect}
              className="mt-3 flex w-full cursor-pointer items-center justify-between gap-1 border-t border-da-hairline pt-3 text-xs text-da-accent-fg hover:underline focus-visible:ring-2 focus-visible:ring-da-ring"
            >
              查看原文材料
              <ArrowUpRightIcon aria-hidden="true" className="size-3" />
            </button>
          )}
        </HoverCardContent>
      </HoverCard>
    </span>
  );
}

import type { TimelineBlockData, TimelineStatus } from '@dontsapp/editor/rich-blocks';
import { useId } from 'react';

function statusDotClass(status: TimelineStatus | undefined): string {
  switch (status) {
    case 'active':
      return 'border-2 border-da-reading-surface-solid bg-da-accent-fg ring-4 ring-da-action/40';
    case 'done':
      return 'border-2 border-da-reading-surface-solid bg-da-success ring-3 ring-da-success-tint';
    default:
      return 'border-2 border-da-ink-3 bg-da-reading-surface-solid';
  }
}

export function TimelineBlock({ data }: { data: TimelineBlockData }) {
  const titleId = useId();

  return (
    <section aria-labelledby={data.title ? titleId : undefined} className="grid gap-3">
      {(data.title || data.subtitle) && (
        <div>
          {data.title && (
            <h3 id={titleId} className="m-0 text-[15px] font-semibold leading-snug text-da-fg">
              {data.title}
            </h3>
          )}
          {data.subtitle && <p className="m-0 mt-0.5 text-xs text-da-fg-muted">{data.subtitle}</p>}
        </div>
      )}

      <ol className="m-0 grid list-none gap-0 p-0">
        {data.items.map((item, idx) => {
          const isLast = idx === data.items.length - 1;
          const status = item.status ?? 'upcoming';

          return (
            <li
              key={`${item.title}-${idx}`}
              data-status={status}
              className="relative grid grid-cols-[20px_1fr] gap-3 pb-4 last:pb-0"
            >
              <div className="relative flex flex-col items-center">
                <span
                  aria-hidden="true"
                  className={`relative z-10 mt-1.5 size-3 shrink-0 rounded-full ${statusDotClass(status)}`}
                />
                {!isLast && <span aria-hidden="true" className="mt-1 w-[0.5px] flex-1 bg-da-hairline" />}
              </div>

              <div className="min-w-0 pt-0.5">
                {(item.time || item.tag) && (
                  <div className="mb-1 flex flex-wrap items-center gap-2">
                    {item.time && (
                      <time className="font-da-mono text-[11.5px] text-da-fg-muted tabular-nums">{item.time}</time>
                    )}
                    {item.tag && (
                      <span
                        className={`inline-flex max-w-full items-center rounded-lg px-2 py-0.5 text-[11px] font-medium break-words ${
                          status === 'active'
                            ? 'bg-da-accent-soft text-da-accent-fg'
                            : status === 'done'
                              ? 'bg-da-success-tint text-da-success'
                              : 'bg-da-well text-da-ink-2'
                        }`}
                      >
                        {item.tag}
                      </span>
                    )}
                  </div>
                )}

                <div className="min-w-0 text-sm font-semibold leading-snug text-da-fg break-words">{item.title}</div>

                {item.summary && (
                  <p className="m-0 mt-1 min-w-0 text-[13px] leading-relaxed text-da-fg-muted break-words">
                    {item.summary}
                  </p>
                )}
              </div>
            </li>
          );
        })}
      </ol>
    </section>
  );
}

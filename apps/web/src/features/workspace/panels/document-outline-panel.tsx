import type { EditorDocument } from '@dontsapp/editor';
import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { DA_SPRINGS, preferredScrollBehavior, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { List as ListBulletsIcon } from 'lucide-react';
import { LayoutGroup, motion } from 'motion/react';
import { type RefObject, useId, useLayoutEffect, useMemo, useRef } from 'react';
import { EmptyState } from '../../../ui/empty-state';
import { deriveDocumentOutline } from '../../documents/document-outline';
import { useWorkspaceLiveContent } from '../workspace-live-content';
import { announceHeadingJump, useActiveHeading } from './use-active-heading';

export function DocumentOutlinePanel({
  documentId,
  content,
  editorRoot,
  onOpen,
}: {
  documentId?: string | undefined;
  content?: EditorDocument | undefined;
  editorRoot: RefObject<HTMLElement | null>;
  onOpen?: ((id: string, blockId?: string) => void | Promise<void>) | undefined;
}) {
  const live = useWorkspaceLiveContent(documentId);
  const snapshot = live ? live.documentContent : content;
  const entries = useMemo(() => (snapshot ? deriveDocumentOutline(snapshot) : []), [snapshot]);
  const active = useActiveHeading(editorRoot, documentId);
  const reduced = usePrefersReducedMotion();
  const groupId = useId();
  const panelRef = useRef<HTMLElement>(null);
  const firstLevel = entries.length ? Math.min(...entries.map(entry => entry.level)) : 1;
  useLayoutEffect(() => {
    const panel = panelRef.current;
    const current = panel?.querySelector<HTMLElement>('[aria-current="location"]');
    if (!panel || !current) return;
    const viewport = panel.getBoundingClientRect();
    const headingHeight = panel.querySelector('.document-outline-heading')?.getBoundingClientRect().height ?? 0;
    const bounds = current.getBoundingClientRect();
    let delta = 0;
    if (bounds.top < viewport.top + headingHeight) delta = bounds.top - viewport.top - headingHeight;
    else if (bounds.bottom > viewport.bottom) delta = bounds.bottom - viewport.bottom;
    if (delta === 0) return;
    const nextTop = panel.scrollTop + delta;
    if (typeof panel.scrollTo === 'function') {
      panel.scrollTo({ top: nextTop, behavior: preferredScrollBehavior() });
    } else {
      panel.scrollTop = nextTop;
    }
  }, [active, entries]);
  return (
    <nav
      ref={panelRef}
      aria-label="本文目录"
      className="document-outline-panel relative min-h-0 [@media(max-height:600px)]:min-h-32 flex-1 overflow-y-auto overscroll-contain pb-2 text-[13px] [scrollbar-width:thin]"
    >
      {entries.length ? (
        <LayoutGroup id={groupId}>
          <ol className="document-outline-list m-0 grid grid-cols-[minmax(0,1fr)] list-none gap-1 p-0">
            {entries.map(entry => {
              const isCurrent = active === entry.blockId;
              return (
                <li className="min-w-0" key={entry.blockId} data-outline-level={entry.level - firstLevel}>
                  <Button
                    variant="ghost"
                    size="sm"
                    type="button"
                    aria-current={isCurrent ? 'location' : undefined}
                    className={cn(
                      'document-outline-link relative min-h-8 h-auto min-w-0 max-w-full w-full justify-start gap-2 cursor-pointer rounded-da-ribbon py-1.5 pr-2 text-left text-[13px] leading-5 font-normal text-da-ink-2 transition-colors duration-(--da-dur-fast) hover:bg-da-hover hover:text-da-ink aria-[current=location]:bg-transparent aria-[current=location]:font-semibold aria-[current=location]:text-da-ink forced-colors:aria-[current=location]:outline pointer-coarse:min-h-11',
                    )}
                    title={entry.title}
                    style={{ paddingLeft: `${10 + (entry.level - firstLevel) * 12}px` }}
                    onClick={() => {
                      announceHeadingJump(documentId, entry.blockId);
                      if (documentId) void onOpen?.(documentId, entry.blockId);
                    }}
                  >
                    {isCurrent ? (
                      <motion.span
                        aria-hidden="true"
                        data-slot="outline-active-pill"
                        layoutId="outline-active-pill"
                        transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
                        className="pointer-events-none absolute inset-0 z-0 rounded-da-ribbon bg-da-well"
                      />
                    ) : null}
                    <span
                      aria-hidden="true"
                      className={cn(
                        'pointer-events-none relative z-1 size-1.5 shrink-0 rounded-full bg-da-accent-fg transition-[opacity,transform] duration-(--da-dur-overlay) ease-(--da-spring-snappy)',
                        isCurrent ? 'scale-100 opacity-100' : 'scale-50 opacity-0',
                      )}
                    />
                    <span data-slot="outline-title" className="relative z-1 min-w-0 flex-1 truncate">
                      {entry.title}
                    </span>
                  </Button>
                </li>
              );
            })}
          </ol>
        </LayoutGroup>
      ) : (
        <EmptyState icon={<ListBulletsIcon size={24} />}>
          {documentId ? '文章目录会在这里呈现章节，方便长文阅读。' : '打开文章即可查看章节目录。'}
        </EmptyState>
      )}
    </nav>
  );
}

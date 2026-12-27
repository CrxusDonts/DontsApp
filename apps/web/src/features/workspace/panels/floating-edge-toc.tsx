import type { EditorDocument } from '@dontsapp/editor';
import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { AnimatePresence, LayoutGroup, motion, useIsPresent } from 'motion/react';
import { type ReactNode, type RefObject, useEffect, useId, useMemo, useRef, useState } from 'react';
import { deriveDocumentOutline } from '../../documents/document-outline';
import { useWorkspaceLiveContent } from '../workspace-live-content';
import { announceHeadingJump, useActiveHeading } from './use-active-heading';

export interface FloatingEdgeTocProps {
  documentId?: string | undefined;
  content?: EditorDocument | undefined;
  editorRoot: RefObject<HTMLElement | null>;
  onOpen?: ((documentId: string, blockId?: string) => void | Promise<void>) | undefined;
}

const barWidthByDepth = ['w-4', 'w-3', 'w-2'] as const;

function FloatingEdgeTocNav({ children }: { children: ReactNode }) {
  const isPresent = useIsPresent();
  const reduced = usePrefersReducedMotion();
  return (
    <motion.nav
      aria-label="悬浮大纲目录"
      aria-hidden={!isPresent || undefined}
      inert={!isPresent}
      initial={reduced ? false : { opacity: 0, x: 6, scale: 0.97 }}
      animate={{ opacity: 1, x: 0, scale: 1 }}
      exit={
        reduced
          ? { opacity: 0, transition: { duration: 0 } }
          : { opacity: 0, x: 4, scale: 0.98, transition: { duration: DA_DURATIONS.fast, ease: 'easeOut' } }
      }
      transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
      className="da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] absolute right-full mr-2 max-h-[60vh] w-60 overflow-y-auto overscroll-contain rounded-da-panel p-3 text-[13px] text-da-ink [scrollbar-width:thin]"
    >
      {children}
    </motion.nav>
  );
}

export function FloatingEdgeToc({ documentId, content, editorRoot, onOpen }: FloatingEdgeTocProps) {
  const live = useWorkspaceLiveContent(documentId);
  const snapshot = live ? live.documentContent : content;
  const entries = useMemo(() => (snapshot ? deriveDocumentOutline(snapshot) : []), [snapshot]);
  const active = useActiveHeading(editorRoot, documentId, entries.length > 0);
  const reducedMotion = usePrefersReducedMotion();
  const tocGroupId = useId();
  const [expanded, setExpanded] = useState(false);
  const closeTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const suppressFocusReopen = useRef(false);
  const triggerRef = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    return () => clearTimeout(closeTimer.current);
  }, []);

  if (entries.length === 0) return null;

  const firstLevel = Math.min(...entries.map(entry => entry.level));
  const cancelClose = () => {
    clearTimeout(closeTimer.current);
  };
  const scheduleClose = () => {
    clearTimeout(closeTimer.current);
    closeTimer.current = setTimeout(() => setExpanded(false), 140);
  };

  const jumpToHeading = (blockId: string) => {
    announceHeadingJump(documentId, blockId);
    if (documentId && onOpen) {
      void onOpen(documentId, blockId);
      return;
    }
    const heading = editorRoot.current?.querySelector<HTMLElement>(
      `.document-editor-content [data-blockid="${CSS.escape(blockId)}"]`,
    );
    heading?.scrollIntoView?.({
      behavior: reducedMotion ? 'instant' : 'smooth',
      block: 'start',
    });
  };

  return (
    <aside
      data-floating-edge-toc
      aria-label="悬浮大纲"
      className="fixed top-1/2 right-5 z-20 hidden -translate-y-1/2 items-center xl:flex"
      onMouseEnter={() => {
        cancelClose();
        setExpanded(true);
      }}
      onMouseLeave={scheduleClose}
      onFocus={() => {
        if (suppressFocusReopen.current) {
          suppressFocusReopen.current = false;
          return;
        }
        cancelClose();
        setExpanded(true);
      }}
      onBlur={event => {
        if (!event.currentTarget.contains(event.relatedTarget)) {
          cancelClose();
          setExpanded(false);
        }
      }}
      onKeyDown={event => {
        if (event.key === 'Escape' && expanded) {
          event.preventDefault();
          event.stopPropagation();
          suppressFocusReopen.current = true;
          setExpanded(false);
          triggerRef.current?.focus({ preventScroll: true });
        }
      }}
    >
      <button
        ref={triggerRef}
        type="button"
        aria-label="展开悬浮大纲"
        aria-expanded={expanded}
        onClick={() => setExpanded(current => !current)}
        className={cn(
          'flex max-h-[52vh] cursor-pointer flex-col items-end gap-2 overflow-hidden rounded-full border-0 bg-transparent px-2 py-3 transition-opacity duration-(--da-dur-overlay) focus-visible:outline-2 focus-visible:outline-da-primary',
          expanded ? 'opacity-30' : 'opacity-80 hover:opacity-100',
        )}
      >
        {entries.map(entry => {
          const depth = Math.min(2, Math.max(0, entry.level - firstLevel));
          const isCurrent = active === entry.blockId;
          return (
            <span
              key={entry.blockId}
              data-toc-bar
              data-depth={depth}
              data-active={isCurrent ? 'true' : 'false'}
              aria-hidden="true"
              className={cn(
                'block rounded-full transition-[width,background-color] duration-(--da-spring-tactile-dur) ease-(--da-spring-tactile)',
                barWidthByDepth[depth],
                isCurrent ? 'h-[2.5px] bg-da-accent-fg' : 'h-[2px] bg-da-ink/20',
              )}
            />
          );
        })}
      </button>

      <AnimatePresence>
        {expanded && (
          <FloatingEdgeTocNav>
            <div className="mb-1.5 px-2 text-[12px] font-semibold text-da-ink-2">目录</div>
            <LayoutGroup id={tocGroupId}>
              <ol className="m-0 grid list-none gap-0.5 p-0">
                {entries.map(entry => {
                  const depth = Math.max(0, entry.level - firstLevel);
                  const isCurrent = active === entry.blockId;
                  return (
                    <li key={entry.blockId} className="min-w-0">
                      <Button
                        variant="ghost"
                        size="sm"
                        type="button"
                        aria-current={isCurrent ? 'location' : undefined}
                        title={entry.title}
                        style={{ paddingLeft: `${8 + depth * 12}px` }}
                        className="relative h-auto min-h-7 w-full min-w-0 justify-start gap-1.5 rounded-da-ribbon py-1 pr-2 text-left text-[12.5px] leading-5 font-normal text-da-ink-2 hover:bg-da-hover hover:text-da-ink aria-[current=location]:bg-transparent aria-[current=location]:font-semibold aria-[current=location]:text-da-ink"
                        onClick={() => jumpToHeading(entry.blockId)}
                      >
                        {isCurrent ? (
                          <motion.span
                            aria-hidden="true"
                            data-slot="floating-toc-active-pill"
                            layoutId="floating-toc-active-pill"
                            transition={reducedMotion ? { duration: 0 } : DA_SPRINGS.snappy}
                            className="pointer-events-none absolute inset-0 z-0 rounded-da-ribbon bg-da-well"
                          />
                        ) : null}
                        <span
                          aria-hidden="true"
                          className={cn(
                            'relative z-1 size-1.5 shrink-0 rounded-full transition-[opacity,transform] duration-(--da-dur-overlay) ease-(--da-spring-snappy)',
                            isCurrent ? 'scale-100 bg-da-accent-fg opacity-100' : 'scale-50 opacity-0',
                          )}
                        />
                        <span className="relative z-1 min-w-0 flex-1 truncate">{entry.title}</span>
                      </Button>
                    </li>
                  );
                })}
              </ol>
            </LayoutGroup>
          </FloatingEdgeTocNav>
        )}
      </AnimatePresence>
    </aside>
  );
}

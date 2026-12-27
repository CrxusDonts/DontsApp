import { cn } from '@dontsapp/ui/kit/cn';
import { DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { AnimatePresence, motion } from 'motion/react';
import type { ReactNode } from 'react';

export function TopBar({
  title,
  status,
  actions,
  leading,
  scrolled = false,
  seamlessAtTop = false,
  hideTitleAtTop = false,
}: {
  title: ReactNode;
  status?: ReactNode;
  actions?: ReactNode;
  leading?: ReactNode;
  scrolled?: boolean | undefined;
  seamlessAtTop?: boolean | undefined;
  hideTitleAtTop?: boolean | undefined;
}) {
  const reduced = usePrefersReducedMotion();
  const blendAtTop = seamlessAtTop && !scrolled;
  const floatingTitlePill = seamlessAtTop && scrolled;
  return (
    <header
      data-shell-top-bar
      data-scrolled={scrolled ? 'true' : 'false'}
      data-seamless-top={seamlessAtTop ? 'true' : undefined}
      className="group/topbar workspace-topbar flex h-12 min-w-0 shrink-0 items-center gap-2 border-0 bg-transparent px-3 py-0 text-da-ink sm:gap-2.5 sm:px-5"
    >
      {leading}
      <div className="min-w-0 flex items-center">
        <div
          data-topbar-title
          data-topbar-pill={floatingTitlePill ? 'true' : undefined}
          className={cn(
            'relative min-w-0 truncate',
            blendAtTop
              ? hideTitleAtTop
                ? 'pointer-events-none opacity-0'
                : 'text-[13px] font-medium text-da-ink-2 opacity-90 transition-opacity duration-(--da-dur-fast) hover:opacity-100'
              : floatingTitlePill
                ? 'inline-flex max-w-full items-center px-3.5 py-1.5 text-[13px] font-medium text-da-ink'
                : 'text-[14px] font-semibold text-da-ink',
          )}
        >
          <AnimatePresence initial={false}>
            {floatingTitlePill ? (
              <motion.span
                key="topbar-pill"
                aria-hidden="true"
                initial={reduced ? false : { opacity: 0, scale: 0.94 }}
                animate={{ opacity: 1, scale: 1 }}
                exit={
                  reduced
                    ? { opacity: 0, transition: { duration: 0 } }
                    : { opacity: 0, scale: 0.94, transition: { duration: DA_DURATIONS.fast, ease: 'easeOut' } }
                }
                transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
                className="pointer-events-none absolute inset-0 z-0 rounded-da-control border border-da-hairline bg-da-surface shadow-da-segment"
              />
            ) : null}
          </AnimatePresence>
          <span className="relative z-1 truncate">{title}</span>
        </div>
      </div>
      <div
        data-topbar-actions
        className={cn(
          'ml-auto flex shrink-0 items-center gap-1.5 transition-opacity duration-(--da-dur-overlay) ease-out motion-reduce:transition-none',
          blendAtTop && 'opacity-90 group-hover/topbar:opacity-100 focus-within:opacity-100',
        )}
      >
        {status && <div className="mr-1 shrink-0 text-[12px] text-da-ink-2">{status}</div>}
        {actions}
      </div>
    </header>
  );
}

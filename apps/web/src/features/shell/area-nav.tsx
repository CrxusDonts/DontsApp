import { cn } from '@dontsapp/ui/kit/cn';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { QueryClientContext } from '@tanstack/react-query';
import { useRouter } from '@tanstack/react-router';
import { LayoutGroup, motion } from 'motion/react';
import { type MouseEvent, useContext, useId, useSyncExternalStore } from 'react';
import type { CaptureStats } from '../captures/capture-api';
import { preloadShellArea } from './preload-route';
import type { ShellArea } from './sidebar';
import { workspaceAreas } from './workspace-areas';

const CAPTURE_STATS_QUERY_KEY = ['captures', 'stats'] as const;

export function navigateFromLink(
  event: MouseEvent<HTMLAnchorElement>,
  href: string,
  onNavigate: (href: string) => void,
) {
  if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
  event.preventDefault();
  onNavigate(href);
}

export const sidebarLinkClass =
  'relative flex h-9 min-w-0 items-center gap-2.5 rounded-da-ribbon px-3 text-[13.5px] text-da-ink-2 no-underline transition-colors duration-(--da-dur-fast) hover:bg-da-hover hover:text-da-ink focus-visible:outline-hidden focus-visible:ring-[3px] focus-visible:ring-da-ring pointer-coarse:min-h-11 aria-[current=page]:bg-da-accent-soft aria-[current=page]:font-semibold aria-[current=page]:text-da-accent-fg';

export function useCachedCaptureTotal(): number | undefined {
  const queryClient = useContext(QueryClientContext);
  return useSyncExternalStore(
    onStoreChange => {
      if (!queryClient) return () => {};
      return queryClient.getQueryCache().subscribe(event => {
        const key = event.query.queryKey;
        if (key[0] === CAPTURE_STATS_QUERY_KEY[0] && key[1] === CAPTURE_STATS_QUERY_KEY[1]) {
          onStoreChange();
        }
      });
    },
    () => queryClient?.getQueryData<CaptureStats>(CAPTURE_STATS_QUERY_KEY)?.total,
    () => undefined,
  );
}

export function useCachedAgentHasAttention(): boolean {
  const queryClient = useContext(QueryClientContext);
  return useSyncExternalStore(
    onStoreChange => {
      if (!queryClient) return () => {};
      return queryClient.getQueryCache().subscribe(event => {
        const key = event.query.queryKey;
        if (key[0] === 'personal-agent' && key[1] === 'conversations') {
          onStoreChange();
        }
      });
    },
    () => {
      if (!queryClient) return false;
      const queries = queryClient.getQueryCache().findAll({ queryKey: ['personal-agent', 'conversations'] });
      return queries.some(query => {
        const data = query.state.data;
        return (
          Array.isArray(data) &&
          data.some(
            item =>
              typeof item === 'object' &&
              item !== null &&
              'attention' in item &&
              Array.isArray((item as { attention?: unknown }).attention) &&
              (item as { attention: unknown[] }).attention.length > 0,
          )
        );
      });
    },
    () => false,
  );
}

export function AreaNav({
  active,
  homeActive = active === 'knowledge',
  captureCount,
  onNavigate,
}: {
  active: ShellArea;
  homeActive?: boolean | undefined;
  captureCount?: number | undefined;
  onNavigate: (href: string) => void;
}) {
  const areas = workspaceAreas();
  const router = useRouter({ warn: false });
  const cachedCaptureTotal = useCachedCaptureTotal();
  const visibleCaptureCount = captureCount ?? cachedCaptureTotal;
  const groupId = useId();
  const reduced = usePrefersReducedMotion();
  const preload = (area: ShellArea) => preloadShellArea(router, active, area, homeActive);
  return (
    <LayoutGroup id={groupId}>
      <nav aria-label="主导航" className="grid shrink-0 gap-0.5">
        {areas.map(({ area, href, label, icon: Icon }) => {
          const isCurrent = area === 'knowledge' ? active === 'knowledge' && homeActive : active === area;
          const showCaptureCount =
            area === 'captures' && typeof visibleCaptureCount === 'number' && visibleCaptureCount > 0;
          return (
            <a
              key={area}
              href={href}
              aria-label={label}
              aria-current={isCurrent ? 'page' : undefined}
              className={cn(sidebarLinkClass, 'aria-[current=page]:bg-transparent')}
              onMouseEnter={() => preload(area)}
              onPointerDown={() => preload(area)}
              onFocus={() => preload(area)}
              onClick={event => navigateFromLink(event, href, onNavigate)}
            >
              {isCurrent ? (
                <motion.span
                  aria-hidden="true"
                  data-slot="area-nav-pill"
                  layoutId="area-nav-pill"
                  transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
                  className="pointer-events-none absolute inset-0 z-0 rounded-da-ribbon bg-da-accent-soft"
                />
              ) : null}
              <Icon
                size={16}
                className={cn('relative z-1 shrink-0', isCurrent ? 'text-da-accent-fg' : 'text-da-ink-2')}
                aria-hidden="true"
              />
              <span className="relative z-1 truncate">{label}</span>
              {showCaptureCount ? (
                <span
                  aria-hidden="true"
                  className={cn(
                    'da-tabular relative z-1 ml-auto shrink-0 text-[12px] font-medium',
                    isCurrent ? 'text-da-accent-fg' : 'text-da-ink-2',
                  )}
                >
                  {visibleCaptureCount > 99 ? '99+' : visibleCaptureCount}
                </span>
              ) : null}
            </a>
          );
        })}
      </nav>
    </LayoutGroup>
  );
}

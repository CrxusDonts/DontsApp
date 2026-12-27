import { cn } from '@dontsapp/ui/kit/cn';
import { DA_SPRINGS } from '@dontsapp/ui/kit/motion';
import { useRouter } from '@tanstack/react-router';
import { Search } from 'lucide-react';
import { LayoutGroup, motion } from 'motion/react';
import { useId } from 'react';
import { openFromButton } from '../../ui/modal-focus';
import { navigateFromLink, useCachedAgentHasAttention, useCachedCaptureTotal } from './area-nav';
import { preloadShellArea } from './preload-route';
import type { ShellArea } from './sidebar';
import { mobileWorkspaceAreas } from './workspace-areas';

export function MobileNav({
  active,
  captureCount,
  agentHasAttention,
  onNavigate,
  onSearch,
}: {
  active: ShellArea | 'search';
  captureCount?: number | undefined;
  agentHasAttention?: boolean | undefined;
  onNavigate: (href: string) => void;
  onSearch: () => void;
}) {
  const items = mobileWorkspaceAreas();
  const router = useRouter({ warn: false });
  const cachedCaptureTotal = useCachedCaptureTotal();
  const cachedAgentAttention = useCachedAgentHasAttention();
  const visibleCaptureCount = captureCount ?? cachedCaptureTotal;
  const visibleAgentAttention = agentHasAttention ?? cachedAgentAttention;
  const groupId = useId();
  const preload = (area: ShellArea) => preloadShellArea(router, active, area);
  const tabClass = (isActive: boolean) =>
    cn(
      'relative flex h-full min-w-0 flex-1 flex-col items-center justify-center gap-0.5 rounded-da-tile border-0 text-[10px] font-semibold leading-tight no-underline outline-none',
      'transition-[color,transform,opacity] duration-(--da-spring-tactile-dur) ease-(--da-spring-tactile) active:scale-[0.97] active:opacity-70 motion-reduce:active:scale-100 motion-reduce:active:opacity-100 focus-visible:ring-[3px] focus-visible:ring-da-ring',
      isActive ? 'bg-transparent text-da-accent-fg' : 'bg-transparent text-da-ink-2',
    );
  return (
    <nav aria-label="主导航" className="mx-auto flex w-full max-w-[390px] items-center justify-center gap-2.5">
      <LayoutGroup id={groupId}>
        <div
          data-slot="mobile-nav-capsule"
          className="da-glass-chrome pointer-events-auto flex h-[62px] min-w-0 flex-1 items-center rounded-da-panel p-1"
        >
          {items.map(({ area, href, label, icon: Icon }) => {
            const isActive = active === area;
            const showCaptureDot =
              area === 'captures' && typeof visibleCaptureCount === 'number' && visibleCaptureCount > 0;
            const showAgentDot = area === 'agent' && visibleAgentAttention;
            return (
              <a
                key={area}
                href={href}
                aria-label={label}
                aria-current={isActive ? 'page' : undefined}
                className={tabClass(isActive)}
                onPointerDown={() => preload(area)}
                onFocus={() => preload(area)}
                onClick={event => navigateFromLink(event, href, onNavigate)}
              >
                {isActive ? (
                  <motion.span
                    aria-hidden="true"
                    data-slot="mobile-nav-pill"
                    layoutId="mobile-nav-pill"
                    transition={DA_SPRINGS.snappy}
                    className="pointer-events-none absolute inset-0 z-0 rounded-da-tile bg-da-accent-soft"
                  />
                ) : null}
                <span className="relative z-1 inline-flex items-center justify-center">
                  <Icon size={22} strokeWidth={2} aria-hidden="true" />
                  {showCaptureDot ? (
                    <span
                      aria-hidden="true"
                      data-capture-dot=""
                      className="absolute -top-0.5 -right-1.5 size-1.5 rounded-full bg-da-accent-fg"
                    />
                  ) : null}
                  {showAgentDot ? (
                    <span
                      aria-hidden="true"
                      data-agent-attention-dot=""
                      className="absolute -top-0.5 -right-1.5 size-1.5 rounded-full bg-da-accent-fg"
                    />
                  ) : null}
                </span>
                <span className="relative z-1">{label}</span>
              </a>
            );
          })}
        </div>
      </LayoutGroup>
      <button
        type="button"
        data-slot="mobile-nav-search"
        aria-label="搜索"
        aria-current={active === 'search' ? 'page' : undefined}
        className={cn(
          'da-glass-chrome pointer-events-auto inline-flex size-[62px] shrink-0 cursor-pointer items-center justify-center rounded-full border-0 outline-none',
          'transition-[transform,opacity,color] duration-(--da-spring-tactile-dur) ease-(--da-spring-tactile) active:scale-[0.97] active:opacity-70 motion-reduce:active:scale-100 motion-reduce:active:opacity-100 focus-visible:ring-[3px] focus-visible:ring-da-ring',
          active === 'search' ? 'text-da-accent-fg' : 'text-da-ink',
        )}
        aria-haspopup="dialog"
        onClick={openFromButton(onSearch)}
      >
        <Search size={24} strokeWidth={2} aria-hidden="true" />
        <span className="sr-only">搜索</span>
      </button>
    </nav>
  );
}

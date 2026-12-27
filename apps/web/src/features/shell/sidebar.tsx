import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Kbd } from '@dontsapp/ui/kit/kbd';
import { ContentArrival, DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { useRouter } from '@tanstack/react-router';
import { Globe, Monitor, Moon, PanelLeft, Plus, Search, Settings, Sun, X } from 'lucide-react';
import { AnimatePresence, LayoutGroup, motion } from 'motion/react';
import { type ReactNode, useId } from 'react';
import { type ThemePreference, useThemePreference } from '../../app/theme';
import { openFromButton } from '../../ui/modal-focus';
import { useShellDrawerClose } from './app-shell';
import { AreaNav, navigateFromLink, sidebarLinkClass } from './area-nav';
import { preloadShellArea } from './preload-route';

const themeOrder: readonly ThemePreference[] = ['light', 'dark', 'system'];
const themeDetails: Record<ThemePreference, { label: string; title: string; Icon: typeof Sun }> = {
  light: { label: '浅色', title: '主题：浅色（点击切换为深色）', Icon: Sun },
  dark: { label: '深色', title: '主题：深色（点击切换为跟随系统）', Icon: Moon },
  system: { label: '跟随系统', title: '主题：跟随系统（点击切换为浅色）', Icon: Monitor },
};

function SidebarThemeToggle() {
  const [preference, setPreference] = useThemePreference();
  const reduced = usePrefersReducedMotion();
  const { label, title, Icon } = themeDetails[preference];
  const cycleTheme = () => {
    const next = themeOrder[(themeOrder.indexOf(preference) + 1) % themeOrder.length] ?? 'system';
    setPreference(next);
  };
  return (
    <Tooltip content={title}>
      <Button
        variant="ghost"
        size="sm"
        type="button"
        aria-label={`切换主题（当前：${label}）`}
        title={title}
        className="size-8 shrink-0 rounded-da-ribbon px-0 text-da-ink-2 hover:bg-da-hover hover:text-da-ink"
        onClick={cycleTheme}
      >
        <AnimatePresence mode="popLayout" initial={false}>
          <motion.span
            key={preference}
            aria-hidden="true"
            initial={reduced ? false : { opacity: 0, scale: 0.72, rotate: -30 }}
            animate={{ opacity: 1, scale: 1, rotate: 0 }}
            exit={
              reduced
                ? { opacity: 0, transition: { duration: 0 } }
                : { opacity: 0, scale: 0.72, rotate: 30, transition: { duration: DA_DURATIONS.fast } }
            }
            transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
            className="inline-flex items-center justify-center"
          >
            <Icon size={15} aria-hidden="true" />
          </motion.span>
        </AnimatePresence>
      </Button>
    </Tooltip>
  );
}

export type ShellArea = 'knowledge' | 'captures' | 'agent' | 'subscriptions' | 'blog' | 'settings';
export interface SidebarProps {
  active: ShellArea;
  homeActive?: boolean | undefined;
  captureCount?: number | undefined;
  settingsHref?: string | undefined;
  onNavigate: (href: string) => void;
  onOpenCommandPalette: () => void;
  onQuickCapture?: (() => void) | undefined;
  onToggleCollapsed?: () => void;
  context?: ReactNode;
  account: ReactNode;
}
export function Sidebar({
  active,
  homeActive = active === 'knowledge',
  captureCount,
  settingsHref = '/settings',
  onNavigate,
  onOpenCommandPalette,
  onQuickCapture,
  onToggleCollapsed,
  context,
  account,
}: SidebarProps) {
  const router = useRouter({ warn: false });
  const closeDrawer = useShellDrawerClose();
  const dockGroupId = useId();
  const reduced = usePrefersReducedMotion();
  const preloadDock = (area: ShellArea) => preloadShellArea(router, active, area, homeActive);
  return (
    <TooltipProvider>
      <div className="flex h-full min-h-0 flex-col overflow-y-auto overscroll-contain px-3 pt-3.5 pb-3 font-da-ui text-da-ink [scrollbar-width:thin]">
        <div className="mb-3 flex h-8 shrink-0 items-center justify-between px-1.5">
          <div className="flex min-w-0 items-center gap-2">
            <span
              aria-hidden="true"
              className="inline-flex size-5 shrink-0 items-center justify-center text-da-accent-fg"
            >
              <svg width="17" height="17" viewBox="0 0 16 16" fill="none" aria-hidden="true">
                <path
                  d="M2.5 3.25C2.5 2.56 3.06 2 3.75 2H6.5C7.33 2 8 2.67 8 3.5V13.5C7.42 12.92 6.64 12.6 5.82 12.6H3.75C3.06 12.6 2.5 12.04 2.5 11.35V3.25Z"
                  stroke="currentColor"
                  strokeWidth="1.5"
                  strokeLinejoin="round"
                />
                <path
                  d="M13.5 3.25C13.5 2.56 12.94 2 12.25 2H9.5C8.67 2 8 2.67 8 3.5V13.5C8.58 12.92 9.36 12.6 10.18 12.6H12.25C12.94 12.6 13.5 12.04 13.5 11.35V3.25Z"
                  stroke="currentColor"
                  strokeWidth="1.5"
                  strokeLinejoin="round"
                />
              </svg>
            </span>
            <span className="truncate font-da-ui text-[16px] font-semibold tracking-[-0.015em] text-da-ink">
              DontsApp
            </span>
          </div>
          {closeDrawer ? (
            <IconButton
              data-sidebar-drawer-close=""
              label="关闭"
              size="sm"
              className="rounded-da-ribbon text-da-ink-2 hover:bg-da-hover hover:text-da-ink"
              icon={<X size={16} aria-hidden="true" />}
              onClick={closeDrawer}
            />
          ) : (
            onToggleCollapsed && (
              <Tooltip content="折叠侧栏" shortcut="⌘\\">
                <IconButton
                  label="折叠侧栏"
                  size="sm"
                  className="rounded-da-ribbon text-da-ink-2 hover:bg-da-hover hover:text-da-ink"
                  icon={<PanelLeft size={16} aria-hidden="true" />}
                  onClick={onToggleCollapsed}
                />
              </Tooltip>
            )
          )}
        </div>
        <Button
          variant="ghost"
          className="da-soft-search mb-3 h-9 w-full justify-start rounded-da-control border-0 bg-da-surface font-normal text-da-ink-2 hover:bg-da-surface hover:text-da-ink"
          aria-label="搜索或执行命令"
          aria-haspopup="dialog"
          onClick={openFromButton(onOpenCommandPalette)}
        >
          <Search size={14} className="shrink-0 text-da-ink-2" aria-hidden="true" />
          <span className="truncate text-[13px]">搜索或执行命令</span>
          <Kbd className="ml-auto hidden border-0 bg-da-well text-da-ink-2 md:inline-flex">⌘K</Kbd>
        </Button>
        <AreaNav active={active} homeActive={homeActive} captureCount={captureCount} onNavigate={onNavigate} />
        {context != null && (
          <>
            <div role="separator" className="mx-2 my-3 h-[0.5px] shrink-0 bg-da-hairline" />
            <div className="-mx-1 -mt-1 flex min-h-0 flex-1 flex-col overflow-y-auto overscroll-contain pt-1 pr-1.5 pb-3 pl-1 scroll-pb-3 [@media(max-height:520px)]:h-44 [@media(max-height:520px)]:flex-none">
              <ContentArrival identity={active} className="flex min-h-0 flex-1 flex-col">
                {context}
              </ContentArrival>
            </div>
          </>
        )}
        <div className="mt-auto grid shrink-0 gap-1 border-t-[0.5px] border-da-hairline pt-2.5">
          <LayoutGroup id={dockGroupId}>
            <div className="grid gap-0.5">
              <a
                href="/publishing"
                aria-current={active === 'blog' ? 'page' : undefined}
                className={cn(sidebarLinkClass, 'h-8 aria-[current=page]:bg-transparent')}
                onMouseEnter={() => preloadDock('blog')}
                onPointerDown={() => preloadDock('blog')}
                onFocus={() => preloadDock('blog')}
                onClick={event => navigateFromLink(event, '/publishing', onNavigate)}
              >
                {active === 'blog' ? (
                  <motion.span
                    aria-hidden="true"
                    data-slot="sidebar-dock-pill"
                    layoutId="sidebar-dock-pill"
                    transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
                    className="pointer-events-none absolute inset-0 z-0 rounded-da-ribbon bg-da-accent-soft"
                  />
                ) : null}
                <Globe
                  size={16}
                  className={cn('relative z-1 shrink-0', active === 'blog' ? 'text-da-accent-fg' : 'text-da-ink-2')}
                  aria-hidden="true"
                />
                <span className="relative z-1 truncate">博客管理</span>
              </a>
              <a
                href={settingsHref}
                aria-current={active === 'settings' ? 'page' : undefined}
                className={cn(sidebarLinkClass, 'h-8 aria-[current=page]:bg-transparent')}
                onMouseEnter={() => preloadDock('settings')}
                onPointerDown={() => preloadDock('settings')}
                onFocus={() => preloadDock('settings')}
                onClick={event => navigateFromLink(event, settingsHref, onNavigate)}
              >
                {active === 'settings' ? (
                  <motion.span
                    aria-hidden="true"
                    data-slot="sidebar-dock-pill"
                    layoutId="sidebar-dock-pill"
                    transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
                    className="pointer-events-none absolute inset-0 z-0 rounded-da-ribbon bg-da-accent-soft"
                  />
                ) : null}
                <Settings
                  size={16}
                  className={cn('relative z-1 shrink-0', active === 'settings' ? 'text-da-accent-fg' : 'text-da-ink-2')}
                  aria-hidden="true"
                />
                <span className="relative z-1 truncate">设置</span>
              </a>
            </div>
          </LayoutGroup>
          <div className="flex items-center gap-1 pt-1">
            <div className="min-w-0 flex-1">{account}</div>
            <SidebarThemeToggle />
            <Tooltip content="快速收集">
              <Button
                variant="ghost"
                size="sm"
                type="button"
                aria-label="快速收集"
                title="快速收集"
                className="hidden size-8 shrink-0 rounded-da-ribbon px-0 text-da-ink-2 hover:bg-da-hover hover:text-da-ink md:inline-flex"
                onMouseEnter={() => preloadDock('captures')}
                onPointerDown={() => preloadDock('captures')}
                onFocus={() => preloadDock('captures')}
                onClick={event => {
                  // WebKit can leave focus on the page after a pointer click.
                  event.currentTarget.focus({ preventScroll: true });
                  if (onQuickCapture) onQuickCapture();
                  else onNavigate('/captures');
                }}
              >
                <Plus size={15} aria-hidden="true" />
              </Button>
            </Tooltip>
          </div>
        </div>
      </div>
    </TooltipProvider>
  );
}

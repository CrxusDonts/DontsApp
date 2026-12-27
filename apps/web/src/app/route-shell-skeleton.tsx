import { AtmosphereBackdrop } from '@dontsapp/ui/kit/atmosphere';
import { cn } from '@dontsapp/ui/kit/cn';
import { Skeleton } from '@dontsapp/ui/kit/skeleton';
import { useLocation, useRouter } from '@tanstack/react-router';
import type { ReactNode } from 'react';
import { readInitialShellLayout } from '../features/shell/shell-layout-state';
import { LoadingPlaceholder } from '../ui/loading-placeholder';
import {
  AgentConversationBodySkeleton,
  AgentHeroBodySkeleton,
  AllDocsBodySkeleton,
  BlogBodySkeleton,
  CaptureCardsSkeleton,
  CapturesBodySkeleton,
  DocumentBodySkeleton,
  HomeBodySkeleton,
  SettingsBodySkeleton,
  SubscriptionsBodySkeleton,
} from './route-body-skeletons';

export { CaptureCardsSkeleton };

export type RouteSkeletonVariant =
  | 'home'
  | 'all-docs'
  | 'document'
  | 'captures'
  | 'subscriptions'
  | 'agent-hero'
  | 'agent-conversation'
  | 'blog'
  | 'settings';

const areaIndex: Record<RouteSkeletonVariant, number | null> = {
  home: 0,
  'all-docs': 0,
  document: 0,
  captures: 1,
  subscriptions: 2,
  'agent-hero': 3,
  'agent-conversation': 3,
  blog: null,
  settings: null,
};

function SidebarSkeleton({ variant }: { variant: RouteSkeletonVariant }) {
  const active = areaIndex[variant];
  const hasContext =
    variant === 'home' ||
    variant === 'all-docs' ||
    variant === 'document' ||
    variant === 'captures' ||
    variant === 'subscriptions' ||
    variant === 'agent-hero' ||
    variant === 'agent-conversation';

  return (
    <div className="flex h-full min-h-0 flex-col px-3 pt-3.5 pb-3">
      <div className="mb-3 flex h-8 shrink-0 items-center justify-between px-1.5">
        <div className="flex items-center gap-2">
          <Skeleton className="size-5 rounded-full bg-da-accent-fg/25" />
          <span className="font-da-ui text-[16px] font-semibold tracking-[-0.015em] text-da-ink">DontsApp</span>
        </div>
        <Skeleton className="size-7 rounded-full bg-da-well" />
      </div>
      <Skeleton className="mb-3 h-9 w-full rounded-full bg-da-well" />
      <div className="grid shrink-0 gap-0.5">
        {[56, 68, 46, 52].map((width, index) => (
          <div
            key={index}
            className={cn(
              'relative flex h-9 items-center gap-2.5 rounded-da-control px-3',
              active === index && 'bg-da-well',
            )}
          >
            <Skeleton className="size-4 shrink-0 rounded-full bg-da-ink/12" />
            <Skeleton className="h-3 rounded-full bg-da-ink/12" style={{ width }} />
          </div>
        ))}
      </div>
      {hasContext && (
        <>
          <div className="mx-2 my-3 h-[0.5px] shrink-0 bg-da-hairline" />
          <div className="space-y-1.5 px-1.5 pt-1">
            {[86, 72, 92, 64, 78].map((percent, index) => (
              <div key={index} className={cn('flex h-7 items-center', index === 1 || index === 4 ? 'pl-4' : 'pl-1')}>
                <Skeleton className="h-3 rounded-full bg-da-well" style={{ width: `${percent}%` }} />
              </div>
            ))}
          </div>
        </>
      )}
      <div className="mt-auto grid shrink-0 gap-1 border-t-[0.5px] border-da-hairline pt-2.5">
        <div className="grid gap-0.5">
          <div className="flex h-8 items-center gap-2.5 px-3">
            <Skeleton className="size-4 rounded-full bg-da-well" />
            <Skeleton className="h-3 w-14 rounded-full bg-da-well" />
          </div>
          <div className="flex h-8 items-center gap-2.5 px-3">
            <Skeleton className="size-4 rounded-full bg-da-well" />
            <Skeleton className="h-3 w-10 rounded-full bg-da-well" />
          </div>
        </div>
        <div className="flex h-9 items-center gap-2 px-2 pt-1">
          <Skeleton className="size-6 rounded-full bg-da-well" />
          <Skeleton className="h-3 w-20 rounded-full bg-da-well" />
        </div>
      </div>
    </div>
  );
}

/** 路由加载期间沿用实际侧栏和画布的尺寸，避免切页时跳动。 */
export function RouteShellSkeleton({
  variant,
  label = '正在切换页面…',
}: {
  variant: RouteSkeletonVariant;
  label?: string;
}) {
  const { sidebarCollapsed } = readInitialShellLayout();
  const hideDesktopTopBar = variant === 'settings' || variant === 'blog' || variant === 'subscriptions';
  const atmosphere = variant === 'home' || variant === 'agent-hero' ? 'scenic' : 'quiet';
  return (
    <div
      role="status"
      aria-label={label}
      aria-busy="true"
      className="relative isolate flex h-dvh box-border overflow-hidden bg-transparent font-da-ui text-[13px] text-da-ink"
    >
      <AtmosphereBackdrop variant={atmosphere} fixed={false} />
      <span className="sr-only">{label}</span>
      {!sidebarCollapsed && (
        <div
          className={cn(
            'da-glass-panel my-3 ml-3 hidden w-[244px] shrink-0 overflow-hidden rounded-da-panel',
            variant === 'subscriptions' ? 'min-[69rem]:block' : 'md:block',
          )}
        >
          <SidebarSkeleton variant={variant} />
        </div>
      )}
      <div className="workspace-main flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden bg-transparent">
        <div
          data-route-skeleton-topbar
          className={cn(
            'flex h-[54px] shrink-0 items-center justify-between border-0 bg-transparent px-5',
            hideDesktopTopBar && 'md:hidden',
          )}
        >
          <Skeleton className="h-4 w-28 rounded-full bg-da-well" />
          <div className="flex items-center gap-2">
            <Skeleton className="size-9 rounded-full bg-da-well" />
            <Skeleton className="size-9 rounded-full bg-da-well" />
          </div>
        </div>
        <div className="flex min-h-0 flex-1 flex-col overflow-hidden max-md:pb-[calc(100px+env(safe-area-inset-bottom))]">
          {variant === 'home' && <HomeBodySkeleton />}
          {variant === 'all-docs' && <AllDocsBodySkeleton />}
          {variant === 'document' && <DocumentBodySkeleton />}
          {variant === 'captures' && <CapturesBodySkeleton />}
          {variant === 'subscriptions' && <SubscriptionsBodySkeleton />}
          {variant === 'agent-hero' && <AgentHeroBodySkeleton />}
          {variant === 'agent-conversation' && <AgentConversationBodySkeleton />}
          {variant === 'blog' && <BlogBodySkeleton />}
          {variant === 'settings' && <SettingsBodySkeleton />}
        </div>
      </div>
      <div className="pointer-events-none fixed inset-x-0 bottom-0 z-20 flex items-center justify-center gap-2.5 px-5 pb-[calc(18px+env(safe-area-inset-bottom))] md:hidden">
        <div className="da-glass-chrome flex h-[62px] max-w-[318px] flex-1 items-center justify-around rounded-da-ribbon px-3">
          {[0, 1, 2, 3].map(item => (
            <div key={item} className="flex flex-col items-center gap-1">
              <Skeleton className="size-5 rounded-full bg-da-well" />
              <Skeleton className="h-2 w-7 rounded-full bg-da-well" />
            </div>
          ))}
        </div>
        <div className="da-glass-chrome flex size-[62px] shrink-0 items-center justify-center rounded-full">
          <Skeleton className="size-5 rounded-full bg-da-well" />
        </div>
      </div>
    </div>
  );
}

export function HomeRoutePending() {
  return <RouteShellSkeleton variant="home" label="正在载入首页…" />;
}

export function AllDocsRoutePending() {
  return <RouteShellSkeleton variant="all-docs" label="正在载入全部文档…" />;
}

export function HomeInlinePending() {
  return (
    <div role="status" aria-label="正在载入首页…" aria-busy="true">
      <span className="sr-only">正在载入首页…</span>
      <HomeBodySkeleton />
    </div>
  );
}

export function AllDocsInlinePending() {
  return (
    <div role="status" aria-label="正在载入全部文档…" aria-busy="true">
      <span className="sr-only">正在载入全部文档…</span>
      <AllDocsBodySkeleton />
    </div>
  );
}

export function DocumentInlinePending() {
  return (
    <div className="da-reading-sheet mx-auto my-2 w-[calc(100%-16px)] max-w-[780px] rounded-da-hero-panel px-6 py-7 sm:my-3 sm:w-[calc(100%-32px)] md:px-12 md:py-10">
      <LoadingPlaceholder article label="正在加载文档…" />
    </div>
  );
}

export function SubscriptionsInlinePending() {
  return (
    <div role="status" aria-label="正在打开订阅" aria-busy="true" className="flex min-h-0 flex-1 flex-col">
      <span className="sr-only">正在打开订阅</span>
      <SubscriptionsBodySkeleton />
    </div>
  );
}

export function CapturesInlinePending() {
  return (
    <div role="status" aria-label="正在载入收集箱…" aria-busy="true" className="flex min-h-0 flex-1 flex-col">
      <span className="sr-only">正在载入收集箱…</span>
      <CapturesBodySkeleton />
    </div>
  );
}

function resolveAgentInlinePending(searchStr: string) {
  const hasConversation = Boolean(new URLSearchParams(searchStr).get('c'));
  const label = hasConversation ? '正在载入对话…' : '正在载入 Agent…';
  return (
    <div role="status" aria-label={label} aria-busy="true" className="flex min-h-0 flex-1 flex-col">
      <span className="sr-only">{label}</span>
      {hasConversation ? <AgentConversationBodySkeleton /> : <AgentHeroBodySkeleton />}
    </div>
  );
}

export function AgentInlinePending() {
  return <SafeRouteLocation render={({ searchStr }) => resolveAgentInlinePending(searchStr)} />;
}

export function BlogInlinePending() {
  return (
    <div role="status" aria-label="正在载入博客…" aria-busy="true" className="flex min-h-0 flex-1 flex-col">
      <span className="sr-only">正在载入博客…</span>
      <BlogBodySkeleton />
    </div>
  );
}

export function SettingsInlinePending() {
  return (
    <div role="status" aria-label="正在载入设置…" aria-busy="true" className="flex min-h-0 flex-1 flex-col">
      <span className="sr-only">正在载入设置…</span>
      <SettingsBodySkeleton />
    </div>
  );
}

export function DocumentRoutePending() {
  return <RouteShellSkeleton variant="document" label="正在载入文档…" />;
}

function RouterLocation({ render }: { render: (location: { pathname: string; searchStr: string }) => ReactNode }) {
  const pathname = useLocation({ select: location => location.pathname });
  const searchStr = useLocation({ select: location => location.searchStr });
  return render({ pathname, searchStr });
}

function SafeRouteLocation({ render }: { render: (location: { pathname: string; searchStr: string }) => ReactNode }) {
  const router = useRouter({ warn: false });
  if (router) return <RouterLocation render={render} />;
  return render({
    pathname: typeof window !== 'undefined' ? window.location.pathname : '/',
    searchStr: typeof window !== 'undefined' ? window.location.search : '',
  });
}

function resolveKnowledgePending(pathname: string) {
  if (pathname === '/all-docs') return <AllDocsRoutePending />;
  if (pathname.startsWith('/documents/')) return <DocumentRoutePending />;
  return <HomeRoutePending />;
}

export function KnowledgeRoutePending() {
  return <SafeRouteLocation render={({ pathname }) => resolveKnowledgePending(pathname)} />;
}

function resolveWorkspacePending(pathname: string, searchStr: string) {
  if (pathname.startsWith('/subscriptions')) return <RouteShellSkeleton variant="subscriptions" />;
  if (pathname.startsWith('/captures')) return <CapturesRoutePending />;
  if (pathname.startsWith('/agent')) return resolveAgentPending(searchStr);
  if (pathname.startsWith('/publishing')) return <BlogRoutePending />;
  if (pathname.startsWith('/settings')) return <SettingsRoutePending />;
  return resolveKnowledgePending(pathname);
}

export function WorkspaceRoutePending() {
  return <SafeRouteLocation render={({ pathname, searchStr }) => resolveWorkspacePending(pathname, searchStr)} />;
}

export function CapturesRoutePending() {
  return <RouteShellSkeleton variant="captures" label="正在载入收集箱…" />;
}

function resolveAgentPending(searchStr: string) {
  const hasConversation = Boolean(new URLSearchParams(searchStr).get('c'));
  return (
    <RouteShellSkeleton
      variant={hasConversation ? 'agent-conversation' : 'agent-hero'}
      label={hasConversation ? '正在载入对话…' : '正在载入 Agent…'}
    />
  );
}

export function AgentRoutePending() {
  return <SafeRouteLocation render={({ searchStr }) => resolveAgentPending(searchStr)} />;
}

export function BlogRoutePending() {
  return <RouteShellSkeleton variant="blog" label="正在载入博客…" />;
}

export function SettingsRoutePending() {
  return <RouteShellSkeleton variant="settings" label="正在载入设置…" />;
}

export function ToolRoutePending() {
  return (
    <main
      role="status"
      aria-label="正在载入扩展工具…"
      aria-busy="true"
      className="relative isolate grid min-h-dvh place-items-center bg-transparent px-4 py-8 text-da-ink"
    >
      <AtmosphereBackdrop variant="quiet" fixed={false} />
      <span className="sr-only">正在载入扩展工具…</span>
      <div className="da-glass-panel w-full max-w-md space-y-4 rounded-da-hero-panel p-6">
        <Skeleton className="h-5 w-32 rounded-full" />
        <Skeleton className="h-24 w-full rounded-da-tile bg-da-well" />
        <div className="flex justify-end gap-2">
          <Skeleton className="h-9 w-20 rounded-full bg-da-well" />
          <Skeleton className="h-9 w-24 rounded-full" />
        </div>
      </div>
    </main>
  );
}

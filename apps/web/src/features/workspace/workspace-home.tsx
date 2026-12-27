import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { GlassPanel } from '@dontsapp/ui/kit/glass-panel';
import { ListPanel } from '@dontsapp/ui/kit/list-row';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { RollingNumber } from '@dontsapp/ui/kit/rolling-number';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Skeleton } from '@dontsapp/ui/kit/skeleton';
import { TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { useQuery } from '@tanstack/react-query';
import { useRouter } from '@tanstack/react-router';
import {
  ChevronDown,
  ChevronRight,
  ChevronUp,
  FilePlus2,
  FileText,
  Image as ImageIcon,
  Inbox,
  Lightbulb,
  Link2,
  PenLine,
  Plus,
  Quote,
  Sparkles,
  Star,
  Upload,
} from 'lucide-react';
import { AnimatePresence, motion } from 'motion/react';
import { type MouseEvent, type RefObject, useMemo, useState } from 'react';
import { queryKeys } from '../../app/query-keys';
import { resolveAccountDisplayName, useAccountDisplayName, useAccountId } from '../auth/account-scope';
import { useAccountProfile } from '../auth/use-account-profile';
import { type CaptureApi, type CaptureCard, useCaptureApi } from '../captures/capture-api';
import { captureKindNames } from '../captures/listing/capture-filter-model';
import {
  type DocumentTreeItem,
  formatDocumentAncestorPath,
  formatRelativeDocumentDate,
} from '../documents/document-contract';
import { useDocumentDisplayTitle } from '../navigation/document-display-title';
import { type NavigationApi, useDocumentNavigation } from '../navigation/use-document-navigation';
import { WorkspaceActivity } from './workspace-activity';
import { useActivityClock } from './workspace-activity-date';

interface WorkspaceHomeProps {
  items: readonly DocumentTreeItem[];
  pending: boolean;
  error: Error | null;
  retry: () => void;
  creating: boolean;
  createError?: string | null | undefined;
  onCreate: () => void;
  onImport: () => void;
  importTrigger: RefObject<HTMLButtonElement | null>;
  onOpenDocument: (id: string) => void | Promise<void>;
  onPrefetchDocument?: ((id: string) => void) | undefined;
  onOpenCaptures: () => void;
  onOpenCapture?: ((id: string) => void) | undefined;
  onQuickCapture: () => void;
  navigationApi?: NavigationApi | undefined;
  captureApi?: Pick<CaptureApi, 'list' | 'getStats'> | undefined;
}

function capturePreviewText(card: CaptureCard) {
  const title = card.displayTitle?.trim() || card.title?.trim();
  const body = card.rawText?.trim();
  if (title && body && title !== body) return `${title} — ${body}`;
  return title || body || card.sourceUrl || '未命名收集';
}

function CaptureKindGlyph({ kind }: { kind: CaptureCard['kind'] }) {
  const Icon =
    kind === 'link'
      ? Link2
      : kind === 'quote'
        ? Quote
        : kind === 'image'
          ? ImageIcon
          : kind === 'note'
            ? Lightbulb
            : Inbox;
  return <Icon size={18} aria-hidden="true" className="shrink-0" />;
}

// 窄列让标题独占第一行，时间和路径共用第二行。以列表实际宽度适配分栏和手机。
const previewRow =
  '@max-[400px]/preview:grid @max-[400px]/preview:grid-cols-[24px_minmax(0,1fr)_auto] @max-[400px]/preview:gap-x-2 @max-[400px]/preview:gap-y-0 @max-[400px]/preview:px-3.5';
const previewIcon =
  'flex w-[30px] shrink-0 items-center justify-center @max-[400px]/preview:row-span-2 @max-[400px]/preview:w-6';
const previewTitle =
  'block truncate text-[15px] leading-snug text-da-ink sm:text-[16px] @max-[400px]/preview:col-span-2';
const previewArrow = 'shrink-0 text-da-ink-3 @max-[400px]/preview:hidden';

export function WorkspaceHome({
  items,
  pending,
  error,
  retry,
  creating,
  createError,
  onCreate,
  onImport,
  importTrigger,
  onOpenDocument,
  onPrefetchDocument,
  onOpenCaptures,
  onOpenCapture,
  onQuickCapture,
  navigationApi,
  captureApi,
}: WorkspaceHomeProps) {
  const defaultCaptureApi = useCaptureApi();
  const router = useRouter({ warn: false });
  const accountId = useAccountId();
  const cachedDisplayName = useAccountDisplayName();
  const accountProfile = useAccountProfile({ enabled: Boolean(accountId) });
  const greetingName =
    resolveAccountDisplayName(accountProfile.data?.displayName, accountProfile.data?.email) ?? cachedDisplayName;
  const activityClock = useActivityClock();
  const workspaceId = accountId ?? items[0]?.ownerId;
  const displayTitle = useDocumentDisplayTitle();
  const navigation = useDocumentNavigation(workspaceId, true, navigationApi);
  const resolvedCaptureApi = captureApi ?? defaultCaptureApi;
  const capturesEnabled = Boolean(captureApi !== undefined || workspaceId);

  const captureStatsQuery = useQuery({
    queryKey: queryKeys.captures.stats,
    queryFn: ({ signal }) => resolvedCaptureApi.getStats(signal),
    enabled: capturesEnabled,
    staleTime: 30_000,
    retry: false,
  });

  const recentCapturesQuery = useQuery({
    queryKey: queryKeys.captures.recent(3),
    queryFn: ({ signal }) => resolvedCaptureApi.list({ view: 'recent', limit: 3 }, signal),
    enabled: capturesEnabled,
    staleTime: 30_000,
    retry: false,
  });

  const itemsById = useMemo(() => new Map(items.map(item => [item.id, item])), [items]);
  const recent = navigation.recent.filter(item => itemsById.has(item.documentId));
  const favorites = useMemo(
    () => navigation.favorites.filter(item => itemsById.has(item.documentId)),
    [navigation.favorites, itemsById],
  );
  const reduced = usePrefersReducedMotion();
  const [selection, setSelection] = useState<'recent' | 'favorites'>();
  const [limitState, setLimitState] = useState({ limit: 3, base: 3 });
  const limit = limitState.limit;
  const showFavorites = favorites.length > 0 && (selection === 'favorites' || (!selection && !recent.length));
  const pages = showFavorites ? favorites : recent;
  const more = pages.length - limit;
  const pageName = showFavorites ? '星标页面' : '继续写作';
  const recentCaptures = (recentCapturesQuery.data?.items ?? []).slice(0, 3);
  const captureTotal = captureStatsQuery.data?.total;

  const now = new Date();
  const greeting = now.getHours() < 12 ? '早上好' : now.getHours() < 18 ? '下午好' : '晚上好';
  const date = `${now.getMonth() + 1} 月 ${now.getDate()} 日 · ${now.toLocaleDateString('zh-CN', { weekday: 'long' })}`;

  const navigateWithLink = (event: MouseEvent<HTMLAnchorElement>, target: string, fallback?: () => void) => {
    if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    if (fallback) {
      fallback();
      return;
    }
    if (router) {
      void router.navigate({ to: target as never });
    } else if (typeof window !== 'undefined') {
      window.location.assign(target);
    }
  };

  const quickTileClass =
    'group flex min-h-[68px] w-full cursor-pointer flex-col items-center justify-center gap-1.5 rounded-da-tile border border-da-hairline bg-da-surface px-1 py-2.5 text-center font-da-ui text-[13px] font-medium text-da-ink no-underline outline-none transition-[transform,background-color,border-color] duration-(--da-dur-fast) hover:border-da-control hover:bg-da-well active:scale-[0.98] motion-reduce:active:scale-100 focus-visible:ring-[3px] focus-visible:ring-da-ring disabled:pointer-events-none disabled:opacity-50 sm:min-h-[60px] sm:flex-row sm:justify-start sm:gap-2.5 sm:px-3 sm:py-3 sm:text-[14px]';

  return (
    <TooltipProvider>
      <div className="mx-auto box-border grid w-full max-w-[1024px] gap-6 px-4 pt-4 pb-16 font-da-ui text-da-ink sm:px-6 lg:gap-7 lg:pt-8">
        <header className="flex min-w-0 items-baseline justify-between gap-3 px-1">
          <h1
            className="m-0 min-w-0 truncate text-[21px] leading-snug font-semibold text-da-ink sm:text-[26px]"
            title={greetingName}
          >
            {greeting}
            {greetingName ? `，${greetingName}` : ''}
          </h1>
          <p className="m-0 shrink-0 text-[12px] text-da-ink-2 sm:text-[14px]">{date}</p>
        </header>

        {createError && (
          <p role="alert" className="m-0 text-[13px] text-da-danger">
            {createError}
          </p>
        )}

        <div
          className="grid min-w-0 grid-cols-4 gap-2 max-[340px]:grid-cols-2 sm:gap-3"
          role="group"
          aria-label="快捷操作"
        >
          <button
            type="button"
            aria-label={creating ? '正在创建…' : undefined}
            disabled={creating}
            aria-busy={creating}
            onClick={onCreate}
            className={quickTileClass}
          >
            <FilePlus2
              size={18}
              aria-hidden="true"
              className="shrink-0 sm:box-content sm:rounded-da-ribbon sm:p-2 sm:bg-da-accent-soft text-da-accent-fg max-sm:bg-transparent"
            />
            <span>新建页面</span>
          </button>
          <button
            type="button"
            onClick={event => {
              event.currentTarget.focus({ preventScroll: true });
              onQuickCapture();
            }}
            className={quickTileClass}
          >
            <PenLine
              size={18}
              aria-hidden="true"
              className="shrink-0 sm:box-content sm:rounded-da-ribbon sm:p-2 sm:bg-da-well text-da-ink-2 group-hover:bg-da-surface max-sm:bg-transparent"
            />
            <span>随手记</span>
          </button>
          <button
            ref={importTrigger}
            title="导入 Markdown、HTML 或 ZIP"
            type="button"
            onClick={onImport}
            className={quickTileClass}
          >
            <Upload
              size={18}
              aria-hidden="true"
              className="shrink-0 sm:box-content sm:rounded-da-ribbon sm:p-2 sm:bg-da-well text-da-ink-2 group-hover:bg-da-surface max-sm:bg-transparent"
            />
            <span>导入文件</span>
          </button>
          <a href="/agent" onClick={event => navigateWithLink(event, '/agent')} className={quickTileClass}>
            <Sparkles
              size={18}
              aria-hidden="true"
              className="shrink-0 sm:box-content sm:rounded-da-ribbon sm:p-2 sm:bg-da-well text-da-ink-2 group-hover:bg-da-surface max-sm:bg-transparent"
            />
            <span>问 Agent</span>
          </a>
        </div>

        <div className="grid min-w-0 gap-5 lg:grid-cols-2 lg:gap-6">
          <section className="@container/preview flex min-w-0 flex-col" aria-labelledby="workspace-recent-heading">
            <div className="mb-2 flex min-h-9 flex-wrap items-center justify-between gap-1 px-1">
              <h2
                id="workspace-recent-heading"
                className={favorites.length ? 'sr-only' : 'm-0 text-[15px] font-semibold text-da-ink-2'}
              >
                继续写作
              </h2>
              {favorites.length > 0 && (
                <Segmented<'recent' | 'favorites'>
                  aria-label="选择页面列表"
                  value={showFavorites ? 'favorites' : 'recent'}
                  onValueChange={next => {
                    setSelection(next);
                    setLimitState({ limit: 3, base: 3 });
                  }}
                  options={[
                    { value: 'recent', label: '继续写作' },
                    { value: 'favorites', label: '星标页面' },
                  ]}
                />
              )}
              <a
                href="/all-docs"
                title={!pending && !error ? `共 ${items.length} 篇` : undefined}
                onClick={event => navigateWithLink(event, '/all-docs')}
                className="inline-flex min-h-9 items-center gap-0.5 rounded-da-ribbon px-1 py-0.5 text-[13px] font-medium text-da-ink-2 no-underline transition-colors hover:text-da-ink focus-visible:outline-hidden focus-visible:ring-[3px] focus-visible:ring-da-ring"
              >
                全部页面
                <ChevronRight size={14} aria-hidden="true" className="text-da-ink-3" />
              </a>
            </div>
            {pending || navigation.isLoading ? (
              <ListPanel role="status" aria-label="正在加载继续写作" aria-busy="true" className="flex flex-1 flex-col">
                {[0, 1, 2].map(row => (
                  <div
                    key={row}
                    className="relative flex min-h-[66px] items-center gap-3 px-[18px] py-2.5 after:pointer-events-none after:absolute after:right-0 after:bottom-0 after:left-[60px] after:h-[0.5px] after:bg-da-hairline after:content-[''] last:after:hidden"
                  >
                    <Skeleton className="size-5 shrink-0 rounded-full bg-da-well" />
                    <div className="min-w-0 flex-1 space-y-2">
                      <Skeleton className={cn('h-3.5 rounded-full', row % 2 === 0 ? 'w-3/5' : 'w-2/5')} />
                      <Skeleton className="h-2.5 w-1/4 rounded-full bg-da-well" />
                    </div>
                    <Skeleton className="h-3 w-12 shrink-0 rounded-full bg-da-well" />
                  </div>
                ))}
              </ListPanel>
            ) : error ? (
              <GlassPanel role="alert" radius="panel" className="flex-1 p-5">
                <p className="mt-0 mb-3 text-[14px] text-da-danger">工作区页面暂时无法加载。</p>
                <Button variant="secondary" onClick={retry}>
                  重试加载页面
                </Button>
              </GlassPanel>
            ) : navigation.error ? (
              <GlassPanel role="alert" radius="panel" className="flex-1 p-5">
                <p className="mt-0 mb-3 text-[14px] text-da-danger">最近访问暂时无法加载。</p>
                <Button variant="secondary" onClick={navigation.retry}>
                  重试最近访问
                </Button>
              </GlassPanel>
            ) : pages.length === 0 ? (
              <GlassPanel radius="panel" className="flex-1 p-5">
                {items.length > 0 ? (
                  <p className="m-0 text-[14px] text-da-ink-2">还没有最近访问的页面</p>
                ) : (
                  <>
                    <h3 className="mt-0 mb-3 text-[15px] font-semibold text-da-ink">还没有页面</h3>
                    {!creating && (
                      <Button variant="primary" disabled={creating} aria-busy={creating} onClick={onCreate}>
                        <Plus size={15} aria-hidden="true" />
                        新建页面
                      </Button>
                    )}
                  </>
                )}
              </GlassPanel>
            ) : (
              <ListPanel className="flex flex-1 flex-col">
                <AnimatePresence initial={false}>
                  <motion.div
                    key={showFavorites ? 'favorites' : 'recent'}
                    layout="position"
                    initial={reduced ? false : { opacity: 0, y: 4 }}
                    animate={{ opacity: 1, y: 0 }}
                    transition={reduced ? { duration: 0 } : DA_SPRINGS.fluid}
                    className="flex flex-1 flex-col"
                  >
                    <ul
                      id="workspace-home-pages"
                      aria-label={pageName}
                      className="m-0 grid flex-1 list-none grid-cols-1 content-start p-0"
                    >
                      {pages.slice(0, limit).map((item, index) => {
                        const isLatest = !showFavorites && index === 0;
                        const Icon = showFavorites ? Star : FileText;
                        const time = item.visitedAt ?? item.updatedAt;
                        const timeLabel = item.visitedAt ? '最近访问' : '最后更新';
                        const relativeTime = formatRelativeDocumentDate(time, now);
                        const isNewExpand = index >= limitState.base;
                        const staggerIndex = Math.min(5, Math.max(0, index - limitState.base));
                        return (
                          <li
                            key={item.documentId}
                            className="relative after:pointer-events-none after:absolute after:right-0 after:bottom-0 after:left-[60px] after:h-[0.5px] after:bg-da-hairline after:content-[''] last:after:hidden"
                          >
                            <motion.div
                              layout="position"
                              initial={reduced || !isNewExpand ? false : { opacity: 0, y: 6 }}
                              animate={{ opacity: 1, y: 0 }}
                              transition={
                                reduced
                                  ? { duration: 0 }
                                  : {
                                      ...DA_SPRINGS.fluid,
                                      ...(isNewExpand ? { delay: staggerIndex * 0.02 } : {}),
                                    }
                              }
                            >
                              <button
                                type="button"
                                onMouseEnter={() => onPrefetchDocument?.(item.documentId)}
                                onPointerDown={() => onPrefetchDocument?.(item.documentId)}
                                onFocus={() => onPrefetchDocument?.(item.documentId)}
                                onClick={() => void onOpenDocument(item.documentId)}
                                className={cn(
                                  'group flex min-h-[66px] w-full cursor-pointer items-center gap-3 border-0 bg-transparent px-[18px] py-2.5 text-left text-da-ink transition-[background-color,opacity] duration-(--da-dur-fast) hover:bg-da-hover active:opacity-70 focus-visible:outline-hidden focus-visible:ring-[3px] focus-visible:ring-inset focus-visible:ring-da-ring',
                                  previewRow,
                                )}
                              >
                                <span
                                  aria-hidden="true"
                                  className={cn(previewIcon, isLatest ? 'text-da-accent-fg' : 'text-da-ink-2')}
                                >
                                  <Icon size={18} aria-hidden="true" />
                                </span>
                                <span className="min-w-0 flex-1 @max-[400px]/preview:contents">
                                  <span className={cn(previewTitle, isLatest ? 'font-semibold' : 'font-normal')}>
                                    {displayTitle(item.documentId, item.title, item.previewText ?? '', workspaceId)}
                                  </span>
                                  <span
                                    className={cn(
                                      'mt-0.5 block truncate text-[13px] leading-snug sm:text-[14px]',
                                      isLatest ? 'text-da-accent-fg' : 'text-da-ink-2',
                                    )}
                                  >
                                    {formatDocumentAncestorPath(
                                      itemsById,
                                      item.documentId,
                                      parent =>
                                        displayTitle(parent.id, parent.title, parent.previewText ?? '', workspaceId),
                                      '个人空间',
                                    )}
                                  </span>
                                </span>
                                <time
                                  dateTime={time}
                                  aria-label={`${timeLabel} ${relativeTime}`}
                                  title={`${timeLabel} ${relativeTime}`}
                                  className={cn(
                                    'da-tabular shrink-0 text-[13px] @max-[400px]/preview:text-[12px] sm:text-[14px]',
                                    isLatest ? 'font-medium text-da-ink-2' : 'font-normal text-da-ink-2',
                                  )}
                                >
                                  {relativeTime}
                                </time>
                                <ChevronRight
                                  size={14}
                                  strokeWidth={2.25}
                                  aria-hidden="true"
                                  className={previewArrow}
                                />
                              </button>
                            </motion.div>
                          </li>
                        );
                      })}
                    </ul>
                  </motion.div>
                </AnimatePresence>
                {pages.length > 3 && (
                  <motion.div
                    layout="position"
                    transition={reduced ? { duration: 0 } : DA_SPRINGS.fluid}
                    className="mt-auto flex items-center justify-center gap-2 border-0 border-t-[0.5px] border-solid border-da-hairline text-da-ink-2"
                  >
                    {more > 0 && (
                      <Button
                        variant="ghost"
                        aria-controls="workspace-home-pages"
                        onClick={() => setLimitState(cur => ({ limit: cur.limit + 20, base: cur.limit }))}
                      >
                        <ChevronDown size={14} aria-hidden="true" />
                        {more > 20 ? '再看 20 篇' : `展开其余 ${more} 篇`}
                      </Button>
                    )}
                    {limit > 3 && (
                      <Button
                        variant="ghost"
                        aria-controls="workspace-home-pages"
                        onClick={() => setLimitState({ limit: 3, base: 3 })}
                      >
                        <ChevronUp size={14} aria-hidden="true" />
                        收起列表
                      </Button>
                    )}
                  </motion.div>
                )}
              </ListPanel>
            )}
          </section>

          <section className="@container/preview flex min-w-0 flex-col" aria-labelledby="workspace-captures-heading">
            <div className="mb-2 flex min-h-9 flex-wrap items-center justify-between gap-1 px-1">
              <div className="flex items-baseline gap-2">
                <h2 id="workspace-captures-heading" className="m-0 text-[15px] font-semibold text-da-ink-2">
                  最近收集
                </h2>
                {typeof captureTotal === 'number' && captureTotal > 0 ? (
                  <RollingNumber
                    value={captureTotal}
                    suffix=" 条"
                    locales="zh-CN"
                    className="text-[13px] font-medium text-da-ink-2"
                  />
                ) : null}
              </div>
              <a
                href="/captures"
                onClick={event => navigateWithLink(event, '/captures', onOpenCaptures)}
                className="inline-flex min-h-9 items-center gap-0.5 rounded-da-ribbon px-1 py-0.5 text-[13px] font-medium text-da-ink-2 no-underline transition-colors hover:text-da-ink focus-visible:outline-hidden focus-visible:ring-[3px] focus-visible:ring-da-ring"
              >
                进入收集箱
                <ChevronRight size={14} aria-hidden="true" className="text-da-ink-3" />
              </a>
            </div>
            {recentCapturesQuery.isPending && (capturesEnabled || pending) ? (
              <ListPanel role="status" aria-label="正在加载最近收集" aria-busy="true" className="flex flex-1 flex-col">
                {[0, 1, 2].map(row => (
                  <div
                    key={row}
                    className="relative flex min-h-[66px] items-center gap-3 px-[18px] py-2.5 after:pointer-events-none after:absolute after:right-0 after:bottom-0 after:left-[60px] after:h-[0.5px] after:bg-da-hairline after:content-[''] last:after:hidden"
                  >
                    <Skeleton className="size-5 shrink-0 rounded-full bg-da-well" />
                    <div className="min-w-0 flex-1 space-y-2">
                      <Skeleton className="h-3.5 w-4/5 rounded-full" />
                      <Skeleton className="h-2.5 w-1/3 rounded-full bg-da-well" />
                    </div>
                  </div>
                ))}
              </ListPanel>
            ) : recentCapturesQuery.isError && recentCapturesQuery.data === undefined ? (
              <GlassPanel role="alert" radius="panel" className="flex-1 p-5">
                <p className="mt-0 mb-3 text-[14px] text-da-danger">最近收集暂时无法加载。</p>
                <Button variant="secondary" onClick={() => void recentCapturesQuery.refetch()}>
                  重试加载收集
                </Button>
              </GlassPanel>
            ) : recentCaptures.length > 0 ? (
              <ListPanel className="flex flex-1 flex-col">
                <div className="flex flex-1 flex-col [&>a]:flex-1">
                  {recentCaptures.map(card => (
                    <a
                      key={card.id}
                      href={`/captures/${card.id}`}
                      data-capture-kind={card.kind}
                      onClick={event =>
                        navigateWithLink(
                          event,
                          `/captures/${card.id}`,
                          onOpenCapture ? () => onOpenCapture(card.id) : undefined,
                        )
                      }
                      className={cn(
                        "group relative flex min-h-[66px] min-w-0 items-center gap-3 bg-transparent px-[18px] py-2.5 text-left text-da-ink no-underline transition-[background-color,opacity] duration-(--da-dur-fast) hover:bg-da-hover active:opacity-70 focus-visible:outline-hidden focus-visible:ring-[3px] focus-visible:ring-inset focus-visible:ring-da-ring after:pointer-events-none after:absolute after:right-0 after:bottom-0 after:left-[60px] after:h-[0.5px] after:bg-da-hairline after:content-[''] last:after:hidden",
                        previewRow,
                      )}
                    >
                      <span aria-hidden="true" className={cn(previewIcon, 'text-da-ink-2')}>
                        <CaptureKindGlyph kind={card.kind} />
                      </span>
                      <div className="min-w-0 flex-1 @max-[400px]/preview:contents">
                        <p className={cn('m-0 font-normal', previewTitle)}>{capturePreviewText(card)}</p>
                        <div className="mt-0.5 flex min-w-0 items-center gap-1.5 text-[13px] text-da-ink-2">
                          <span
                            aria-hidden="true"
                            className={cn(
                              'size-1.5 shrink-0 rounded-full',
                              card.kind === 'quote' ? 'bg-da-accent' : 'bg-da-ink-3',
                            )}
                          />
                          <span className="truncate">{card.sourceHostname?.trim() || captureKindNames[card.kind]}</span>
                          {card.tags.slice(0, 2).map(tag => (
                            <span
                              key={tag.name}
                              className="truncate rounded-da-ribbon border-[0.5px] border-da-hairline/70 bg-da-well px-2 py-0.5 text-[11px] font-medium text-da-ink/80"
                            >
                              #{tag.name}
                            </span>
                          ))}
                        </div>
                      </div>
                      <time
                        dateTime={card.createdAt}
                        className="da-tabular shrink-0 text-[13px] @max-[400px]/preview:text-[12px] text-da-ink-2 sm:text-[14px]"
                      >
                        {formatRelativeDocumentDate(card.createdAt, now)}
                      </time>
                      <ChevronRight aria-hidden="true" size={14} strokeWidth={2.25} className={previewArrow} />
                    </a>
                  ))}
                </div>
              </ListPanel>
            ) : (
              <GlassPanel
                radius="panel"
                className="flex flex-1 items-center gap-3 px-[18px] py-4 text-[14px] text-da-ink-2"
              >
                <Inbox size={18} className="shrink-0 text-da-ink-2" aria-hidden="true" />
                <span>暂无收集卡片，点「随手记」记录第一条。</span>
              </GlassPanel>
            )}
          </section>
        </div>
        {accountId && <WorkspaceActivity accountId={accountId} clock={activityClock} key={accountId} />}
      </div>
    </TooltipProvider>
  );
}

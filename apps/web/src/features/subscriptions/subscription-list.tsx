import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { Input } from '@dontsapp/ui/kit/input';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Tooltip } from '@dontsapp/ui/kit/tooltip';
import {
  ChevronDown,
  Circle,
  CircleCheck,
  Ellipsis,
  FileUp,
  Inbox,
  Plus,
  RefreshCw,
  Rss,
  Search,
  Settings2,
  Star,
  X,
} from 'lucide-react';
import { type ReactNode, useEffect, useRef, useState } from 'react';
import { EmptyState } from '../../ui/empty-state';
import { formatDateTimeMediumShort, formatLocalTimeHm } from '../../ui/format-utils';
import { InlineNotice } from '../../ui/inline-notice';
import { LoadingPlaceholder } from '../../ui/loading-placeholder';
import { useShellSidebarButton } from '../shell/app-shell';
import type { SubscriptionEntry } from './subscription-api';
import { useSubscriptionListPosition } from './subscription-list-position';
import { type SubscriptionView, subscriptionViewLabels } from './subscription-location';

const listDate = new Intl.DateTimeFormat('zh-CN', { month: 'numeric', day: 'numeric' });

export function SubscriptionTime({
  publishedAt,
  discoveredAt,
  full = false,
}: {
  publishedAt: string | null;
  discoveredAt: string;
  full?: boolean;
}) {
  const timestamp = publishedAt ?? discoveredAt;
  const date = new Date(timestamp);
  if (Number.isNaN(date.getTime())) return null;
  const today = new Date().toDateString() === date.toDateString();
  const formattedFull = formatDateTimeMediumShort(date);
  const label = full ? formattedFull : today ? formatLocalTimeHm(timestamp) : listDate.format(date);
  const title = `${publishedAt ? '发布于' : '发现于'} ${formattedFull}`;
  return (
    <time className="da-tabular" dateTime={timestamp} title={title}>
      {publishedAt ? '' : '发现 '}
      {label}
    </time>
  );
}

interface ListProps {
  entries: readonly SubscriptionEntry[];
  hidden: boolean;
  selectedId?: string | undefined;
  scopeKey?: string | undefined;
  showAddButton?: boolean | undefined;
  title: string;
  view: SubscriptionView;
  searchQuery?: string | undefined;
  unreadCount?: number | undefined;
  archived?: boolean | undefined;
  arrivals: number;
  firstRun: boolean;
  loading: boolean;
  refreshing: boolean;
  hasNext: boolean;
  loadingMore: boolean;
  syncing: boolean;
  error?: string | undefined;
  sourceStatus?: ReactNode;
  receipt?: ReactNode;
  onOpen: (id: string) => void;
  onView: (view: SubscriptionView) => void;
  onSearchChange?: ((query: string) => void) | undefined;
  onToggleRead?: ((entry: SubscriptionEntry) => void) | undefined;
  onToggleStar?: ((entry: SubscriptionEntry) => void) | undefined;
  onSources: () => void;
  onAdd: (url?: string) => void;
  onManage: () => void;
  onImportOpml?: (() => void) | undefined;
  onRefresh: () => void;
  onReadBatch: () => void;
  onShowArrivals: () => void;
  onLoadMore: () => void;
  onRetry: () => void;
  sidebarButton?: ReactNode;
}

export function SubscriptionList(props: ListProps) {
  const list = useRef<HTMLDivElement>(null);
  const spacer = useRef<HTMLDivElement>(null);
  const initialUrl = useRef<HTMLInputElement>(null);
  const [draftQuery, setDraftQuery] = useState(props.searchQuery ?? '');
  const hasShellSidebarButton = Boolean(useShellSidebarButton());
  const showAddButton = props.showAddButton ?? hasShellSidebarButton;
  const remember = useSubscriptionListPosition(
    list,
    spacer,
    props.entries,
    props.hidden,
    props.selectedId,
    props.scopeKey,
  );

  useEffect(() => {
    setDraftQuery(props.searchQuery ?? '');
  }, [props.searchQuery]);

  useEffect(() => {
    if (!props.onSearchChange) return;
    const trimmed = draftQuery.trim();
    if (trimmed === (props.searchQuery ?? '')) return;
    const timer = globalThis.setTimeout(() => props.onSearchChange?.(trimmed), 280);
    return () => globalThis.clearTimeout(timer);
  }, [draftQuery, props.onSearchChange, props.searchQuery]);

  const handleScroll = () => {
    remember();
    const el = list.current;
    if (!el || !props.hasNext || props.loadingMore || props.loading) return;
    if (el.scrollHeight - el.scrollTop - el.clientHeight < 220) {
      props.onLoadMore();
    }
  };

  return (
    <section
      hidden={props.hidden}
      className="da-glass-panel flex min-h-0 min-w-0 flex-col overflow-hidden rounded-da-panel [&[hidden]]:hidden"
      aria-label="订阅文章"
    >
      <div className="grid gap-2 px-3.5 py-3">
        <div className="flex min-w-0 items-center gap-1 max-md:[&>button]:min-h-11 max-md:[&>button]:min-w-11">
          {props.sidebarButton}
          <h1 className="m-0 min-w-0 flex-1 leading-tight">
            <Button
              size="lg"
              variant="ghost"
              className="max-w-full min-w-0 gap-1.5 rounded-full px-2 text-left text-lg max-[360px]:px-0 max-[360px]:text-base font-semibold pointer-coarse:min-h-11"
              onClick={props.onSources}
              aria-label={`切换来源，当前${props.title}`}
            >
              <span className="truncate">{props.title}</span>
              <ChevronDown size={15} className="shrink-0 text-da-ink-2" aria-hidden="true" />
            </Button>
          </h1>
          {showAddButton && !props.firstRun && (
            <Tooltip content="添加订阅">
              <IconButton
                size="lg"
                label="添加订阅"
                icon={<Plus size={18} aria-hidden="true" />}
                onClick={() => props.onAdd()}
              />
            </Tooltip>
          )}
          {!props.archived && (
            <Tooltip content="检查更新">
              <IconButton
                size="lg"
                label="检查更新"
                className="max-[360px]:hidden"
                icon={<RefreshCw size={17} aria-hidden="true" />}
                busy={props.refreshing}
                onClick={props.onRefresh}
              />
            </Tooltip>
          )}
          <DropdownMenu>
            <Tooltip content="订阅列表操作">
              <span className="inline-flex">
                <DropdownMenuTrigger asChild>
                  <IconButton
                    data-subscription-menu=""
                    size="lg"
                    label="订阅列表操作"
                    icon={<Ellipsis size={18} aria-hidden="true" />}
                  />
                </DropdownMenuTrigger>
              </span>
            </Tooltip>
            <DropdownMenuContent align="end">
              <DropdownMenuItem onSelect={() => props.onAdd()}>
                <Plus aria-hidden="true" />
                添加订阅
              </DropdownMenuItem>
              {!props.archived && (
                <DropdownMenuItem
                  className="min-[360px]:hidden"
                  disabled={props.refreshing}
                  onSelect={() => props.onRefresh()}
                >
                  <RefreshCw aria-hidden="true" />
                  检查更新
                </DropdownMenuItem>
              )}
              <DropdownMenuItem onSelect={props.onManage}>
                <Settings2 aria-hidden="true" />
                管理订阅
              </DropdownMenuItem>
              {props.onImportOpml && (
                <DropdownMenuItem onSelect={props.onImportOpml}>
                  <FileUp aria-hidden="true" />
                  导入 / 导出 OPML
                </DropdownMenuItem>
              )}
              <DropdownMenuSeparator />
              <DropdownMenuItem disabled={props.firstRun} onSelect={props.onReadBatch}>
                <CircleCheck aria-hidden="true" />
                全部标为已读
              </DropdownMenuItem>
            </DropdownMenuContent>
          </DropdownMenu>
        </div>
        <Segmented
          aria-label="阅读状态"
          fullWidth
          className="[&>button]:min-w-0 [&>button]:px-1 pointer-coarse:[&>button]:h-11"
          value={props.view}
          onValueChange={props.onView}
          options={(Object.keys(subscriptionViewLabels) as SubscriptionView[]).map(view => ({
            value: view,
            label:
              view === 'unread' && !props.archived && props.unreadCount
                ? `${subscriptionViewLabels[view]} ${props.unreadCount}`
                : subscriptionViewLabels[view],
          }))}
        />
        {!props.firstRun && props.onSearchChange && (
          <div className="relative flex items-center">
            <Search size={14} className="pointer-events-none absolute left-3 text-da-ink-2" aria-hidden="true" />
            <Input
              type="search"
              aria-label="搜索订阅文章"
              placeholder="搜索标题、作者或来源…"
              value={draftQuery}
              onChange={event => setDraftQuery(event.currentTarget.value)}
              className="h-8.5 rounded-full pr-8 pl-8 text-xs"
            />
            {draftQuery && (
              <IconButton
                size="sm"
                label="清除搜索"
                className="absolute right-1 size-7"
                icon={<X size={13} aria-hidden="true" />}
                onClick={() => {
                  setDraftQuery('');
                  props.onSearchChange?.('');
                }}
              />
            )}
          </div>
        )}
        {props.sourceStatus}
        {props.receipt}
        {props.arrivals > 0 && (
          <Button variant="secondary" className="min-h-9" onClick={props.onShowArrivals}>
            有新文章 · 查看 {props.arrivals} 篇
          </Button>
        )}
      </div>
      <div
        ref={list}
        onScroll={handleScroll}
        tabIndex={-1}
        data-subscription-scroll="list"
        className={cn(
          'min-h-0 min-w-0 flex-1 overflow-auto overscroll-contain px-2 outline-none [overflow-anchor:none] [scrollbar-width:thin]',
          props.firstRun && 'flex flex-col',
        )}
        aria-busy={props.syncing}
      >
        {props.error && (
          <div className="px-2 py-2">
            <InlineNotice
              tone="error"
              action={
                <Button onClick={props.onRetry} size="sm">
                  重试
                </Button>
              }
            >
              {props.error}
            </InlineNotice>
          </div>
        )}
        {props.loading && (
          <div className="px-2">
            <LoadingPlaceholder list label="正在读取订阅…" />
          </div>
        )}
        {!props.loading && props.firstRun && (
          <form
            className="mx-auto my-auto grid w-full max-w-md justify-items-start gap-3 px-4 py-[clamp(1.5rem,6vw,3.5rem)] text-da-ink"
            onSubmit={event => {
              event.preventDefault();
              props.onAdd(initialUrl.current?.value);
            }}
          >
            <Rss size={28} className="text-da-amber" aria-hidden="true" />
            <h2 className="m-0 text-xl font-semibold">添加你的第一个订阅</h2>
            <p className="m-0 text-sm text-da-ink-2">输入博客域名、网页、RSS、Atom 或 JSON Feed 地址。</p>
            <Input
              ref={initialUrl}
              className="h-10"
              name="url"
              aria-label="订阅网址"
              placeholder="example.com 或 https://example.com/feed"
              spellCheck={false}
              autoCapitalize="none"
              inputMode="url"
            />
            <div className="flex flex-wrap items-center gap-2">
              <Button type="submit" variant="primary" size="lg">
                添加订阅
              </Button>
              {props.onImportOpml && (
                <Button type="button" variant="secondary" size="lg" onClick={props.onImportOpml}>
                  <FileUp size={15} aria-hidden="true" />
                  导入 OPML
                </Button>
              )}
            </div>
          </form>
        )}
        {!props.loading && !props.firstRun && !props.error && !props.entries.length && props.arrivals === 0 && (
          <EmptyState
            icon={
              props.searchQuery ? (
                <Search size={28} />
              ) : props.view === 'unread' ? (
                <CircleCheck size={28} />
              ) : props.view === 'starred' ? (
                <Star size={28} />
              ) : (
                <Rss size={28} />
              )
            }
            action={
              props.searchQuery ? (
                <Button
                  onClick={() => {
                    setDraftQuery('');
                    props.onSearchChange?.('');
                  }}
                  size="sm"
                >
                  清除搜索
                </Button>
              ) : props.view === 'unread' ? (
                <Button onClick={() => props.onView('all')} size="sm">
                  查看全部
                </Button>
              ) : undefined
            }
          >
            {props.searchQuery
              ? `没有找到包含「${props.searchQuery}」的文章。`
              : props.view === 'unread'
                ? '未读文章已读完。'
                : props.view === 'starred'
                  ? '还没有星标文章。'
                  : '这里还没有文章。'}
          </EmptyState>
        )}
        <div role="list" aria-label="文章列表" className="flex flex-col">
          {props.entries.map((entry, index) => (
            <div key={entry.id} role="listitem" className="group/item relative">
              <button
                type="button"
                className="grid box-border w-full min-w-0 cursor-pointer gap-1 rounded-da-tile border-0 bg-transparent px-3 py-3.5 text-start font-da-ui text-da-ink transition-[background-color,opacity] duration-(--da-dur-fast) hover:bg-da-well/45 active:opacity-70 motion-reduce:active:opacity-100 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-da-amber aria-[current=true]:bg-da-well"
                data-subscription-row={entry.id}
                aria-current={props.selectedId === entry.id ? 'true' : undefined}
                aria-label={`${entry.title}，${entry.read ? '已读' : '未读'}${entry.starred ? '，已加星标' : ''}`}
                onClick={() => {
                  remember();
                  props.onOpen(entry.id);
                }}
              >
                <span className="flex min-w-0 items-center gap-1.5 font-da-ui text-xs text-da-ink-2 [&>time]:shrink-0">
                  {!entry.read && <span className="size-1.5 shrink-0 rounded-full bg-da-amber" aria-hidden="true" />}
                  <span className="me-auto truncate">{entry.sourceTitle}</span>
                  {entry.contentKind && entry.contentKind !== 'body' && (
                    <span className="shrink-0 rounded-full bg-da-well px-1.5 py-0.25 text-[10px] text-da-ink-2">
                      {entry.contentKind === 'summary' ? '摘要' : '链接'}
                    </span>
                  )}
                  {entry.captureId && (
                    <Inbox
                      size={12}
                      className={cn('shrink-0', entry.captureTrashed ? 'text-da-ink-2/60' : 'text-da-ink-2')}
                      aria-hidden="true"
                    />
                  )}
                  {entry.starred && (
                    <Star className="shrink-0 text-da-amber" size={13} fill="currentColor" aria-hidden="true" />
                  )}
                  <SubscriptionTime publishedAt={entry.publishedAt} discoveredAt={entry.discoveredAt} />
                </span>
                <span
                  className={cn(
                    /^https?:\/\//i.test(entry.title.trim()) ||
                      (!/\s/.test(entry.title.trim()) && entry.title.length > 28)
                      ? 'line-clamp-2 break-all text-[0.91rem] leading-[1.42]'
                      : 'line-clamp-3 wrap-anywhere text-[0.91rem] leading-[1.42]',
                    !entry.read && 'font-semibold',
                  )}
                >
                  {entry.title}
                </span>
                {entry.preview && <span className="truncate text-[0.79rem] text-da-ink-2">{entry.preview}</span>}
              </button>
              {(props.onToggleRead || props.onToggleStar) && (
                <div className="pointer-events-none absolute top-2 right-2 flex items-center gap-0.5 rounded-full bg-da-reading-surface-solid/95 p-0.5 opacity-0 shadow-xs ring-1 ring-da-hairline/70 transition-opacity group-hover/item:pointer-events-auto group-hover/item:opacity-100 group-focus-within/item:pointer-events-auto group-focus-within/item:opacity-100 max-md:hidden">
                  {props.onToggleRead && (
                    <Tooltip content={entry.read ? '标为未读' : '标为已读'}>
                      <IconButton
                        size="sm"
                        label={entry.read ? '标为未读' : '标为已读'}
                        icon={
                          entry.read ? (
                            <Circle size={13} aria-hidden="true" />
                          ) : (
                            <CircleCheck size={13} aria-hidden="true" />
                          )
                        }
                        onClick={event => {
                          event.stopPropagation();
                          props.onToggleRead?.(entry);
                        }}
                      />
                    </Tooltip>
                  )}
                  {props.onToggleStar && (
                    <Tooltip content={entry.starred ? '取消星标' : '加星标'}>
                      <IconButton
                        size="sm"
                        label={entry.starred ? '取消星标' : '加星标'}
                        className={entry.starred ? 'text-da-amber' : undefined}
                        icon={<Star size={13} fill={entry.starred ? 'currentColor' : 'none'} aria-hidden="true" />}
                        onClick={event => {
                          event.stopPropagation();
                          props.onToggleStar?.(entry);
                        }}
                      />
                    </Tooltip>
                  )}
                </div>
              )}
              {index < props.entries.length - 1 &&
                entry.id !== props.selectedId &&
                props.entries[index + 1]?.id !== props.selectedId && (
                  <span
                    aria-hidden="true"
                    className="pointer-events-none absolute inset-x-3 bottom-0 h-[0.5px] bg-da-hairline"
                  />
                )}
            </div>
          ))}
        </div>
        {props.hasNext && (
          <div className="px-3 py-3">
            <Button size="sm" busy={props.loadingMore} onClick={props.onLoadMore}>
              加载更多
            </Button>
          </div>
        )}
        <div ref={spacer} aria-hidden="true" />
      </div>
    </section>
  );
}

import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { Input } from '@dontsapp/ui/kit/input';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Tooltip } from '@dontsapp/ui/kit/tooltip';
import { ChevronDown, CircleCheck, Ellipsis, Plus, RefreshCw, Rss, Settings2, Star } from 'lucide-react';
import { type ReactNode, useRef } from 'react';
import { EmptyState } from '../../ui/empty-state';
import { formatLocalTimeHm } from '../../ui/format-utils';
import { InlineNotice } from '../../ui/inline-notice';
import { LoadingPlaceholder } from '../../ui/loading-placeholder';
import { useShellSidebarButton } from '../shell/app-shell';
import type { SubscriptionEntry } from './subscription-api';
import { useSubscriptionListPosition } from './subscription-list-position';
import { type SubscriptionView, subscriptionViewLabels } from './subscription-location';

const listDate = new Intl.DateTimeFormat('zh-CN', { month: 'numeric', day: 'numeric' });
const fullDate = new Intl.DateTimeFormat('zh-CN', { dateStyle: 'medium', timeStyle: 'short' });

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
  const label = full ? fullDate.format(date) : today ? formatLocalTimeHm(timestamp) : listDate.format(date);
  const title = `${publishedAt ? '发布于' : '发现于'} ${fullDate.format(date)}`;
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
  onSources: () => void;
  onAdd: (url?: string) => void;
  onManage: () => void;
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
              className="max-w-full min-w-0 gap-1.5 rounded-full px-2 text-left text-lg font-semibold pointer-coarse:min-h-11"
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
                  <IconButton size="lg" label="订阅列表操作" icon={<Ellipsis size={18} aria-hidden="true" />} />
                </DropdownMenuTrigger>
              </span>
            </Tooltip>
            <DropdownMenuContent align="end">
              <DropdownMenuItem onSelect={() => props.onAdd()}>
                <Plus aria-hidden="true" />
                添加订阅
              </DropdownMenuItem>
              <DropdownMenuItem onSelect={props.onManage}>
                <Settings2 aria-hidden="true" />
                管理订阅
              </DropdownMenuItem>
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
        onScroll={remember}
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
            <p className="m-0 text-sm text-da-ink-2">输入博客首页、RSS 或 Atom 地址。</p>
            <Input
              ref={initialUrl}
              className="h-10"
              name="url"
              aria-label="订阅网址"
              placeholder="https://example.com"
              spellCheck={false}
              autoCapitalize="none"
              inputMode="url"
            />
            <Button type="submit" variant="primary" size="lg">
              添加订阅
            </Button>
          </form>
        )}
        {!props.loading && !props.firstRun && !props.error && !props.entries.length && props.arrivals === 0 && (
          <EmptyState
            icon={
              props.view === 'unread' ? (
                <CircleCheck size={28} />
              ) : props.view === 'starred' ? (
                <Star size={28} />
              ) : (
                <Rss size={28} />
              )
            }
            action={
              props.view === 'unread' ? (
                <Button onClick={() => props.onView('all')} size="sm">
                  查看全部
                </Button>
              ) : undefined
            }
          >
            {props.view === 'unread'
              ? '未读文章已读完。'
              : props.view === 'starred'
                ? '还没有星标文章。'
                : '这里还没有文章。'}
          </EmptyState>
        )}
        <div role="list" aria-label="文章列表" className="flex flex-col">
          {props.entries.map((entry, index) => (
            <div key={entry.id} role="listitem" className="relative">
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
                  {!entry.read && <span className="size-1.5 shrink-0 rounded-full bg-da-ink-2" aria-hidden="true" />}
                  <span className="me-auto truncate">{entry.sourceTitle}</span>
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

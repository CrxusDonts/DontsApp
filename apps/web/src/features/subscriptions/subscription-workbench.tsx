import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { BookOpen, RefreshCw } from 'lucide-react';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { EmptyState } from '../../ui/empty-state';
import { InlineNotice } from '../../ui/inline-notice';
import { notify } from '../../ui/notifications';
import { useMediaQuery } from '../../ui/use-media-query';
import { useShellSidebarButton } from '../shell/app-shell';
import { WorkspaceContent } from '../workspace/workspace-content';
import { type SubscriptionBatch, type SubscriptionSource, useSubscriptionApi } from './subscription-api';
import { SubscriptionDialog } from './subscription-dialog';
import { SubscriptionDiscoveryDialog } from './subscription-discovery';
import { SubscriptionList, SubscriptionTime } from './subscription-list';
import type { SubscriptionScope } from './subscription-location';
import { SubscriptionManagement } from './subscription-management';
import { SubscriptionReader } from './subscription-reader';
import { useSubscriptionReadingOrder } from './subscription-reading-order';
import { subscriptionError } from './subscription-reading-session';
import { SubscriptionSources, subscriptionScopeTitle, unreadInScope } from './subscription-sources';
import { useSubscriptionStateQueue } from './subscription-state-queue';
import {
  scopeIdentity,
  useSubscriptionOverview,
  useSubscriptionRetainedEntry,
  useSubscriptionTimeline,
} from './subscription-timeline';

type DialogState =
  | { type: 'add'; url?: string | undefined }
  | { type: 'sources' }
  | { type: 'manage' }
  | { type: 'batch' };

function SubscriptionSidebarButton() {
  const button = useShellSidebarButton();
  return button && <div className="shrink-0">{button}</div>;
}

interface WorkbenchProps {
  scope: SubscriptionScope;
  entryId?: string | undefined;
  onOpen: (id: string) => void;
  onClose: () => void;
  onScopeChange: (scope: SubscriptionScope) => void;
  onOpenCapture: (id: string, trashed: boolean) => void;
}

export function SubscriptionWorkbench({
  scope,
  entryId,
  onOpen,
  onClose,
  onScopeChange,
  onOpenCapture,
}: WorkbenchProps) {
  const api = useSubscriptionApi();
  const overview = useSubscriptionOverview(api);
  const timeline = useSubscriptionTimeline(api, scope);
  const mobile = !useMediaQuery('(min-width: 768px)', true);
  const scopeKey = scopeIdentity(scope);
  const [focus, setFocus] = useState(false);
  const [dialog, setDialog] = useState<DialogState>();
  const [batch, setBatch] = useState<SubscriptionBatch>();
  const [batchBusy, setBatchBusy] = useState(false);
  const [batchError, setBatchError] = useState<string>();
  const [receipt, setReceipt] = useState<{ id: string; count: number }>();
  const [undoBusy, setUndoBusy] = useState(false);
  const [undoError, setUndoError] = useState<string>();
  const [refreshRequested, setRefreshRequested] = useState(false);
  const [refreshError, setRefreshError] = useState<string>();
  const writes = useSubscriptionStateQueue();
  const sources = overview.data?.sources;
  const source = sources?.find(item => item.id === scope.sourceId);
  const firstRun = Array.isArray(sources) && sources.length === 0;
  const listTitle = subscriptionScopeTitle(overview.data, scope);
  const baseVisibleEntries = useMemo(
    () =>
      timeline.visible.filter(entry =>
        scope.view === 'unread'
          ? !entry.read || entry.id === entryId
          : scope.view === 'starred'
            ? entry.starred || entry.id === entryId
            : true,
      ),
    [timeline.visible, scope.view, entryId],
  );
  const focused = focus && !mobile;
  const listHidden = focused || (mobile && Boolean(entryId));
  const selectedId = entryId ?? (mobile ? undefined : baseVisibleEntries[0]?.id);
  const timelineCursor = timeline.query.data?.pages.at(-1)?.nextCursor ?? null;

  const order = useSubscriptionReadingOrder({
    api,
    scope,
    entryId,
    visible: baseVisibleEntries,
    cursor: timelineCursor,
    timelineCursor,
    arrivals: timeline.arrivalIds,
    loadMore: timeline.loadMore,
    integratePage: timeline.integratePage,
    onOpen,
  });
  const orderedIndex = order.entries.findIndex(item => item.id === selectedId);
  const previous = orderedIndex > 0 ? order.entries[orderedIndex - 1] : undefined;
  const next = orderedIndex >= 0 ? order.entries[orderedIndex + 1] : undefined;
  const retained = order.entries[orderedIndex];
  const retainedState = useSubscriptionRetainedEntry(api, entryId);
  const visibleEntries = useMemo(() => {
    const visibleIndex = baseVisibleEntries.findIndex(entry => entry.id === entryId);
    if (visibleIndex >= 0 && retainedState) {
      return baseVisibleEntries.map((item, idx) => (idx === visibleIndex ? retainedState : item));
    }
    if (entryId && retained && visibleIndex === -1) {
      const following = new Set(order.entries.slice(orderedIndex + 1).map(entry => entry.id));
      const insertAt = baseVisibleEntries.findIndex(item => following.has(item.id));
      const target = insertAt === -1 ? baseVisibleEntries.length : insertAt;
      return [...baseVisibleEntries.slice(0, target), retainedState ?? retained, ...baseVisibleEntries.slice(target)];
    }
    return baseVisibleEntries;
  }, [baseVisibleEntries, entryId, order.entries, orderedIndex, retained, retainedState]);

  useEffect(() => {
    if (!entryId) setFocus(false);
  }, [entryId]);

  useEffect(() => {
    setRefreshError(undefined);
    setBatchError(undefined);
  }, [scopeKey]);

  const reload = async () => {
    await Promise.all([overview.refetch(), timeline.query.refetch()]);
  };
  const activeRefreshing = Boolean(sources?.some(item => item.active && item.refreshing));
  const wasRefreshing = useRef(false);
  useEffect(() => {
    if (!activeRefreshing && wasRefreshing.current) void timeline.query.refetch();
    wasRefreshing.current = activeRefreshing;
  }, [activeRefreshing, timeline.query]);
  const queueRefresh = async (id?: string) => {
    setRefreshRequested(true);
    try {
      const result = await api.refresh(id);
      if (result.count === 0) {
        notify({ topic: 'subscription-refresh', tone: 'info', message: '当前没有新的更新任务' });
      } else {
        notify({ topic: 'subscription-refresh', tone: 'info', message: '正在检查更新' });
      }
      await reload();
    } finally {
      setRefreshRequested(false);
    }
  };
  const refresh = async () => {
    setRefreshError(undefined);
    try {
      await queueRefresh(scope.sourceId);
    } catch (error) {
      setRefreshError(subscriptionError(error, '暂时无法检查更新。'));
    }
  };

  const openBatch = () => {
    setBatch(undefined);
    setBatchError(undefined);
    setDialog({ type: 'batch' });
    void previewBatch();
  };
  const previewBatch = async () => {
    setBatchBusy(true);
    setBatchError(undefined);
    try {
      setBatch(await api.previewBatch(scope));
    } catch (error) {
      setBatchError(subscriptionError(error, '未能获取本次标记的范围。'));
    } finally {
      setBatchBusy(false);
    }
  };
  const applyBatch = async () => {
    if (!batch) return;
    setBatchBusy(true);
    setBatchError(undefined);
    try {
      const result = await writes(async () => {
        const result = await api.applyBatch(batch.id);
        await timeline.syncReadStates();
        return result;
      });
      setUndoError(undefined);
      setReceipt({ id: batch.id, count: result.count });
      setDialog(undefined);
    } catch (error) {
      setBatchError(subscriptionError(error, '未能确认批量标记结果。'));
    } finally {
      setBatchBusy(false);
    }
  };
  const undoBatch = async () => {
    if (!receipt) return;
    setUndoBusy(true);
    setUndoError(undefined);
    try {
      const result = await writes(async () => {
        const result = await api.undoBatch(receipt.id);
        await timeline.syncReadStates();
        return result;
      });
      setReceipt(undefined);
      notify({ topic: 'subscription-batch', tone: 'success', message: `已恢复 ${result.count} 篇未读文章` });
    } catch (error) {
      setUndoError(subscriptionError(error, '未能撤销批量标记。'));
    } finally {
      setUndoBusy(false);
    }
  };

  const selectScope = useCallback(
    (next: SubscriptionScope) => {
      setDialog(undefined);
      if (entryId || scopeIdentity(next) !== scopeKey) onScopeChange(next);
    },
    [entryId, onScopeChange, scopeKey],
  );
  const sidebarContext = useMemo(
    () => (closeSidebar: () => void) => (
      <SubscriptionSources
        overview={overview.data}
        scope={scope}
        onSelect={next => {
          closeSidebar();
          selectScope(next);
        }}
        onAdd={() => {
          closeSidebar();
          requestAnimationFrame(() => setDialog({ type: 'add' }));
        }}
      />
    ),
    [overview.data, scope, selectScope],
  );
  const added = (newSource: SubscriptionSource) => {
    void reload();
    selectScope({ view: 'unread', sourceId: newSource.id });
  };
  const saved = (captureId: string, trashed: boolean, excerpt: boolean) => {
    notify({
      topic: 'subscription-capture',
      tone: 'success',
      message: trashed ? '卡片在收集回收站' : excerpt ? '已将摘录存入收集箱' : '已存入收集箱',
      onRetry: () => onOpenCapture(captureId, trashed),
      retryLabel: '查看',
    });
  };

  const sourceStatus =
    source || refreshError ? (
      <div className="grid gap-1.5 wrap-anywhere px-2 text-xs text-da-ink-2">
        {source?.lastSuccessAt && (
          <p className="m-0 flex flex-wrap items-center gap-1">
            最近成功 <SubscriptionTime publishedAt={source.lastSuccessAt} discoveredAt={source.lastSuccessAt} full />
          </p>
        )}
        {source?.refreshing && (
          <p role="status" className="m-0 flex items-center gap-1">
            <RefreshCw size={12} className="motion-safe:animate-spin" aria-hidden="true" /> 正在检查更新
          </p>
        )}
        {source?.lastError && (
          <InlineNotice tone="error" className="py-2 text-xs">
            {source.lastError}
          </InlineNotice>
        )}
        {refreshError && (
          <InlineNotice
            tone="error"
            className="py-2 text-xs"
            action={
              <Button size="sm" onClick={() => void refresh()}>
                重试
              </Button>
            }
          >
            {refreshError}
          </InlineNotice>
        )}
      </div>
    ) : undefined;

  return (
    <WorkspaceContent
      contentLayout="subscriptions"
      documentTitle="订阅"
      sidebarContext={sidebarContext}
      hideWorkspaceNavigation={listHidden}
      editor={
        <>
          <div
            className={cn(
              'grid box-border min-h-0 min-w-0 flex-1 gap-3 overflow-hidden p-3 max-md:p-2',
              focused || mobile || firstRun ? 'grid-cols-1' : 'grid-cols-[minmax(17rem,min(30%,26rem))_minmax(0,1fr)]',
            )}
            data-focus={focused}
            data-mobile={mobile}
            data-reading={Boolean(entryId)}
          >
            <SubscriptionList
              hidden={listHidden}
              sidebarButton={<SubscriptionSidebarButton />}
              scopeKey={scopeKey}
              entries={visibleEntries}
              selectedId={selectedId}
              title={listTitle}
              view={scope.view}
              unreadCount={scope.archived ? undefined : unreadInScope(overview.data, scope)}
              archived={scope.archived}
              arrivals={timeline.arrivals.length}
              firstRun={firstRun}
              loading={overview.isPending || timeline.query.isPending}
              refreshing={refreshRequested || (source ? source.refreshing : activeRefreshing)}
              hasNext={Boolean(timeline.query.hasNextPage)}
              loadingMore={timeline.query.isFetching}
              syncing={timeline.query.isFetching}
              error={overview.isError || timeline.query.isError ? '未能同步订阅。' : undefined}
              sourceStatus={sourceStatus}
              receipt={
                receipt && (
                  <InlineNotice
                    tone="info"
                    className="py-2 text-xs"
                    action={
                      <Button size="sm" busy={undoBusy} onClick={() => void undoBatch()}>
                        撤销
                      </Button>
                    }
                  >
                    <span>已标记 {receipt.count} 篇为已读</span>
                    {undoError && (
                      <span role="alert" className="mt-1 block text-da-danger">
                        {undoError}
                      </span>
                    )}
                  </InlineNotice>
                )
              }
              onOpen={order.open}
              onView={view => selectScope({ ...scope, view })}
              onSources={() => setDialog({ type: 'sources' })}
              onAdd={url => setDialog({ type: 'add', url })}
              onManage={() => setDialog({ type: 'manage' })}
              onRefresh={() => void refresh()}
              onReadBatch={openBatch}
              onShowArrivals={timeline.showArrivals}
              onLoadMore={() => void timeline.loadMore()}
              onRetry={() => void reload()}
            />
            {selectedId ? (
              <SubscriptionReader
                api={api}
                id={selectedId}
                orderIndex={orderedIndex}
                explicit={Boolean(entryId)}
                mobile={mobile}
                focused={focused}
                blocked={Boolean(dialog)}
                previous={previous}
                next={next}
                canLoadNext={Boolean(orderedIndex >= 0 && !next && order.cursor)}
                loadingNext={order.loading}
                nextError={order.error}
                onLoadNext={() => void order.continueAfterTail()}
                onOpen={order.open}
                onClose={onClose}
                onFocusChange={setFocus}
                onEntry={timeline.publishEntry}
                onSaved={saved}
                onOpenCapture={onOpenCapture}
              />
            ) : !mobile && sources?.length ? (
              <div className="da-reading-sheet flex min-h-0 min-w-0 flex-col items-center justify-center rounded-da-panel p-8">
                <EmptyState icon={<BookOpen size={28} aria-hidden="true" />}>选择一篇文章开始阅读</EmptyState>
              </div>
            ) : null}
          </div>

          {dialog?.type === 'sources' && (
            <SubscriptionDialog
              title="订阅源"
              onClose={() => setDialog(undefined)}
              footer={
                <>
                  <Button onClick={() => setDialog({ type: 'manage' })}>管理订阅</Button>
                  <Button variant="primary" onClick={() => setDialog({ type: 'add' })}>
                    添加订阅
                  </Button>
                </>
              }
            >
              <SubscriptionSources overview={overview.data} scope={scope} onSelect={selectScope} />
            </SubscriptionDialog>
          )}
          {dialog?.type === 'add' && (
            <SubscriptionDiscoveryDialog
              api={api}
              overview={overview.data}
              initialUrl={dialog.url ?? ''}
              initialGroupId={scope.groupId ?? ''}
              onClose={() => setDialog(undefined)}
              onSelected={added}
            />
          )}
          {dialog?.type === 'manage' && (
            <SubscriptionManagement
              api={api}
              overview={overview.data}
              onChanged={reload}
              onRefresh={queueRefresh}
              onClose={() => setDialog(undefined)}
            />
          )}
          {dialog?.type === 'batch' && (
            <SubscriptionDialog
              title="全部标为已读"
              busy={batchBusy}
              onClose={() => setDialog(undefined)}
              footer={
                <>
                  <Button disabled={batchBusy} onClick={() => setDialog(undefined)}>
                    取消
                  </Button>
                  {batch ? (
                    <Button
                      variant="primary"
                      disabled={!batch.count}
                      busy={batchBusy}
                      onClick={() => void applyBatch()}
                    >
                      标为已读
                    </Button>
                  ) : (
                    batchError && <Button onClick={() => void previewBatch()}>重试</Button>
                  )}
                </>
              }
            >
              <p className="m-0 text-sm leading-relaxed text-da-ink-2">
                {batch
                  ? `「${listTitle}」的当前筛选有 ${batch.count} 篇未读。此后新到的文章会保留未读状态。`
                  : batchBusy
                    ? '正在统计未读文章…'
                    : '未取得未读文章数量。'}
              </p>
              {batchError && <InlineNotice tone="error">{batchError}</InlineNotice>}
            </SubscriptionDialog>
          )}
        </>
      }
    />
  );
}

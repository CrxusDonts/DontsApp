import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { RefreshCw } from 'lucide-react';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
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
  return button && <div className="hidden shrink-0 md:block">{button}</div>;
}

interface WorkbenchProps {
  scope: SubscriptionScope;
  entryId?: string | undefined;
  onOpen: (id: string) => void;
  onClose: () => void;
  onScopeChange: (scope: SubscriptionScope) => void;
  onOpenCapture: (id: string, trashed: boolean) => void;
}

export function SubscriptionWorkbench(props: WorkbenchProps) {
  return <SubscriptionScopeWorkbench key={JSON.stringify(props.scope)} {...props} />;
}

function SubscriptionScopeWorkbench({ scope, entryId, onOpen, onClose, onScopeChange, onOpenCapture }: WorkbenchProps) {
  const api = useSubscriptionApi();
  const overview = useSubscriptionOverview(api);
  const timeline = useSubscriptionTimeline(api, scope);
  const mobile = !useMediaQuery('(min-width: 768px)', true);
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
  const source = sources?.find(source => source.id === scope.sourceId);
  const listTitle = subscriptionScopeTitle(overview.data, scope);
  const visibleEntries = timeline.visible.filter(entry =>
    scope.view === 'unread'
      ? !entry.read || entry.id === entryId
      : scope.view === 'starred'
        ? entry.starred || entry.id === entryId
        : true,
  );
  const focused = focus && !mobile;
  const listHidden = focused || (mobile && Boolean(entryId));
  const selectedId = entryId ?? (mobile ? undefined : visibleEntries[0]?.id);

  const order = useSubscriptionReadingOrder({
    api,
    scope,
    entryId,
    visible: visibleEntries,
    cursor: timeline.query.data?.pages.at(-1)?.nextCursor ?? null,
    arrivals: timeline.arrivalIds,
    prepareList: timeline.prepareList,
    onOpen,
  });
  const orderedIndex = order.entries.findIndex(item => item.id === selectedId);
  const previous = orderedIndex > 0 ? order.entries[orderedIndex - 1] : undefined;
  const next = orderedIndex >= 0 ? order.entries[orderedIndex + 1] : undefined;
  const retained = order.entries[orderedIndex];
  const retainedState = useSubscriptionRetainedEntry(api, entryId);
  const visibleIndex = visibleEntries.findIndex(entry => entry.id === entryId);
  if (visibleIndex >= 0 && retainedState) {
    visibleEntries[visibleIndex] = retainedState;
  } else if (entryId && retained && visibleIndex === -1) {
    const following = new Set(order.entries.slice(orderedIndex + 1).map(entry => entry.id));
    const index = visibleEntries.findIndex(item => following.has(item.id));
    visibleEntries.splice(index === -1 ? visibleEntries.length : index, 0, retainedState ?? retained);
  }
  useEffect(() => {
    if (!entryId) setFocus(false);
  }, [entryId]);

  const reload = async () => {
    await Promise.all([overview.refetch(), timeline.query.refetch()]);
  };
  const activeRefreshing = Boolean(sources?.some(item => item.active && item.refreshing));
  const wasRefreshing = useRef(false);
  useEffect(() => {
    if (!activeRefreshing && wasRefreshing.current) void timeline.query.refetch();
    wasRefreshing.current = activeRefreshing;
  }, [activeRefreshing, timeline.query.refetch]);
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
      if (entryId || JSON.stringify(next) !== JSON.stringify(scope)) onScopeChange(next);
    },
    [entryId, onScopeChange, scope],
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
      <div className="wrap-anywhere px-2 text-xs text-da-ink-2 [&>p]:my-0.5 [&>p]:flex [&>p]:flex-wrap [&>p]:items-center [&>p]:gap-1">
        {source?.lastSuccessAt && (
          <p>
            最近成功 <SubscriptionTime publishedAt={source.lastSuccessAt} discoveredAt={source.lastSuccessAt} full />
          </p>
        )}
        {source?.refreshing && (
          <p role="status">
            <RefreshCw size={12} aria-hidden="true" /> 正在检查更新
          </p>
        )}
        {source?.lastError && <p className="text-da-danger">{source.lastError}</p>}
        {refreshError && (
          <p role="alert" className="text-da-danger">
            {refreshError}
            <Button size="sm" onClick={() => void refresh()}>
              重试
            </Button>
          </p>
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
              focused || mobile ? 'grid-cols-1' : 'grid-cols-[minmax(16rem,30%)_minmax(0,1fr)]',
            )}
            data-focus={focused}
            data-mobile={mobile}
            data-reading={Boolean(entryId)}
          >
            <SubscriptionList
              hidden={listHidden}
              sidebarButton={<SubscriptionSidebarButton />}
              entries={visibleEntries}
              selectedId={selectedId}
              title={listTitle}
              view={scope.view}
              unreadCount={unreadInScope(overview.data, scope)}
              archived={scope.archived}
              arrivals={timeline.arrivals.length}
              firstRun={Array.isArray(sources) && sources.length === 0}
              loading={overview.isPending || timeline.query.isPending}
              refreshing={refreshRequested || (source ? source.refreshing : activeRefreshing)}
              hasNext={Boolean(timeline.query.hasNextPage)}
              loadingMore={timeline.query.isFetching}
              syncing={timeline.query.isFetching}
              error={overview.isError || timeline.query.isError ? '未能同步订阅。' : undefined}
              sourceStatus={sourceStatus}
              receipt={
                receipt && (
                  <div className="flex flex-wrap items-center gap-x-2 gap-y-1 px-2 text-xs text-da-ink-2">
                    <span role="status">已标记 {receipt.count} 篇为已读</span>
                    <Button size="sm" busy={undoBusy} onClick={() => void undoBatch()}>
                      撤销
                    </Button>
                    {undoError && (
                      <span role="alert" className="text-da-danger">
                        {undoError}
                      </span>
                    )}
                  </div>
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
                key={selectedId}
                api={api}
                id={selectedId}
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
              <div className="da-reading-sheet flex min-h-0 min-w-0 flex-col items-center justify-center rounded-da-panel p-8 text-da-ink-2">
                选择一篇文章开始阅读
              </div>
            ) : null}
          </div>

          {dialog?.type === 'sources' && (
            <SubscriptionDialog title="订阅源" onClose={() => setDialog(undefined)}>
              <SubscriptionSources overview={overview.data} scope={scope} onSelect={selectScope} />
              <div className="flex flex-wrap justify-end gap-2">
                <Button onClick={() => setDialog({ type: 'manage' })}>管理订阅</Button>
                <Button variant="primary" onClick={() => setDialog({ type: 'add' })}>
                  添加订阅
                </Button>
              </div>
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
            <SubscriptionDialog title="全部标为已读" busy={batchBusy} onClose={() => setDialog(undefined)}>
              <p className="m-0 text-sm leading-relaxed text-da-ink-2">
                {batch
                  ? `「${listTitle}」的当前筛选有 ${batch.count} 篇未读。此后新到的文章会保留未读状态。`
                  : batchBusy
                    ? '正在统计未读文章…'
                    : '未取得未读文章数量。'}
              </p>
              {batchError && (
                <p className="m-0 text-sm text-da-danger" role="alert">
                  {batchError}
                </p>
              )}
              <div className="flex justify-end gap-2">
                <Button disabled={batchBusy} onClick={() => setDialog(undefined)}>
                  取消
                </Button>
                {batch ? (
                  <Button variant="primary" disabled={!batch.count} busy={batchBusy} onClick={() => void applyBatch()}>
                    标为已读
                  </Button>
                ) : (
                  batchError && <Button onClick={() => void previewBatch()}>重试</Button>
                )}
              </div>
            </SubscriptionDialog>
          )}
        </>
      }
    />
  );
}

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
import {
  type SubscriptionBatch,
  type SubscriptionEntry,
  type SubscriptionSource,
  useSubscriptionApi,
} from './subscription-api';
import { SubscriptionList, SubscriptionTime } from './subscription-list';
import type { SubscriptionScope } from './subscription-location';
import { SubscriptionReader } from './subscription-reader';
import { useSubscriptionReadingOrder } from './subscription-reading-order';
import { subscriptionError } from './subscription-reading-session';
import {
  type SidebarQuickActions,
  SubscriptionSources,
  subscriptionScopeTitle,
  unreadInScope,
} from './subscription-sources';
import { useSubscriptionStateQueue } from './subscription-state-queue';
import {
  scopeIdentity,
  useSubscriptionOverview,
  useSubscriptionRetainedEntry,
  useSubscriptionTimeline,
} from './subscription-timeline';
import { SubscriptionWorkbenchDialogs, type WorkbenchDialogState } from './subscription-workbench-dialogs';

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
  const [dialog, setDialog] = useState<WorkbenchDialogState>();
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

  const reload = useCallback(async () => {
    await Promise.all([overview.refetch(), timeline.query.refetch()]);
  }, [overview, timeline.query]);

  const activeRefreshing = Boolean(sources?.some(item => item.active && item.refreshing));
  const wasRefreshing = useRef(false);
  useEffect(() => {
    if (!activeRefreshing && wasRefreshing.current) void timeline.query.refetch();
    wasRefreshing.current = activeRefreshing;
  }, [activeRefreshing, timeline.query]);

  const queueRefresh = useCallback(
    async (id?: string) => {
      setRefreshRequested(true);
      try {
        const result = await api.refresh(id);
        notify({
          topic: 'subscription-refresh',
          tone: 'info',
          message: result.count === 0 ? '当前没有新的更新任务' : '正在检查更新',
        });
        await reload();
      } finally {
        setRefreshRequested(false);
      }
    },
    [api, reload],
  );

  const refresh = useCallback(
    async (id = scope.sourceId) => {
      setRefreshError(undefined);
      try {
        await queueRefresh(id);
      } catch (error) {
        setRefreshError(subscriptionError(error, '暂时无法检查更新。'));
      }
    },
    [queueRefresh, scope.sourceId],
  );

  const toggleEntryField = useCallback(
    (entry: SubscriptionEntry, patch: { read?: boolean; starred?: boolean }) => {
      void writes(async () => {
        try {
          const updated = await api.state(entry.id, patch);
          await timeline.publishEntry(updated, [patch.read === undefined ? 'starred' : 'read']);
        } catch (error) {
          notify({
            topic: 'subscription-entry-patch',
            tone: 'error',
            message: subscriptionError(error, '未能更新文章状态，请重试。'),
          });
        }
      });
    },
    [api, timeline, writes],
  );

  const previewBatch = useCallback(
    async (targetScope: SubscriptionScope) => {
      setBatchBusy(true);
      setBatchError(undefined);
      try {
        setBatch(await api.previewBatch(targetScope));
      } catch (error) {
        setBatchError(subscriptionError(error, '未能获取本次标记的范围。'));
      } finally {
        setBatchBusy(false);
      }
    },
    [api],
  );

  const openBatch = useCallback(
    (targetScope: SubscriptionScope = scope) => {
      setBatch(undefined);
      setBatchError(undefined);
      setDialog({ type: 'batch', scope: targetScope });
      void previewBatch(targetScope);
    },
    [previewBatch, scope],
  );

  const applyBatch = async () => {
    if (!batch) return;
    setBatchBusy(true);
    setBatchError(undefined);
    try {
      const result = await writes(async () => {
        const applied = await api.applyBatch(batch.id);
        await timeline.syncReadStates();
        return applied;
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
        const undone = await api.undoBatch(receipt.id);
        await timeline.syncReadStates();
        return undone;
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
    (nextScope: SubscriptionScope) => {
      setDialog(undefined);
      if (entryId || scopeIdentity(nextScope) !== scopeKey) onScopeChange(nextScope);
    },
    [entryId, onScopeChange, scopeKey],
  );

  const sidebarActions = useMemo<SidebarQuickActions>(
    () => ({
      onManage: () => setDialog({ type: 'manage' }),
      onCreateGroup: () => setDialog({ type: 'groupName' }),
      onRenameGroup: group => setDialog({ type: 'groupName', group }),
      onDeleteGroup: group => setDialog({ type: 'deleteGroup', group }),
      onAddToGroup: groupId => setDialog({ type: 'add', groupId }),
      onMarkScopeRead: targetScope => openBatch(targetScope),
      onRefreshSource: id => void refresh(id),
      onRenameSource: item => setDialog({ type: 'renameSource', source: item }),
      onToggleSourceActive: item => {
        void writes(async () => {
          await api.patchSource(item.id, { active: !item.active });
          await reload();
        });
      },
      onDeleteSource: item => setDialog({ type: 'deleteSource', source: item }),
    }),
    [api, openBatch, refresh, reload, writes],
  );

  const sidebarContext = useMemo(
    () => (closeSidebar: () => void) => (
      <SubscriptionSources
        overview={overview.data}
        scope={scope}
        onSelect={nextScope => {
          closeSidebar();
          selectScope(nextScope);
        }}
        onAdd={() => {
          closeSidebar();
          requestAnimationFrame(() => setDialog({ type: 'add' }));
        }}
        actions={{
          ...sidebarActions,
          onManage: () => {
            closeSidebar();
            requestAnimationFrame(() => setDialog({ type: 'manage' }));
          },
          onCreateGroup: () => {
            closeSidebar();
            requestAnimationFrame(() => sidebarActions.onCreateGroup?.());
          },
          onAddToGroup: groupId => {
            closeSidebar();
            requestAnimationFrame(() => setDialog({ type: 'add', groupId }));
          },
        }}
      />
    ),
    [overview.data, scope, selectScope, sidebarActions],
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
              searchQuery={scope.q}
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
              onSearchChange={q => {
                const { q: _prev, ...rest } = scope;
                selectScope(q ? { ...rest, q } : rest);
              }}
              onToggleRead={item => toggleEntryField(item, { read: !item.read })}
              onToggleStar={item => toggleEntryField(item, { starred: !item.starred })}
              onSources={() => setDialog({ type: 'sources' })}
              onAdd={url => setDialog({ type: 'add', url })}
              onManage={() => setDialog({ type: 'manage' })}
              onImportOpml={() => setDialog({ type: 'manage', tab: 'opml' })}
              onRefresh={() => void refresh()}
              onReadBatch={() => openBatch(scope)}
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

          <SubscriptionWorkbenchDialogs
            api={api}
            overview={overview.data}
            scope={scope}
            dialog={dialog}
            batch={batch}
            batchBusy={batchBusy}
            batchError={batchError}
            onSetDialog={setDialog}
            onSelectScope={selectScope}
            onAdded={added}
            onReload={reload}
            onRefresh={queueRefresh}
            onPreviewBatch={previewBatch}
            onApplyBatch={applyBatch}
          />
        </>
      }
    />
  );
}

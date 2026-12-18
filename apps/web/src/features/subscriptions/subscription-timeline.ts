import {
  type InfiniteData,
  queryOptions,
  skipToken,
  useInfiniteQuery,
  useQuery,
  useQueryClient,
} from '@tanstack/react-query';
import { useCallback, useEffect, useLayoutEffect, useMemo, useState } from 'react';
import type {
  SubscriptionApi,
  SubscriptionDetail,
  SubscriptionEntry,
  SubscriptionOverview,
  SubscriptionPage,
} from './subscription-api';
import type { SubscriptionScope } from './subscription-location';

export type SubscriptionEntryField = 'read' | 'starred' | 'captureId' | 'captureTrashed';

export function scopeIdentity(scope: SubscriptionScope): string {
  return `${scope.view}:${scope.sourceId ?? ''}:${scope.groupId ?? ''}:${Boolean(scope.archived)}:${scope.q ?? ''}`;
}

export function mergeEntryFields(
  current: SubscriptionEntry,
  entry: SubscriptionEntry,
  fields: readonly SubscriptionEntryField[],
) {
  return { ...current, ...Object.fromEntries(fields.map(field => [field, entry[field]])) };
}

export const overviewKey = ['subscriptions', 'overview'] as const;
const entriesKey = ['subscriptions', 'entries'] as const;
const detailsKey = ['subscriptions', 'detail'] as const;
export const detailKey = (id: string) => [...detailsKey, id] as const;

const selectDetailEntry = (detail: SubscriptionDetail) => detail.entry;

export function subscriptionDetailOptions(api: SubscriptionApi, id: string | undefined) {
  return queryOptions({
    queryKey: detailKey(id ?? ''),
    queryFn: id ? ({ signal }) => api.detail(id, signal) : skipToken,
    staleTime: 0,
    refetchOnWindowFocus: 'always',
    retry: false,
  });
}

// Both observers share the fetcher so a batch invalidation can always refresh the active reader.
export function useSubscriptionRetainedEntry(api: SubscriptionApi, id: string | undefined) {
  return useQuery({
    ...subscriptionDetailOptions(api, id),
    enabled: false,
    select: selectDetailEntry,
  }).data;
}

export function useSubscriptionOverview(api: SubscriptionApi) {
  return useQuery({
    queryKey: overviewKey,
    queryFn: ({ signal }) => api.overview(signal),
    staleTime: 0,
    refetchOnWindowFocus: 'always',
    refetchInterval: query => (query.state.data?.sources.some(source => source.refreshing) ? 2_000 : 45_000),
    retry: false,
  });
}

/** Keep existing content and remote state current while withholding new rows until requested. */
// Java Instant uses UTC and a variable number of fractional second digits.
function instantOrder(iso: string) {
  return iso.endsWith('Z') ? iso.slice(0, -1) : iso;
}

export function partitionTimeline(
  entries: readonly SubscriptionEntry[],
  seenThrough: string,
  exposedIds: ReadonlySet<string>,
) {
  const visible: SubscriptionEntry[] = [];
  const arrivals: SubscriptionEntry[] = [];
  const handled = new Set<string>();
  for (const entry of entries) {
    if (handled.has(entry.id)) continue;
    handled.add(entry.id);
    const target = instantOrder(entry.discoveredAt) > seenThrough && !exposedIds.has(entry.id) ? arrivals : visible;
    target.push(entry);
  }
  return { visible, arrivals };
}

function latestTimestamp(entries: readonly SubscriptionEntry[], floor = ''): string | undefined {
  let latest = floor;
  for (const entry of entries) {
    const timestamp = instantOrder(entry.discoveredAt);
    if (timestamp > latest) latest = timestamp;
  }
  return latest || undefined;
}

function entriesEqual(left: readonly SubscriptionEntry[], right: readonly SubscriptionEntry[]): boolean {
  return left.length === right.length && left.every((item, index) => item === right[index]);
}

function setsEqual(left: ReadonlySet<string>, right: ReadonlySet<string>): boolean {
  if (left.size !== right.size) return false;
  for (const item of left) {
    if (!right.has(item)) return false;
  }
  return true;
}

interface TimelineState {
  scopeKey: string;
  seenThrough: string | undefined;
  exposedIds: ReadonlySet<string>;
  snapshotVisible: readonly SubscriptionEntry[];
  withheldIds: ReadonlySet<string>;
}

function emptyTimelineState(scopeKey: string): TimelineState {
  return {
    scopeKey,
    seenThrough: undefined,
    exposedIds: new Set<string>(),
    snapshotVisible: [],
    withheldIds: new Set<string>(),
  };
}

export function useSubscriptionTimeline(api: SubscriptionApi, scope: SubscriptionScope) {
  const queryClient = useQueryClient();
  const scopeKey = scopeIdentity(scope);
  const query = useInfiniteQuery({
    queryKey: [...entriesKey, scope],
    initialPageParam: undefined as string | undefined,
    queryFn: ({ pageParam, signal }) => api.entries(scope, pageParam, signal),
    getNextPageParam: lastPage => lastPage.nextCursor ?? undefined,
    staleTime: 0,
    refetchOnWindowFocus: 'always',
    refetchInterval: 45_000,
    retry: false,
  });
  const entries = useMemo(() => query.data?.pages.flatMap(page => page.items) ?? [], [query.data]);
  const [timelineState, setTimelineState] = useState<TimelineState>(() => emptyTimelineState(scopeKey));
  const active = timelineState.scopeKey === scopeKey ? timelineState : emptyTimelineState(scopeKey);

  useEffect(() => {
    if (query.data === undefined) return;
    if (timelineState.scopeKey !== scopeKey) {
      setTimelineState({
        ...emptyTimelineState(scopeKey),
        seenThrough: latestTimestamp(entries),
      });
      return;
    }
    if (timelineState.seenThrough !== undefined || entries.length === 0) return;
    const nextSeen = latestTimestamp(entries);
    if (!nextSeen) return;
    setTimelineState(previous =>
      previous.scopeKey !== scopeKey || previous.seenThrough !== undefined
        ? previous
        : { ...previous, seenThrough: nextSeen },
    );
  }, [entries, query.data, scopeKey, timelineState.scopeKey, timelineState.seenThrough]);

  const { visible: partitionedVisible, arrivals } = useMemo(
    () => partitionTimeline(entries, active.seenThrough ?? '\uffff', active.exposedIds),
    [entries, active.seenThrough, active.exposedIds],
  );
  const arrivalIds = useMemo(
    () =>
      new Set([
        ...[...active.withheldIds].filter(id => !active.exposedIds.has(id)),
        ...arrivals.map(entry => entry.id),
      ]),
    [active.withheldIds, active.exposedIds, arrivals],
  );
  const visible = useMemo(() => {
    if (!(query.hasNextPage && arrivals.length > 0)) return partitionedVisible;
    // New rows may occupy slots previously filled by the tail of the last fetched page.
    // Preserve that tail until the reader can load it from the current cursor.
    const lastKnown = partitionedVisible.at(-1);
    const lastIndex = active.snapshotVisible.findIndex(entry => entry.id === lastKnown?.id);
    const known = new Set(partitionedVisible.map(entry => entry.id));
    const displaced = active.snapshotVisible
      .slice(lastIndex + 1)
      .filter(entry => !known.has(entry.id))
      .slice(0, arrivals.length);
    return displaced.length > 0 ? [...partitionedVisible, ...displaced] : partitionedVisible;
  }, [partitionedVisible, query.hasNextPage, arrivals.length, active.snapshotVisible]);

  useLayoutEffect(() => {
    setTimelineState(previous => {
      const base =
        previous.scopeKey === scopeKey
          ? previous
          : {
              ...emptyTimelineState(scopeKey),
              seenThrough: query.data === undefined ? undefined : latestTimestamp(entries),
            };
      if (entriesEqual(base.snapshotVisible, visible) && setsEqual(base.withheldIds, arrivalIds)) {
        return previous.scopeKey === scopeKey ? previous : base;
      }
      return { ...base, snapshotVisible: visible, withheldIds: arrivalIds };
    });
  }, [scopeKey, visible, arrivalIds, entries, query.data]);

  const loadMore = useCallback(async (): Promise<readonly SubscriptionPage[]> => {
    const previousCount = query.data?.pages.length ?? 0;
    const result = await query.fetchNextPage({ cancelRefetch: false });
    const addedPages = result.data?.pages.slice(previousCount) ?? [];
    const added = addedPages.flatMap(page => page.items);
    if (added.length) {
      setTimelineState(previous => {
        if (previous.scopeKey !== scopeKey) return previous;
        const nextExposed = new Set([
          ...previous.exposedIds,
          ...added.filter(entry => !arrivalIds.has(entry.id)).map(entry => entry.id),
        ]);
        return { ...previous, exposedIds: nextExposed };
      });
    }
    return addedPages;
  }, [arrivalIds, query, scopeKey]);

  const integratePage = useCallback(
    (page: SubscriptionPage) => {
      const targetKey = [...entriesKey, scope];
      queryClient.setQueryData<InfiniteData<SubscriptionPage>>(targetKey, previous => {
        if (!previous) return previous;
        const lastPage = previous.pages.at(-1);
        const existingIds = new Set(previous.pages.flatMap(item => item.items.map(entry => entry.id)));
        if (lastPage?.nextCursor === page.nextCursor && page.items.every(item => existingIds.has(item.id))) {
          return previous;
        }
        return {
          ...previous,
          pages: [...previous.pages, page],
          pageParams: [...previous.pageParams, lastPage?.nextCursor ?? undefined],
        };
      });
      if (page.items.length) {
        setTimelineState(previous => {
          if (previous.scopeKey !== scopeKey) return previous;
          const nextExposed = new Set([
            ...previous.exposedIds,
            ...page.items.filter(entry => !arrivalIds.has(entry.id)).map(entry => entry.id),
          ]);
          return { ...previous, exposedIds: nextExposed };
        });
      }
    },
    [arrivalIds, queryClient, scope, scopeKey],
  );

  const showArrivals = useCallback(() => {
    setTimelineState(previous => {
      const base = previous.scopeKey === scopeKey ? previous : emptyTimelineState(scopeKey);
      const nextSeen = latestTimestamp(arrivals, base.seenThrough ?? '');
      const nextExposed = new Set([...base.exposedIds, ...arrivals.map(entry => entry.id)]);
      return {
        ...base,
        seenThrough: nextSeen ?? base.seenThrough,
        exposedIds: nextExposed,
        withheldIds: new Set<string>(),
      };
    });
  }, [arrivals, scopeKey]);

  const publishEntry = useCallback(
    async (entry: SubscriptionEntry, fields: readonly SubscriptionEntryField[]) => {
      const updatesRead = fields.includes('read');
      let previousRead: boolean | undefined;
      if (updatesRead) {
        const cachedDetail = queryClient.getQueryData<SubscriptionDetail>(detailKey(entry.id));
        if (cachedDetail) {
          previousRead = cachedDetail.entry.read;
        } else {
          for (const [, data] of queryClient.getQueriesData<InfiniteData<SubscriptionPage>>({ queryKey: entriesKey })) {
            const match = data?.pages.flatMap(page => page.items).find(item => item.id === entry.id);
            if (match) {
              previousRead = match.read;
              break;
            }
          }
        }
      }
      const hadActiveEntriesFetch = queryClient.isFetching({ queryKey: entriesKey }) > 0;
      await queryClient.cancelQueries({ queryKey: entriesKey });
      queryClient.setQueriesData<InfiniteData<SubscriptionPage>>({ queryKey: entriesKey }, previous => {
        if (!previous) return previous;
        return {
          ...previous,
          pages: previous.pages.map(page => ({
            ...page,
            items: page.items.map(item => (item.id === entry.id ? mergeEntryFields(item, entry, fields) : item)),
          })),
        };
      });
      queryClient.setQueryData<SubscriptionDetail>(
        detailKey(entry.id),
        previous => previous && { ...previous, entry: mergeEntryFields(previous.entry, entry, fields) },
      );
      if (hadActiveEntriesFetch) {
        void queryClient.invalidateQueries({ queryKey: entriesKey, refetchType: 'active' });
      }
      if (updatesRead) {
        if (previousRead !== undefined && previousRead !== entry.read) {
          const delta = entry.read ? -1 : 1;
          const hadActiveOverviewFetch = queryClient.isFetching({ queryKey: overviewKey }) > 0;
          await queryClient.cancelQueries({ queryKey: overviewKey });
          queryClient.setQueryData<SubscriptionOverview>(overviewKey, previous => {
            if (!previous) return previous;
            return {
              ...previous,
              sources: previous.sources.map(source =>
                source.id === entry.sourceId
                  ? { ...source, unreadCount: Math.max(0, source.unreadCount + delta) }
                  : source,
              ),
            };
          });
          if (hadActiveOverviewFetch) {
            void queryClient.invalidateQueries({ queryKey: overviewKey, refetchType: 'active' });
          }
        } else if (previousRead === undefined) {
          void queryClient.invalidateQueries({ queryKey: overviewKey });
        }
      }
    },
    [queryClient],
  );

  const syncReadStates = useCallback(async () => {
    const affected = [entriesKey, overviewKey, detailsKey];
    await Promise.all(affected.map(queryKey => queryClient.cancelQueries({ queryKey })));
    await Promise.all(affected.map(queryKey => queryClient.invalidateQueries({ queryKey })));
  }, [queryClient]);

  return { query, visible, arrivals, arrivalIds, showArrivals, loadMore, integratePage, publishEntry, syncReadStates };
}

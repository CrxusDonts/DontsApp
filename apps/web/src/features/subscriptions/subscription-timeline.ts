import {
  type InfiniteData,
  queryOptions,
  skipToken,
  useInfiniteQuery,
  useQuery,
  useQueryClient,
} from '@tanstack/react-query';
import { useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import type { SubscriptionApi, SubscriptionDetail, SubscriptionEntry, SubscriptionPage } from './subscription-api';
import type { SubscriptionScope } from './subscription-location';

export type SubscriptionEntryField = 'read' | 'starred' | 'captureId' | 'captureTrashed';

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

export function useSubscriptionTimeline(api: SubscriptionApi, scope: SubscriptionScope) {
  const queryClient = useQueryClient();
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
  const [seenThrough, setSeenThrough] = useState<string>();
  const [exposedIds, setExposedIds] = useState<ReadonlySet<string>>(() => new Set());
  useEffect(() => {
    if (query.data === undefined || seenThrough !== undefined) return;
    setSeenThrough(
      entries.reduce((latest, entry) => {
        const timestamp = instantOrder(entry.discoveredAt);
        return timestamp > latest ? timestamp : latest;
      }, ''),
    );
  }, [entries, query.data, seenThrough]);

  const { visible, arrivals } = partitionTimeline(entries, seenThrough ?? '\uffff', exposedIds);
  const previousVisible = useRef<SubscriptionEntry[]>([]);
  const withheld = useRef<ReadonlySet<string>>(new Set());
  const arrivalIds = new Set([
    ...[...withheld.current].filter(id => !exposedIds.has(id)),
    ...arrivals.map(entry => entry.id),
  ]);
  if (query.hasNextPage && arrivals.length > 0) {
    // New rows may occupy slots previously filled by the tail of the last fetched page.
    // Preserve that tail until the reader can load it from the current cursor.
    const lastKnown = visible.at(-1);
    const lastIndex = previousVisible.current.findIndex(entry => entry.id === lastKnown?.id);
    const known = new Set(visible.map(entry => entry.id));
    const displaced = previousVisible.current
      .slice(lastIndex + 1)
      .filter(entry => !known.has(entry.id))
      .slice(0, arrivals.length);
    visible.push(...displaced);
  }
  useLayoutEffect(() => {
    previousVisible.current = visible;
    withheld.current = arrivalIds;
  });
  const loadMore = async () => {
    const previousCount = query.data?.pages.length ?? 0;
    const result = await query.fetchNextPage({ cancelRefetch: false });
    const added = result.data?.pages.slice(previousCount).flatMap(page => page.items) ?? [];
    if (added.length) {
      setExposedIds(
        previous => new Set([...previous, ...added.filter(entry => !arrivalIds.has(entry.id)).map(entry => entry.id)]),
      );
    }
  };
  const prepareList = async (continuation: readonly SubscriptionEntry[]) => {
    if (!query.hasNextPage) return;
    const loaded = new Set(entries.map(entry => entry.id));
    if (continuation.some(entry => !loaded.has(entry.id))) await loadMore();
  };
  const showArrivals = () => setExposedIds(previous => new Set([...previous, ...arrivals.map(entry => entry.id)]));
  const publishEntry = async (entry: SubscriptionEntry, fields: readonly SubscriptionEntryField[]) => {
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
    void queryClient.invalidateQueries({ queryKey: overviewKey });
    void queryClient.invalidateQueries({ queryKey: entriesKey });
  };
  const syncReadStates = async () => {
    const affected = [entriesKey, overviewKey, detailsKey];
    await Promise.all(affected.map(queryKey => queryClient.cancelQueries({ queryKey })));
    await Promise.all(affected.map(queryKey => queryClient.invalidateQueries({ queryKey })));
  };
  return { query, visible, arrivals, arrivalIds, showArrivals, loadMore, prepareList, publishEntry, syncReadStates };
}

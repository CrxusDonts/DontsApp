import { useLayoutEffect, useRef, useState } from 'react';
import type { SubscriptionApi, SubscriptionEntry, SubscriptionPage } from './subscription-api';
import type { SubscriptionScope } from './subscription-location';
import { scopeIdentity } from './subscription-timeline';

interface ReadingOrder {
  scopeKey: string;
  entries: readonly SubscriptionEntry[];
  cursor: string | null;
}

export function useSubscriptionReadingOrder({
  api,
  scope,
  entryId,
  visible,
  cursor,
  timelineCursor,
  arrivals,
  loadMore,
  integratePage,
  onOpen,
}: {
  api: SubscriptionApi;
  scope: SubscriptionScope;
  entryId?: string | undefined;
  visible: readonly SubscriptionEntry[];
  cursor: string | null;
  timelineCursor: string | null;
  arrivals: ReadonlySet<string>;
  loadMore: () => Promise<readonly SubscriptionPage[]>;
  integratePage: (page: SubscriptionPage) => void;
  onOpen: (id: string) => void;
}) {
  const scopeKey = scopeIdentity(scope);
  const [order, setOrder] = useState<ReadingOrder>();
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string>();
  const latest = useRef({ arrivals, timelineCursor, loadMore, integratePage });
  useLayoutEffect(() => {
    latest.current = { arrivals, timelineCursor, loadMore, integratePage };
  });
  const request = useRef<AbortController | undefined>(undefined);

  useLayoutEffect(() => {
    setOrder(undefined);
    setLoading(false);
    setError(undefined);
    return () => {
      request.current?.abort();
      request.current = undefined;
    };
  }, [scopeKey]);

  useLayoutEffect(() => {
    setLoading(false);
    setError(undefined);
    return () => {
      request.current?.abort();
      request.current = undefined;
    };
  }, [entryId]);

  const activeOrder = order?.scopeKey === scopeKey ? order : undefined;

  useLayoutEffect(() => {
    if (!entryId && activeOrder) setOrder(undefined);
    if (
      entryId &&
      !activeOrder?.entries.some(entry => entry.id === entryId) &&
      visible.some(entry => entry.id === entryId)
    ) {
      setOrder({ scopeKey, entries: visible, cursor });
    }
  }, [activeOrder, cursor, entryId, scopeKey, visible]);

  // Refilling the live feed may advance its cursor past the next article in this order.
  const current = activeOrder ?? { scopeKey, entries: visible, cursor };
  const open = (id: string) => {
    if (!entryId || !current.entries.some(entry => entry.id === id)) {
      setOrder({ scopeKey, entries: visible, cursor });
    }
    onOpen(id);
  };

  const continueAfterTail = async () => {
    if (!current.cursor || request.current) return;
    const controller = new AbortController();
    request.current = controller;
    setLoading(true);
    setError(undefined);
    let nextCursor: string | null = current.cursor;
    const known = new Set(current.entries.map(entry => entry.id));
    try {
      while (nextCursor) {
        if (nextCursor === latest.current.timelineCursor) {
          const added = await latest.current.loadMore();
          if (controller.signal.aborted) return;
          if (!added.length) break;
          const addedItems = added.flatMap(page => page.items);
          nextCursor = added.at(-1)?.nextCursor ?? null;
          const continuation = addedItems.filter(
            entry => !known.has(entry.id) && !latest.current.arrivals.has(entry.id),
          );
          const first = continuation[0];
          if (first) {
            setOrder({ scopeKey, entries: [...current.entries, ...continuation], cursor: nextCursor });
            onOpen(first.id);
            return;
          }
          continue;
        }
        const page = await api.entries(scope, nextCursor, controller.signal);
        if (controller.signal.aborted) return;
        nextCursor = page.nextCursor ?? null;
        const continuation = page.items.filter(entry => !known.has(entry.id) && !latest.current.arrivals.has(entry.id));
        const first = continuation[0];
        if (first) {
          latest.current.integratePage(page);
          setOrder({ scopeKey, entries: [...current.entries, ...continuation], cursor: nextCursor });
          onOpen(first.id);
          return;
        }
      }
      setOrder({ ...current, cursor: nextCursor });
    } catch {
      if (!controller.signal.aborted) setError('未能加载下一篇，可重试。');
    } finally {
      if (request.current === controller) {
        request.current = undefined;
        setLoading(false);
      }
    }
  };

  return { ...current, open, continueAfterTail, loading, error };
}

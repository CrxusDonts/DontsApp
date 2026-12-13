import { useLayoutEffect, useRef, useState } from 'react';
import type { SubscriptionApi, SubscriptionEntry } from './subscription-api';
import type { SubscriptionScope } from './subscription-location';

interface ReadingOrder {
  entries: readonly SubscriptionEntry[];
  cursor: string | null;
}

export function useSubscriptionReadingOrder({
  api,
  scope,
  entryId,
  visible,
  cursor,
  arrivals,
  prepareList,
  onOpen,
}: {
  api: SubscriptionApi;
  scope: SubscriptionScope;
  entryId?: string | undefined;
  visible: readonly SubscriptionEntry[];
  cursor: string | null;
  arrivals: ReadonlySet<string>;
  prepareList: (entries: readonly SubscriptionEntry[]) => Promise<unknown>;
  onOpen: (id: string) => void;
}) {
  const [order, setOrder] = useState<ReadingOrder>();
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string>();
  const latest = useRef({ arrivals, prepareList });
  useLayoutEffect(() => {
    latest.current = { arrivals, prepareList };
  });
  const request = useRef<AbortController | undefined>(undefined);

  useLayoutEffect(() => {
    setLoading(false);
    setError(undefined);
    return () => {
      request.current?.abort();
      request.current = undefined;
    };
  }, [entryId]);

  useLayoutEffect(() => {
    if (!entryId && order) setOrder(undefined);
    if (entryId && !order?.entries.some(entry => entry.id === entryId) && visible.some(entry => entry.id === entryId)) {
      setOrder({ entries: visible, cursor });
    }
  });

  // Refilling the live feed may advance its cursor past the next article in this order.
  const current = order ?? { entries: visible, cursor };
  const open = (id: string) => {
    if (!entryId || !current.entries.some(entry => entry.id === id)) {
      setOrder({ entries: visible, cursor });
    }
    onOpen(id);
  };

  const continueAfterTail = async () => {
    if (!current.cursor || request.current) return;
    const controller = new AbortController();
    request.current = controller;
    setLoading(true);
    setError(undefined);
    let cursor: string | null = current.cursor;
    const known = new Set(current.entries.map(entry => entry.id));
    try {
      while (cursor) {
        const page = await api.entries(scope, cursor, controller.signal);
        if (controller.signal.aborted) return;
        cursor = page.nextCursor ?? null;
        const continuation = page.items.filter(entry => !known.has(entry.id) && !latest.current.arrivals.has(entry.id));
        const first = continuation[0];
        if (first) {
          await latest.current.prepareList(continuation);
          if (controller.signal.aborted) return;
          setOrder({ entries: [...current.entries, ...continuation], cursor });
          onOpen(first.id);
          return;
        }
      }
      setOrder({ ...current, cursor });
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

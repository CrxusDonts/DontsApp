import { type RefObject, useLayoutEffect, useRef } from 'react';
import type { SubscriptionEntry } from './subscription-api';

interface ListPosition {
  first: string;
  following: string[];
  offset: number;
}

function storedPosition(list: HTMLDivElement): ListPosition | undefined {
  const rows = [...list.querySelectorAll<HTMLElement>('[data-subscription-row]')];
  const top = list.getBoundingClientRect().top;
  const start = rows.findIndex(row => row.getBoundingClientRect().bottom > top);
  const first = rows[start];
  if (!first?.dataset.subscriptionRow) return undefined;
  return {
    first: first.dataset.subscriptionRow,
    following: rows.slice(start + 1).map(row => row.dataset.subscriptionRow!),
    offset: first.getBoundingClientRect().top - top,
  };
}

function restorePosition(
  list: HTMLDivElement,
  spacer: HTMLDivElement,
  position: ListPosition,
): HTMLElement | undefined {
  const rows = [...list.querySelectorAll<HTMLElement>('[data-subscription-row]')];
  const first =
    rows.find(row => row.dataset.subscriptionRow === position.first) ??
    position.following.map(id => rows.find(row => row.dataset.subscriptionRow === id)).find(Boolean);
  if (!first) return undefined;
  const target = Math.max(
    0,
    list.scrollTop + first.getBoundingClientRect().top - list.getBoundingClientRect().top - position.offset,
  );
  const maxWithoutSpacer = list.scrollHeight - list.clientHeight - spacer.offsetHeight;
  const nextHeight = `${Math.ceil(Math.max(0, target - maxWithoutSpacer))}px`;
  if (spacer.style.height !== nextHeight) spacer.style.height = nextHeight;
  list.scrollTop = target;
  return first;
}

export function useSubscriptionListPosition(
  list: RefObject<HTMLDivElement | null>,
  spacer: RefObject<HTMLDivElement | null>,
  entries: readonly SubscriptionEntry[],
  hidden: boolean,
  selectedId?: string,
  scopeKey = '',
) {
  const lastPosition = useRef<ListPosition | undefined>(undefined);
  const returning = useRef(false);
  const wasHidden = useRef(hidden);
  const previousScope = useRef(scopeKey);
  const restoredId = useRef<string | undefined>(undefined);
  const fingerprint = entries.map(entry => entry.id).join(' ');
  const remember = () => {
    if (!hidden && list.current?.clientHeight) lastPosition.current = storedPosition(list.current);
  };

  useLayoutEffect(() => {
    if (previousScope.current !== scopeKey) {
      previousScope.current = scopeKey;
      lastPosition.current = undefined;
      restoredId.current = undefined;
      if (spacer.current && spacer.current.style.height !== '0px') spacer.current.style.height = '0px';
      if (list.current) list.current.scrollTop = 0;
    }
    returning.current = wasHidden.current && !hidden;
    wasHidden.current = hidden;
    if (hidden || !list.current || !spacer.current) return;
    const position = lastPosition.current;
    const restored = position && restorePosition(list.current, spacer.current, position);
    if (returning.current) {
      restoredId.current = restored?.dataset.subscriptionRow;
      (restored ?? list.current).focus({ preventScroll: true });
    }
    lastPosition.current = storedPosition(list.current) ?? position;
  }, [hidden, list, spacer, fingerprint, scopeKey]);

  useLayoutEffect(() => {
    if (!selectedId || hidden || !list.current || restoredId.current === selectedId) return;
    const scrollport = list.current;
    const row = scrollport.querySelector<HTMLElement>(`[data-subscription-row="${CSS.escape(selectedId)}"]`);
    if (!row) return;
    const view = scrollport.getBoundingClientRect();
    const rect = row.getBoundingClientRect();
    if (rect.top < view.top) scrollport.scrollTop += rect.top - view.top;
    else if (rect.bottom > view.bottom) scrollport.scrollTop += rect.bottom - view.bottom;
  }, [selectedId, hidden, list]);

  return remember;
}

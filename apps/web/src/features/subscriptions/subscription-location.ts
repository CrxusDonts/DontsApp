export type SubscriptionView = 'all' | 'unread' | 'starred';

export interface SubscriptionScope {
  view: SubscriptionView;
  sourceId?: string;
  groupId?: string;
  archived?: boolean;
  q?: string;
}

export interface SubscriptionSearch extends SubscriptionScope {
  entry?: string;
}

export const subscriptionViewLabels: Record<SubscriptionView, string> = {
  all: '全部',
  unread: '未读',
  starred: '星标',
};

function id(value: unknown): string | undefined {
  if (typeof value !== 'string') return undefined;
  return /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i.test(value) ? value : undefined;
}

export function parseSubscriptionSearch(search: Record<string, unknown>): SubscriptionSearch {
  const view = search.view === 'all' || search.view === 'starred' ? search.view : 'unread';
  const sourceId = id(search.sourceId);
  const groupId = id(search.groupId);
  const entry = id(search.entry);
  const q = typeof search.q === 'string' ? search.q.trim().slice(0, 200) : '';
  return {
    view,
    ...(sourceId ? { sourceId } : groupId ? { groupId } : {}),
    ...(search.archived === true || search.archived === 'true' ? { archived: true } : {}),
    ...(q ? { q } : {}),
    ...(entry ? { entry } : {}),
  };
}

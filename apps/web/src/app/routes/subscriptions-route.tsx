import { getRouteApi, useNavigate, useRouter } from '@tanstack/react-router';
import { useCallback, useMemo } from 'react';
import type { SubscriptionScope } from '../../features/subscriptions/subscription-location';
import { SubscriptionWorkbench } from '../../features/subscriptions/subscription-workbench';

const route = getRouteApi('/_workspace/subscriptions');

export function SubscriptionsRoute() {
  const { entry, view, sourceId, groupId, archived, q } = route.useSearch();
  const scope = useMemo<SubscriptionScope>(
    () => ({
      view,
      ...(sourceId ? { sourceId } : groupId ? { groupId } : {}),
      ...(archived ? { archived } : {}),
      ...(q ? { q } : {}),
    }),
    [view, sourceId, groupId, archived, q],
  );
  const router = useRouter();
  const navigate = useNavigate({ from: '/subscriptions' });
  const open = useCallback(
    (id: string) => {
      if (entry === id) return;
      void navigate({
        search: { ...scope, entry: id },
        replace: Boolean(entry),
        state: previous => ({ ...previous, subscriptionListHistory: !entry || previous.subscriptionListHistory }),
        resetScroll: false,
      });
    },
    [entry, navigate, scope],
  );
  const close = useCallback(() => {
    if (router.state.location.state.subscriptionListHistory) router.history.back();
    else void navigate({ search: scope, replace: true, resetScroll: false });
  }, [navigate, router, scope]);
  const changeScope = useCallback(
    (next: SubscriptionScope) => {
      void navigate({
        search: next,
        replace: Boolean(entry),
        state: previous => ({ ...previous, subscriptionListHistory: undefined }),
        resetScroll: false,
      });
    },
    [entry, navigate],
  );
  const openCapture = useCallback(
    (captureId: string, trashed: boolean) => {
      void navigate({ to: '/captures/$captureId', params: { captureId }, search: trashed ? { view: 'trashed' } : {} });
    },
    [navigate],
  );
  return (
    <SubscriptionWorkbench
      scope={scope}
      entryId={entry}
      onOpen={open}
      onClose={close}
      onScopeChange={changeScope}
      onOpenCapture={openCapture}
    />
  );
}

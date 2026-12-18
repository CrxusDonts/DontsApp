import { type BackendComponents, backendData } from '@dontsapp/api-client';
import { useMemo } from 'react';
import { useBackendClient } from '../../app/providers';
import type { SubscriptionScope } from './subscription-location';

type Schemas = BackendComponents['schemas'];
export type SubscriptionSource = Schemas['SubscriptionSource'];
export type SubscriptionGroup = Schemas['SubscriptionGroup'];
export type SubscriptionOverview = Schemas['SubscriptionOverview'];
export type SubscriptionCandidate = Schemas['SubscriptionCandidate'];
export type SubscriptionEntry = Schemas['SubscriptionEntry'];
export type SubscriptionDetail = Schemas['SubscriptionDetail'];
export type SubscriptionPage = Schemas['SubscriptionPage'];
export type SubscriptionBatch = Schemas['SubscriptionBatch'];
export type SubscriptionSaveRequest = Schemas['SubscriptionSaveRequest'];
export type SubscriptionStateRequest = Schemas['SubscriptionStateRequest'];
export type SubscriptionOpmlExport = Schemas['SubscriptionOpmlExport'];
export type SubscriptionOpmlImportResult = Schemas['SubscriptionOpmlImportResult'];

function subscriptionApi(client: ReturnType<typeof useBackendClient>) {
  const path = (id: string) => ({ params: { path: { id } } });
  return {
    overview: async (signal: AbortSignal) => backendData(await client.GET('/api/v1/subscriptions', { signal })),
    discover: async (url: string) =>
      backendData(await client.POST('/api/v1/subscriptions/discover', { body: { url } })),
    createSource: async (feedUrl: string, groupId?: string) =>
      backendData(
        await client.POST('/api/v1/subscriptions/sources', { body: { feedUrl, ...(groupId ? { groupId } : {}) } }),
      ),
    patchSource: async (id: string, body: Schemas['SubscriptionSourceRequest']) =>
      backendData(await client.PATCH('/api/v1/subscriptions/sources/{id}', { ...path(id), body })),
    deleteSource: async (id: string) =>
      backendData(await client.DELETE('/api/v1/subscriptions/sources/{id}', path(id))),
    createGroup: async (name: string) =>
      backendData(await client.POST('/api/v1/subscriptions/groups', { body: { name } })),
    renameGroup: async (id: string, name: string) =>
      backendData(await client.PATCH('/api/v1/subscriptions/groups/{id}', { ...path(id), body: { name } })),
    deleteGroup: async (id: string) => backendData(await client.DELETE('/api/v1/subscriptions/groups/{id}', path(id))),
    refresh: async (sourceId?: string) =>
      backendData(await client.POST('/api/v1/subscriptions/refresh', { body: sourceId ? { sourceId } : {} })),
    entries: async (scope: SubscriptionScope, cursor: string | undefined, signal: AbortSignal) =>
      backendData(
        await client.GET('/api/v1/subscriptions/entries', {
          params: { query: { ...scope, ...(cursor ? { cursor } : {}) } },
          signal,
        }),
      ),
    detail: async (id: string, signal?: AbortSignal) =>
      backendData(
        await client.GET('/api/v1/subscriptions/entries/{id}', { ...path(id), ...(signal ? { signal } : {}) }),
      ),
    state: async (id: string, body: SubscriptionStateRequest) =>
      backendData(await client.PATCH('/api/v1/subscriptions/entries/{id}', { ...path(id), body })),
    extract: async (id: string) =>
      backendData(await client.POST('/api/v1/subscriptions/entries/{id}/extract', path(id))),
    save: async (id: string, body: SubscriptionSaveRequest) =>
      backendData(await client.POST('/api/v1/subscriptions/entries/{id}/save', { ...path(id), body })),
    previewBatch: async (body: SubscriptionScope) =>
      backendData(await client.POST('/api/v1/subscriptions/read-batches', { body })),
    applyBatch: async (id: string) =>
      backendData(await client.POST('/api/v1/subscriptions/read-batches/{id}/apply', path(id))),
    undoBatch: async (id: string) =>
      backendData(await client.POST('/api/v1/subscriptions/read-batches/{id}/undo', path(id))),
    exportOpml: async () => backendData(await client.GET('/api/v1/subscriptions/opml')),
    importOpml: async (opmlXml: string) =>
      backendData(await client.POST('/api/v1/subscriptions/opml/import', { body: { opmlXml } })),
  };
}

export type SubscriptionApi = ReturnType<typeof subscriptionApi>;

export function useSubscriptionApi(): SubscriptionApi {
  const client = useBackendClient();
  return useMemo(() => subscriptionApi(client), [client]);
}

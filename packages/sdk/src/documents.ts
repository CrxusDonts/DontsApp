import type { BackendComponents } from '@dontsapp/api-client';
import type { ClientTransport } from './client.js';
import { withCreationRecovery } from './write-outcomes.js';

export function createDocumentClient(call: ClientTransport['call']) {
  return {
    list: () => call(client => client.GET('/api/v1/documents')),
    get: (id: string) => call(client => client.GET('/api/v1/documents/{id}', { params: { path: { id } } })),
    create: (body: BackendComponents['schemas']['CreateDocumentRequest']) =>
      withCreationRecovery(
        body.operationId,
        '请使用同一 operationId 和文档内容重试。',
        call(client => client.POST('/api/v1/documents', { body })),
      ),
    save: (id: string, body: BackendComponents['schemas']['SaveDocumentRequest']) =>
      call(client => client.PUT('/api/v1/documents/{id}', { params: { path: { id } }, body })),
    tree: () => call(client => client.GET('/api/v1/document-tree')),
    move: (id: string, body: BackendComponents['schemas']['MoveDocumentTreeRequest']) =>
      call(client => client.PUT('/api/v1/document-tree/{id}/position', { params: { path: { id } }, body })),
    trash: (id: string, body: { baseRevision: number }) =>
      call(client => client.POST('/api/v1/documents/{id}/trash', { params: { path: { id } }, body })),
    restore: (id: string, body: { baseRevision: number }) =>
      call(client => client.POST('/api/v1/trash/{id}/restore', { params: { path: { id } }, body })),
    versions: (id: string, limit = 50, cursor?: string) =>
      call(client =>
        client.GET('/api/v1/documents/{id}/versions', {
          params: { path: { id }, query: { limit, ...(cursor ? { cursor } : {}) } },
        }),
      ),
    checkpoint: (id: string, body: BackendComponents['schemas']['CheckpointRequest']) =>
      call(client => client.POST('/api/v1/documents/{id}/versions', { params: { path: { id } }, body })),
    version: (id: string, revision: number) =>
      call(client => client.GET('/api/v1/documents/{id}/versions/{revision}', { params: { path: { id, revision } } })),
    restoreVersion: (id: string, revision: number, baseRevision: number) =>
      call(client =>
        client.POST('/api/v1/documents/{id}/versions/{revision}/restore', {
          params: { path: { id, revision } },
          body: { baseRevision },
        }),
      ),
    markdown: (id: string) =>
      call(client => client.GET('/api/v1/documents/{id}/markdown', { params: { path: { id } } })),
    previewMarkdown: (markdown: string) =>
      call(client => client.POST('/api/v1/documents/markdown/preview', { body: { markdown } })),
    backlinks: (id: string) =>
      call(client => client.GET('/api/v1/documents/{id}/backlinks', { params: { path: { id } } })),
    attachments: (id: string) =>
      call(client => client.GET('/api/v1/documents/{id}/attachments', { params: { path: { id } } })),
    attach: (id: string, assetId: string) =>
      call(client =>
        client.POST('/api/v1/documents/{id}/attachments', { params: { path: { id } }, body: { assetId } }),
      ),
    detach: (id: string, assetId: string) =>
      call(client =>
        client.DELETE('/api/v1/documents/{id}/attachments/{assetId}', { params: { path: { id, assetId } } }),
      ),
    outboundLinks: (id: string) =>
      call(client => client.GET('/api/v1/documents/{id}/outbound-links', { params: { path: { id } } })),
    tags: (id: string) => call(client => client.GET('/api/v1/documents/{id}/tags', { params: { path: { id } } })),
    setTags: (id: string, tagIds: string[]) =>
      call(client => client.PUT('/api/v1/documents/{id}/tags', { params: { path: { id } }, body: { tagIds } })),
  };
}

export function createTagClient(call: ClientTransport['call']) {
  return {
    list: () => call(client => client.GET('/api/v1/tags')),
    get: (id: string) => call(client => client.GET('/api/v1/tags/{id}', { params: { path: { id } } })),
    create: (name: string) => call(client => client.POST('/api/v1/tags', { body: { name } })),
    rename: (id: string, name: string) =>
      call(client => client.PUT('/api/v1/tags/{id}', { params: { path: { id } }, body: { name } })),
    delete: (id: string) => call(client => client.DELETE('/api/v1/tags/{id}', { params: { path: { id } } })),
  };
}

export function createNavigationClient(call: ClientTransport['call']) {
  return {
    get: () => call(client => client.GET('/api/v1/navigation')),
    favorite: (id: string, favorite: boolean) =>
      call(client => client.PUT('/api/v1/documents/{id}/favorite', { params: { path: { id } }, body: { favorite } })),
    visit: (id: string) => call(client => client.POST('/api/v1/documents/{id}/visit', { params: { path: { id } } })),
  };
}

export function createSettingsClient(call: ClientTransport['call']) {
  return {
    get: () => call(client => client.GET('/api/v1/settings/preferences')),
    patch: (body: BackendComponents['schemas']['PreferencesPatch']) =>
      call(client => client.PATCH('/api/v1/settings/preferences', { body })),
  };
}

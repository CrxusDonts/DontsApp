import type { Page, Route } from '@playwright/test';
import type {
  SubscriptionCandidate,
  SubscriptionDetail,
  SubscriptionEntry,
  SubscriptionGroup,
  SubscriptionSource,
} from '../../../src/features/subscriptions/subscription-api';

export function rssId(value: number): string {
  return `47000000-0000-4000-8000-${String(value).padStart(12, '0')}`;
}

export const firstTitle = '一次请求为什么执行了两遍？';
export const summaryTitle = '把等待时间还给用户';
export const feedUrl = 'https://journal.example.test/feed.xml';
export const savedCard = rssId(300);
const groupId = rssId(200);
const sourceId = rssId(100);
const otherSourceId = rssId(101);
const discoveredAt = '2026-12-13T02:00:00Z';

function success(route: Route, data: unknown) {
  return route.fulfill({ json: { code: 'success', desc: '成功', data } });
}

function issue(route: Route, status: number, code: string, desc: string) {
  return route.fulfill({ status, json: { code, desc, data: null } });
}

const intro =
  '用户只点了一次保存，数据库里却多出了两条记录。我们刚开始怀疑是按钮，直到把浏览器和服务端的时间线放在一起。';
const article = `${intro}

## 消失的那次响应

第一次请求已经写入数据库。服务端准备回信的时候，手机从无线网络切到了移动网络。客户端一直没能收到那句「已保存」。

> 同一次保存始终带着同一个编号。

\`\`\`text
客户端 → 服务端 → 数据库
        响应丢失
\`\`\`

### 给每次保存一个编号

三秒后，同一份内容又被送了一遍。对服务端来说，这是一条完全合法的新请求。

[参考原文](https://journal.example.test/notes) · [不安全链接](javascript:alert%281%29)
![插图替代文字](https://untrusted-images.example.test/pixel.gif)

<img src="https://untrusted-images.example.test/html.gif">
<script>window.unsafeSubscriptionContentRan = true;</script>

| 操作 | 结果 |
| --- | --- |
| 重试 | 同一个编号 |
`;
const paragraph =
  '后来再做断网测试时，两条请求依旧出现在日志里。这一次，数据库里只留下了一条记录。我们逐步核对每次请求的生命周期，才知道哪些行为属于同一次保存。';
const longArticle =
  article +
  Array.from({ length: 16 }, (_, index) => `\n\n### 现场记录 ${index + 1}\n\n${paragraph} ${paragraph}`).join('');

export function rssEntry(value: number, overrides: Partial<SubscriptionEntry> = {}): SubscriptionEntry {
  return {
    id: rssId(value),
    sourceId,
    sourceTitle: value % 3 ? '工程手记' : '界面观察',
    title: value === 1 ? firstTitle : value === 2 ? summaryTitle : `工程观察 ${String(value).padStart(2, '0')}`,
    author: value === 1 ? '林舟' : null,
    url: `https://journal.example.test/posts/${value}`,
    publishedAt: value === 4 ? null : new Date(Date.parse('2026-12-13T01:40:00Z') - value * 60_000).toISOString(),
    discoveredAt,
    preview:
      value === 1 ? '用户只点了一次保存，数据库里却多出了两条记录。' : '沿着一条具体的操作路径，检查状态何时生效。',
    contentKind: value === 2 ? 'summary' : 'body',
    read: false,
    starred: false,
    captureId: null,
    captureTrashed: false,
    ...overrides,
  };
}

const feed: SubscriptionCandidate = {
  title: '工程手记',
  feedUrl,
  siteUrl: 'https://journal.example.test/',
  recentTitles: [firstTitle, summaryTitle],
};
const secondFeed: SubscriptionCandidate = {
  title: '界面观察',
  feedUrl: 'https://journal.example.test/interface.xml',
  siteUrl: 'https://journal.example.test/',
  recentTitles: ['一行字的宽度'],
};

export async function setupSubscriptionFixture(
  page: Page,
  options: { width: number; empty?: boolean; dark?: boolean; longSummary?: boolean; saveFirstFailure?: boolean },
) {
  await page.setViewportSize({ width: options.width, height: 860 });
  await page.addInitScript(() => {
    const origin = location.origin;
    localStorage.setItem(
      'dontsapp:backend:session:v1:' + encodeURIComponent(origin),
      JSON.stringify({
        protocol: 'opaque-bearer-v1',
        origin,
        sessionId: 'rss-fixture',
        token: 'rss-fixture-only',
        expiresAt: '2099-01-01T00:00:00Z',
        user: { id: 'rss-fixture', email: 'rss-fixture@example.test' },
      }),
    );
  });
  const entries = Array.from({ length: 24 }, (_, i) => rssEntry(i + 1, { read: i > 21 }));
  const makeSource = (id: string, candidate: SubscriptionCandidate, group = groupId): SubscriptionSource => ({
    id,
    title: candidate.title,
    feedUrl: candidate.feedUrl,
    siteUrl: candidate.siteUrl,
    groupId: group,
    active: true,
    unreadCount: 0,
    refreshing: false,
    lastError: null,
    lastSuccessAt: discoveredAt,
  });
  const groups: SubscriptionGroup[] = [{ id: groupId, name: '工程' }];
  const sources = options.empty ? [] : [makeSource(sourceId, feed), makeSource(otherSourceId, secondFeed)];
  const readCalls: { id: string; read: boolean }[] = [];
  const sourceCreates: object[] = [];
  const sourcePatches: object[] = [];
  const entriesCursors: (string | null)[] = [];
  const saveRequests: object[] = [];
  const failDetails = new Set<string>();
  const externalRequests: string[] = [];
  const batches = new Map<string, { ids: string[]; stamps?: Map<string, number> }>();
  const stamps = new Map<string, number>();
  let stamp = 0;
  let extracted = false;
  let extractAttempt = 0;
  let remainLost = true;
  let failFirstSave = options.saveFirstFailure;
  let theme = options.dark ? 'dark' : 'light';
  let refreshes = 0;
  let batchNumber = 0;
  const changeReading = (entry: SubscriptionEntry, read: boolean) => {
    entry.read = read;
    stamps.set(entry.id, ++stamp);
  };
  const matches = (scope: URLSearchParams) => {
    const q = scope.get('q')?.trim().toLowerCase() ?? '';
    return entries.filter(entry => {
      const source = sources.find(item => item.id === entry.sourceId);
      if (!source || (scope.get('sourceId') && entry.sourceId !== scope.get('sourceId'))) return false;
      if (scope.get('groupId') && source.groupId !== scope.get('groupId')) return false;
      const archived = scope.get('archived') === 'true';
      const view = scope.get('view');
      if (archived ? source.active : !source.active && view !== 'starred') return false;
      if (q) {
        const hay = `${entry.title}\n${entry.author ?? ''}\n${entry.preview}\n${source.title}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return view === 'starred' ? entry.starred : view === 'all' || !entry.read;
    });
  };
  const detail = (entry: SubscriptionEntry): SubscriptionDetail => ({
    entry,
    version: rssId(1000 + (extracted ? 1 : 0)),
    markdown:
      entry.id === rssId(2)
        ? '这里只是来源先发出的文章摘要。' + (options.longSummary ? '延长摘要供摘录。'.repeat(3200) : '')
        : longArticle,
    contentKind: entry.id === rssId(2) ? 'summary' : 'body',
    extractedMarkdown: extracted && entry.id === rssId(2) ? '## 一次完整的等待体验\n\n这里是按需提取的正文。' : null,
  });
  const capture = {
    id: savedCard,
    title: summaryTitle,
    displayTitle: summaryTitle,
    rawText: '这里是按需提取的正文。',
    kind: 'note',
    revision: 1,
    assets: [],
    tags: [],
    entryCount: 0,
    latestEntry: null,
    entries: [],
    pinned: false,
    archived: false,
    trashedAt: null,
    createdAt: discoveredAt,
    updatedAt: discoveredAt,
  };

  await page.route('https://untrusted-images.example.test/**', async route => {
    externalRequests.push(route.request().url());
    await route.abort();
  });
  await page.route('**/api/v1/**', async route => {
    const request = route.request();
    const method = request.method();
    const url = new URL(request.url());
    const requestPath = url.pathname.replace('/api/v1', '');
    if (requestPath === '/auth/me')
      return success(route, { id: 'rss-fixture', email: 'rss-fixture@example.test', displayName: '林舟' });
    if (requestPath === '/settings/preferences') {
      if (method !== 'GET') theme = request.postDataJSON().theme ?? theme;
      return success(route, { theme, documentFont: 'sans', documentWidth: 'standard' });
    }
    if (requestPath === '/captures') return success(route, { items: [capture], nextCursor: null });
    if (requestPath === '/captures/stats') return success(route, { total: 1, pinned: 0, archived: 0, trashed: 0 });
    if (requestPath === '/captures/tags') return success(route, { items: [] });
    if (requestPath === `/captures/${savedCard}`) return success(route, capture);
    if (!requestPath.startsWith('/subscriptions')) return success(route, []);
    const path = requestPath.slice('/subscriptions'.length);

    if (path === '')
      return success(route, {
        groups,
        sources: sources.map(source => ({
          ...source,
          unreadCount: entries.filter(entry => entry.sourceId === source.id && !entry.read).length,
        })),
      });
    if (path === '/discover') {
      const { url } = request.postDataJSON();
      return success(route, { candidates: url === feedUrl ? [feed] : [feed, secondFeed] });
    }
    if (path === '/sources') {
      const body = request.postDataJSON();
      sourceCreates.push(body);
      const candidate = body.feedUrl === feedUrl ? feed : secondFeed;
      const source =
        sources.find(item => item.feedUrl === body.feedUrl) ??
        makeSource(body.feedUrl === feedUrl ? sourceId : otherSourceId, candidate, body.groupId);
      if (!sources.includes(source)) sources.push(source);
      source.active = true;
      return success(route, source);
    }
    if (path.startsWith('/sources/')) {
      const source = sources.find(item => path.endsWith(item.id))!;
      if (method === 'DELETE') {
        sources.splice(sources.indexOf(source), 1);
        return success(route, null);
      }
      const patch = request.postDataJSON();
      sourcePatches.push(patch);
      if (
        Object.keys(patch).length !== 1 ||
        !(
          typeof patch.active === 'boolean' ||
          patch.groupId === null ||
          typeof patch.groupId === 'string' ||
          patch.title === null ||
          typeof patch.title === 'string'
        )
      ) {
        return issue(route, 400, 'fixture_invalid_source_patch', '每次只能修改来源状态、分组或名称');
      }
      if ('title' in patch) {
        source.title = patch.title ? String(patch.title) : feed.title;
      } else {
        Object.assign(source, patch);
      }
      return success(route, source);
    }
    if (path === '/opml') {
      return success(route, { opmlXml: '<opml version="2.0"><body/></opml>', sourceCount: sources.length });
    }
    if (path === '/opml/import') {
      return success(route, { total: 1, added: 1, reactivated: 0, skipped: 0, failed: [] });
    }
    if (path === '/groups') {
      const group = { id: rssId(200 + groups.length), name: request.postDataJSON().name };
      groups.push(group);
      return success(route, group);
    }
    if (path.startsWith('/groups/')) {
      const group = groups.find(item => path.endsWith(item.id))!;
      if (method === 'DELETE') {
        groups.splice(groups.indexOf(group), 1);
        sources
          .filter(source => source.groupId === group.id)
          .forEach(source => {
            source.groupId = null;
          });
        return success(route, null);
      }
      group.name = request.postDataJSON().name;
      return success(route, group);
    }
    if (path === '/refresh') {
      refreshes++;
      return success(route, { count: 1 });
    }
    if (path === '/entries') {
      const items = matches(url.searchParams);
      const cursor = url.searchParams.get('cursor');
      entriesCursors.push(cursor);
      const anchor = cursor ? entries.findIndex(item => item.id === cursor) : -1;
      // The real keyset cursor keeps its position even when the anchor leaves the filter.
      const start = cursor ? items.filter(item => entries.indexOf(item) <= anchor).length : 0;
      const result = items.slice(start, start + 9);
      return success(route, { items: result, nextCursor: items.length > start + 9 ? result.at(-1)?.id : null });
    }
    if (path.startsWith('/entries/')) {
      const [, , id, action] = path.split('/');
      const entry = entries.find(item => item.id === id)!;
      if (action === 'extract') {
        if (++extractAttempt === 1) return issue(route, 504, 'upstream_timeout', '模拟提取超时');
        extracted = true;
        return success(route, detail(entry));
      }
      if (action === 'save') {
        saveRequests.push(request.postDataJSON());
        if (failFirstSave) {
          failFirstSave = false;
          return route.abort('failed');
        }
        entry.captureId = savedCard;
        if (remainLost) {
          remainLost = false;
          return route.abort('failed');
        }
        return success(route, { captureId: savedCard, trashed: false });
      }
      if (method === 'PATCH') {
        const patch = request.postDataJSON();
        if (patch.read !== undefined) {
          readCalls.push({ id: entry.id, read: patch.read });
          changeReading(entry, patch.read);
        }
        if (patch.starred !== undefined) entry.starred = patch.starred;
        return success(route, entry);
      }
      if (failDetails.has(entry.id)) return issue(route, 503, 'fixture_unavailable', '文章暂时不可用');
      return success(route, detail(entry));
    }
    if (path === '/read-batches') {
      const id = rssId(500 + ++batchNumber);
      const ids = matches(new URLSearchParams(request.postDataJSON()))
        .filter(entry => !entry.read)
        .map(entry => entry.id);
      batches.set(id, { ids });
      return success(route, { id, count: ids.length });
    }
    if (path.startsWith('/read-batches/')) {
      const [, , id, action] = path.split('/');
      const batch = id ? batches.get(id) : undefined;
      if (!batch) return issue(route, 404, 'fixture_missing_batch', '夹具没有这个批次');
      const modified = new Map<string, number>();
      for (const entry of entries) {
        if (action === 'apply' && batch.ids.includes(entry.id) && !entry.read) {
          changeReading(entry, true);
          modified.set(entry.id, stamps.get(entry.id)!);
        }
        if (action === 'undo' && batch.stamps?.get(entry.id) === stamps.get(entry.id) && batch.stamps?.has(entry.id)) {
          changeReading(entry, false);
          modified.set(entry.id, stamps.get(entry.id)!);
        }
      }
      if (action === 'apply') batch.stamps = modified;
      return success(route, { count: modified.size });
    }
    return issue(route, 404, 'fixture_missing_endpoint', '夹具没有这个端点');
  });
  const addArrival = (afterEntry?: string) => {
    const entry = rssEntry(99, {
      title: '确认期间新到的文章',
      discoveredAt: '2026-12-13T03:00:00.123456Z',
      publishedAt: '2026-12-13T03:00:00Z',
    });
    const index = afterEntry ? entries.findIndex(item => item.id === afterEntry) + 1 : 0;
    entries.splice(index, 0, entry);
    return entry;
  };
  return {
    entries,
    sources,
    groups,
    readCalls,
    sourceCreates,
    sourcePatches,
    entriesCursors,
    failDetails,
    externalRequests,
    saveRequests,
    changeReading,
    addArrival,
    refreshCount: () => refreshes,
  };
}

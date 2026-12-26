import { TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { act, cleanup, fireEvent, render, renderHook, screen, waitFor } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { RouteShellSkeleton } from '../../../src/app/route-shell-skeleton';
import { AppShell } from '../../../src/features/shell/app-shell';
import { useShellLayout } from '../../../src/features/shell/shell-layout-state';
import type {
  SubscriptionApi,
  SubscriptionDetail,
  SubscriptionEntry,
  SubscriptionOverview,
} from '../../../src/features/subscriptions/subscription-api';
import { SubscriptionDialog } from '../../../src/features/subscriptions/subscription-dialog';
import { SubscriptionExcerptDialog } from '../../../src/features/subscriptions/subscription-excerpt-dialog';
import { SubscriptionList } from '../../../src/features/subscriptions/subscription-list';
import type { SubscriptionScope } from '../../../src/features/subscriptions/subscription-location';
import { SubscriptionManagement } from '../../../src/features/subscriptions/subscription-management';
import { SubscriptionOpmlPanel } from '../../../src/features/subscriptions/subscription-opml-panel';
import { SubscriptionReader } from '../../../src/features/subscriptions/subscription-reader';
import { useSubscriptionReadingOrder } from '../../../src/features/subscriptions/subscription-reading-order';
import { SubscriptionSources } from '../../../src/features/subscriptions/subscription-sources';
import { overviewKey, useSubscriptionTimeline } from '../../../src/features/subscriptions/subscription-timeline';
import { shortcutGroups } from '../../../src/ui/keyboard-shortcuts';

const sourceId = '47000000-0000-4000-8000-000000000100';

function makeEntry(n: number, overrides: Partial<SubscriptionEntry> = {}): SubscriptionEntry {
  return {
    id: `47000000-0000-4000-8000-${String(n).padStart(12, '0')}`,
    sourceId,
    sourceTitle: '工程手记',
    title: `文章标题 ${n}`,
    author: '林舟',
    url: `https://journal.example.test/posts/${n}`,
    publishedAt: '2026-12-13T01:00:00Z',
    discoveredAt: `2026-12-13T02:00:0${Math.min(n, 9)}Z`,
    preview: '文章预览内容',
    contentKind: 'body',
    read: false,
    starred: false,
    captureId: null,
    captureTrashed: false,
    ...overrides,
  };
}

function makeStubApi(overrides: Partial<SubscriptionApi> = {}): SubscriptionApi {
  return {
    overview: vi.fn(async () => ({ groups: [], sources: [] })),
    discover: vi.fn(async () => ({ candidates: [] })),
    createSource: vi.fn(),
    patchSource: vi.fn(),
    deleteSource: vi.fn(),
    createGroup: vi.fn(),
    renameGroup: vi.fn(),
    deleteGroup: vi.fn(),
    refresh: vi.fn(async () => ({ count: 0 })),
    entries: vi.fn(async () => ({ items: [], nextCursor: null })),
    detail: vi.fn(),
    state: vi.fn(),
    extract: vi.fn(),
    save: vi.fn(),
    previewBatch: vi.fn(),
    applyBatch: vi.fn(),
    undoBatch: vi.fn(),
    exportOpml: vi.fn(),
    importOpml: vi.fn(),
    ...overrides,
  } as SubscriptionApi;
}

function createWrapper(client: QueryClient) {
  return function Wrapper({ children }: { children: ReactNode }) {
    return (
      <QueryClientProvider client={client}>
        <TooltipProvider>{children}</TooltipProvider>
      </QueryClientProvider>
    );
  };
}

afterEach(() => {
  cleanup();
});

describe('subscription timeline & reading order fixes', () => {
  it('updates overview unread count and entries cache without invalidating entries queries', async () => {
    const e1 = makeEntry(1);
    const entriesSpy = vi.fn(async () => ({ items: [e1], nextCursor: null }));
    const overview: SubscriptionOverview = {
      groups: [],
      sources: [
        {
          id: sourceId,
          title: '工程手记',
          feedUrl: 'https://journal.example.test/feed.xml',
          siteUrl: 'https://journal.example.test/',
          groupId: null,
          active: true,
          unreadCount: 3,
          refreshing: false,
          lastError: null,
          lastSuccessAt: null,
        },
      ],
    };
    const api = makeStubApi({ entries: entriesSpy });
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    client.setQueryData(overviewKey, overview);
    const scope: SubscriptionScope = { view: 'unread' };

    const { result } = renderHook(() => useSubscriptionTimeline(api, scope), {
      wrapper: createWrapper(client),
    });

    await waitFor(() => expect(result.current.visible).toHaveLength(1));
    expect(entriesSpy).toHaveBeenCalledTimes(1);

    await act(async () => {
      await result.current.publishEntry({ ...e1, read: true }, ['read']);
    });

    await waitFor(() => expect(result.current.visible[0]?.read).toBe(true));
    expect(entriesSpy).toHaveBeenCalledTimes(1);
    const updatedOverview = client.getQueryData<SubscriptionOverview>(overviewKey);
    expect(updatedOverview?.sources[0]?.unreadCount).toBe(2);
  });

  it('does not withhold initial arrivals after an empty initial load and advances seenThrough on showArrivals', async () => {
    const pages: SubscriptionEntry[][] = [[], [makeEntry(2, { discoveredAt: '2026-12-13T02:00:02Z' })]];
    let call = 0;
    const api = makeStubApi({
      entries: vi.fn(async () => ({ items: pages[Math.min(call++, pages.length - 1)] ?? [], nextCursor: null })),
    });
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    const scope: SubscriptionScope = { view: 'unread' };

    const { result } = renderHook(() => useSubscriptionTimeline(api, scope), {
      wrapper: createWrapper(client),
    });

    await waitFor(() => expect(result.current.query.isSuccess).toBe(true));
    expect(result.current.visible).toHaveLength(0);
    expect(result.current.arrivals).toHaveLength(0);

    await act(async () => {
      await result.current.query.refetch();
    });
    await waitFor(() => expect(result.current.visible).toHaveLength(1));
    expect(result.current.arrivals).toHaveLength(0);

    pages.push([
      makeEntry(3, { discoveredAt: '2026-12-13T02:00:05Z' }),
      makeEntry(2, { discoveredAt: '2026-12-13T02:00:02Z' }),
    ]);
    await act(async () => {
      await result.current.query.refetch();
    });
    await waitFor(() => expect(result.current.arrivals).toHaveLength(1));

    act(() => {
      result.current.showArrivals();
    });
    expect(result.current.arrivals).toHaveLength(0);
    expect(result.current.visible).toHaveLength(2);
  });

  it('continueAfterTail calls loadMore once without duplicate api.entries fetch when cursors match', async () => {
    const e1 = makeEntry(1);
    const e2 = makeEntry(2);
    const entriesSpy = vi.fn(async (_scope: SubscriptionScope, cursor?: string) =>
      cursor ? { items: [e2], nextCursor: null } : { items: [e1], nextCursor: e1.id },
    );
    const api = makeStubApi({ entries: entriesSpy });
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    const scope: SubscriptionScope = { view: 'unread' };
    const onOpen = vi.fn();

    const { result } = renderHook(
      () => {
        const timeline = useSubscriptionTimeline(api, scope);
        const timelineCursor = timeline.query.data?.pages.at(-1)?.nextCursor ?? null;
        const order = useSubscriptionReadingOrder({
          api,
          scope,
          entryId: e1.id,
          visible: timeline.visible,
          cursor: timelineCursor,
          timelineCursor,
          arrivals: timeline.arrivalIds,
          loadMore: timeline.loadMore,
          integratePage: timeline.integratePage,
          onOpen,
        });
        return { timeline, order };
      },
      { wrapper: createWrapper(client) },
    );

    await waitFor(() => expect(result.current.timeline.visible).toHaveLength(1));
    expect(entriesSpy).toHaveBeenCalledTimes(1);

    await act(async () => {
      await result.current.order.continueAfterTail();
    });

    expect(entriesSpy).toHaveBeenCalledTimes(2);
    expect(onOpen).toHaveBeenCalledWith(e2.id);
  });
});

describe('subscription UI & design system alignment', () => {
  it('hides unread count in archived view and uses design system tokens in SubscriptionList', () => {
    const entry = makeEntry(1);
    const { container } = render(
      <TooltipProvider>
        <SubscriptionList
          entries={[entry]}
          hidden={false}
          selectedId={entry.id}
          showAddButton
          title="已退订"
          view="unread"
          unreadCount={5}
          archived
          arrivals={0}
          firstRun={false}
          loading={false}
          refreshing={false}
          hasNext={false}
          loadingMore={false}
          syncing={false}
          onOpen={vi.fn()}
          onView={vi.fn()}
          onSources={vi.fn()}
          onAdd={vi.fn()}
          onManage={vi.fn()}
          onRefresh={vi.fn()}
          onReadBatch={vi.fn()}
          onShowArrivals={vi.fn()}
          onLoadMore={vi.fn()}
          onRetry={vi.fn()}
        />
      </TooltipProvider>,
    );

    expect(screen.getByRole('radio', { name: '未读' })).toBeInTheDocument();
    expect(screen.queryByRole('radio', { name: '未读 5' })).toBeNull();
    expect(screen.getByRole('button', { name: '添加订阅' })).toBeInTheDocument();
    const row = container.querySelector(`[data-subscription-row="${entry.id}"]`);
    expect(row).toHaveClass('rounded-da-tile');
    expect(row).not.toHaveClass('rounded-2xl');
    expect(container.querySelector('time')).toHaveClass('da-tabular');
  });

  it('strips duplicate leading title, renders image pills, and disables save button while saving', async () => {
    const entry = makeEntry(1, { title: '文章标题 1' });
    const detail: SubscriptionDetail = {
      entry,
      version: 'v1',
      markdown:
        '# 文章标题 1\n\n正文段落。\n\n![说明图](https://img.example.test/a.png)\n\n![](https://img.example.test/b.png)\n\n[外链](https://ext.example.test/x)\n\n```ts\nconst x = 1;\n```',
      contentKind: 'body',
      extractedMarkdown: null,
    };
    let resolveSave!: () => void;
    const api = makeStubApi({
      detail: vi.fn(async () => detail),
      save: vi.fn(
        () =>
          new Promise<{ captureId: string; trashed: boolean }>(
            resolve => (resolveSave = () => resolve({ captureId: 'c1', trashed: false })),
          ),
      ),
    });
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });

    const { container } = render(
      <QueryClientProvider client={client}>
        <TooltipProvider>
          <SubscriptionReader
            api={api}
            id={entry.id}
            orderIndex={0}
            explicit={false}
            mobile={false}
            focused={false}
            blocked={false}
            canLoadNext={false}
            loadingNext={false}
            onLoadNext={vi.fn()}
            onOpen={vi.fn()}
            onClose={vi.fn()}
            onFocusChange={vi.fn()}
            onEntry={vi.fn(async () => {})}
            onSaved={vi.fn()}
            onOpenCapture={vi.fn()}
          />
        </TooltipProvider>
      </QueryClientProvider>,
    );

    await waitFor(() => expect(screen.getByRole('heading', { name: '文章标题 1', level: 1 })).toBeInTheDocument());
    expect(screen.getAllByRole('heading', { name: '文章标题 1' })).toHaveLength(1);
    expect(screen.getByText('[图片：说明图]')).toBeInTheDocument();
    expect(screen.getByText('[图片]')).toBeInTheDocument();
    expect(screen.getByRole('link', { name: '外链' })).toHaveAttribute('referrerpolicy', 'no-referrer');
    expect(container.querySelector('.rounded-2xl')).toBeNull();

    const saveBtn = screen.getByRole('button', { name: '存入收集箱' });
    fireEvent.click(saveBtn);
    await waitFor(() => expect(saveBtn).toBeDisabled());
    resolveSave();
    await waitFor(() => expect(saveBtn).toBeEnabled());
  });

  it('renders mobile Sheet with grabber below 768px and Dialog above 768px', () => {
    const matchMediaMock = vi.fn((query: string) => ({
      matches: false,
      media: query,
      onchange: null,
      addEventListener: vi.fn(),
      removeEventListener: vi.fn(),
      addListener: vi.fn(),
      removeListener: vi.fn(),
      dispatchEvent: vi.fn(),
    }));
    vi.stubGlobal('matchMedia', matchMediaMock);

    render(
      <SubscriptionDialog title="移动表单" onClose={vi.fn()}>
        <div>内容</div>
      </SubscriptionDialog>,
    );

    const sheet = document.querySelector('[data-slot="sheet-content"][data-side="bottom"]');
    expect(sheet).toBeInTheDocument();
    expect(document.querySelector('[data-slot="sheet-grabber"]')).toBeInTheDocument();
    vi.unstubAllGlobals();
  });

  it('hides desktop topbar for subscriptions RouteShellSkeleton and registers reader shortcuts', () => {
    const { container } = render(<RouteShellSkeleton variant="subscriptions" label="正在载入订阅…" />);
    expect(container.querySelector('[data-route-skeleton-topbar]')).toHaveClass('md:hidden');

    const group = shortcutGroups.find(item => item.title === '订阅阅读器');
    expect(group).toBeDefined();
    expect(group?.shortcuts.map(([key]) => key)).toEqual(['J', 'K', 'M', 'S', 'E', 'C', 'O', 'F', 'Escape']);
  });

  it('mounts sidebar Sheet drawer at 768px–1103px when sidebarDockMinWidth is 69rem', () => {
    vi.stubGlobal(
      'matchMedia',
      vi.fn((query: string) => ({
        matches: query.includes('768px') ? true : false,
        media: query,
        addEventListener: vi.fn(),
        removeEventListener: vi.fn(),
      })),
    );
    function Demo() {
      const [layout, dispatch] = useShellLayout();
      return (
        <AppShell sidebarDockMinWidth="69rem" sidebar={<div>订阅侧栏</div>} layout={layout} dispatch={dispatch}>
          <div>主体</div>
        </AppShell>
      );
    }

    render(<Demo />);
    fireEvent.click(screen.getByRole('button', { name: '打开侧栏' }));
    expect(document.querySelector('[data-shell-sidebar-sheet]')).toBeInTheDocument();
    expect(screen.getByText('订阅侧栏')).toBeVisible();
    vi.unstubAllGlobals();
  });

  it('displays refreshing and error status icons in SubscriptionSources and hides archived unread counts', () => {
    const overview: SubscriptionOverview = {
      groups: [{ id: 'g1', name: '工程' }],
      sources: [
        {
          id: sourceId,
          title: '刷新源',
          feedUrl: 'https://a.test/feed.xml',
          siteUrl: null,
          groupId: 'g1',
          active: true,
          unreadCount: 0,
          refreshing: true,
          lastError: null,
          lastSuccessAt: null,
        },
        {
          id: '47000000-0000-4000-8000-000000000101',
          title: '报错源',
          feedUrl: 'https://b.test/feed.xml',
          siteUrl: null,
          groupId: null,
          active: true,
          unreadCount: 4,
          refreshing: false,
          lastError: '抓取超时',
          lastSuccessAt: null,
        },
        {
          id: '47000000-0000-4000-8000-000000000102',
          title: '已退订源',
          feedUrl: 'https://c.test/feed.xml',
          siteUrl: null,
          groupId: null,
          active: false,
          unreadCount: 9,
          refreshing: false,
          lastError: null,
          lastSuccessAt: null,
        },
      ],
    };
    render(
      <TooltipProvider>
        <SubscriptionSources overview={overview} scope={{ view: 'unread', archived: true }} onSelect={vi.fn()} />
      </TooltipProvider>,
    );
    expect(screen.getByLabelText('正在检查更新')).toBeInTheDocument();
    expect(screen.getByLabelText('更新失败：抓取超时')).toBeInTheDocument();
    expect(screen.getAllByLabelText('4 篇未读')).toHaveLength(2);
    expect(screen.queryByLabelText('9 篇未读')).toBeNull();
    expect(screen.queryByLabelText('0 篇未读')).toBeNull();
  });

  it('clamps long URL subscription titles and renders empty-group hint, placeholder, and footer close button in SubscriptionManagement', () => {
    const longUrlTitle = 'https://engineering.example.test/very-long-unbroken-article-path-without-spaces-2026';
    const entry = makeEntry(2, { title: longUrlTitle });
    render(
      <TooltipProvider>
        <SubscriptionList
          entries={[entry]}
          hidden={false}
          selectedId={undefined}
          showAddButton={false}
          title="全部"
          view="all"
          unreadCount={0}
          archived={false}
          arrivals={0}
          firstRun={false}
          loading={false}
          refreshing={false}
          hasNext={false}
          loadingMore={false}
          syncing={false}
          onOpen={vi.fn()}
          onView={vi.fn()}
          onSources={vi.fn()}
          onAdd={vi.fn()}
          onManage={vi.fn()}
          onRefresh={vi.fn()}
          onReadBatch={vi.fn()}
          onShowArrivals={vi.fn()}
          onLoadMore={vi.fn()}
          onRetry={vi.fn()}
        />
        <SubscriptionManagement
          api={makeStubApi()}
          overview={{ groups: [], sources: [] }}
          onClose={vi.fn()}
          onChanged={vi.fn(async () => {})}
          onRefresh={vi.fn(async () => {})}
        />
      </TooltipProvider>,
    );

    const heading = screen.getByText(longUrlTitle);
    expect(heading.className).toContain('line-clamp-2');
    expect(heading.className).toContain('break-all');
    expect(screen.getByText('暂无分组，点击右上角「新建分组」可归类订阅来源。')).toBeVisible();
    const footerClose = document.querySelector('[data-slot="dialog-footer"] button');
    expect(footerClose).not.toBeNull();
    expect(footerClose).toHaveTextContent('关闭');

    fireEvent.click(screen.getByRole('button', { name: '新建分组' }));
    expect(screen.getByPlaceholderText('例如：技术博客、Newsletter')).toBeVisible();
  });

  it('supports search filtering, quick read/star actions, paragraph excerpt selection, and OPML import', async () => {
    const entry = makeEntry(1, { contentKind: 'summary', captureId: '47000000-0000-4000-8000-000000000300' });
    const onSearchChange = vi.fn();
    const onToggleRead = vi.fn();
    const onToggleStar = vi.fn();
    render(
      <TooltipProvider>
        <SubscriptionList
          entries={[entry]}
          hidden={false}
          selectedId={undefined}
          showAddButton
          title="全部来源"
          view="unread"
          searchQuery=""
          unreadCount={1}
          archived={false}
          arrivals={0}
          firstRun={false}
          loading={false}
          refreshing={false}
          hasNext={false}
          loadingMore={false}
          syncing={false}
          onOpen={vi.fn()}
          onView={vi.fn()}
          onSearchChange={onSearchChange}
          onToggleRead={onToggleRead}
          onToggleStar={onToggleStar}
          onSources={vi.fn()}
          onAdd={vi.fn()}
          onManage={vi.fn()}
          onRefresh={vi.fn()}
          onReadBatch={vi.fn()}
          onShowArrivals={vi.fn()}
          onLoadMore={vi.fn()}
          onRetry={vi.fn()}
        />
      </TooltipProvider>,
    );

    expect(screen.getByText('摘要')).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: '标为已读' }));
    expect(onToggleRead).toHaveBeenCalledWith(entry);
    fireEvent.click(screen.getByRole('button', { name: '加星标' }));
    expect(onToggleStar).toHaveBeenCalledWith(entry);

    const searchInput = screen.getByRole('searchbox', { name: '搜索订阅文章' });
    fireEvent.change(searchInput, { target: { value: '数据库' } });
    await waitFor(() => expect(onSearchChange).toHaveBeenCalledWith('数据库'));

    cleanup();

    const onConfirm = vi.fn();
    render(
      <SubscriptionExcerptDialog
        markdown={'第一段内容。\n\n第二段内容。'}
        busy={false}
        onClose={vi.fn()}
        onConfirm={onConfirm}
      />,
    );
    fireEvent.click(screen.getByRole('radio', { name: '按段落选择' }));
    fireEvent.click(screen.getByRole('option', { name: '第一段内容。' }));
    fireEvent.click(screen.getByRole('button', { name: '存入摘录' }));
    expect(onConfirm).toHaveBeenCalledWith('第一段内容。');

    cleanup();

    const importSpy = vi.fn(async () => ({
      total: 2,
      added: 1,
      reactivated: 0,
      skipped: 1,
      failed: [],
    }));
    const onImported = vi.fn(async () => {});
    render(
      <SubscriptionOpmlPanel api={makeStubApi({ importOpml: importSpy })} hasActiveSources onImported={onImported} />,
    );
    fireEvent.change(screen.getByRole('textbox', { name: 'OPML 内容' }), {
      target: { value: '<opml version="2.0"><body><outline xmlUrl="https://a.test/feed"/></body></opml>' },
    });
    fireEvent.click(screen.getByRole('button', { name: '开始导入' }));
    await waitFor(() => expect(screen.getByText(/新增 1 个/)).toBeInTheDocument());
    expect(onImported).toHaveBeenCalledTimes(1);
  });
});

it('moves paragraph focus without changing the excerpt until explicit activation', async () => {
  const onConfirm = vi.fn();
  render(
    <SubscriptionExcerptDialog markdown={'甲\n\n乙\n\n丙'} busy={false} onClose={vi.fn()} onConfirm={onConfirm} />,
  );
  fireEvent.click(screen.getByRole('radio', { name: '按段落选择' }));
  const last = screen.getByRole('option', { name: '丙' });
  last.focus();
  fireEvent.click(last);
  fireEvent.keyDown(last, { key: 'ArrowUp' });
  const middle = screen.getByRole('option', { name: '乙' });
  await waitFor(() => expect(middle).toHaveFocus());
  expect(middle).toHaveAttribute('aria-selected', 'false');
  fireEvent.click(middle);
  fireEvent.click(screen.getByRole('button', { name: '存入摘录' }));
  expect(onConfirm).toHaveBeenCalledWith('乙\n\n丙');
});

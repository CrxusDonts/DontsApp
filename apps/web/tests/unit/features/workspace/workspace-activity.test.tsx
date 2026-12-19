import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { fireEvent, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { WorkspaceActivity } from '../../../../src/features/workspace/workspace-activity';

const mocks = vi.hoisted(() => ({
  get: vi.fn(),
}));

vi.mock('../../../../src/app/providers', () => ({
  useBackendClient: () => ({ GET: mocks.get }),
}));

vi.mock('../../../../src/features/auth/auth-client', () => ({
  authSession: {
    createSessionGuard: () => () => true,
  },
}));

vi.mock('@tanstack/react-router', () => ({
  Link: ({ children, ...props }: Record<string, unknown>) => <a {...props}>{children as never}</a>,
}));

function deferred<T>() {
  let resolve!: (value: T) => void;
  let reject!: (reason?: unknown) => void;
  const promise = new Promise<T>((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

function summaryPayload(overrides: Record<string, unknown> = {}) {
  return {
    data: {
      code: 'success',
      desc: '',
      data: {
        from: '2026-11-06',
        to: '2026-12-05',
        editedPages: 18,
        newCaptures: 10,
        activeDays: 12,
        activeConversations: 22,
        modelRequests: 413,
        knownTokens: 1_280_000,
        unknownRequests: 0,
        topModel: 'Gemini 2.5 Pro',
        days: [{ date: '2026-12-05', editedPages: 2, newCaptures: 2, activeConversations: 4 }],
        ...overrides,
      },
    },
    error: undefined,
    response: new Response(null, { status: 200 }),
  };
}

function mountActivity() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  render(
    <QueryClientProvider client={client}>
      <WorkspaceActivity accountId="user-1" clock={{ today: '2026-12-05', timeZone: 'Asia/Shanghai' }} />
    </QueryClientProvider>,
  );
}

describe('workspace activity stability', () => {
  afterEach(() => {
    mocks.get.mockReset();
  });

  it('keeps previous activity visible while switching ranges and shows inline header status', async () => {
    const pending7d = deferred<ReturnType<typeof summaryPayload>>();
    mocks.get.mockImplementation((path: string, init?: { params?: { query?: { range?: string } } }) => {
      if (path === '/api/v1/workspace/activity' && init?.params?.query?.range === '7d') {
        return pending7d.promise;
      }
      return Promise.resolve(summaryPayload());
    });

    const user = userEvent.setup();
    mountActivity();

    const region = screen.getByRole('region', { name: '工作区活动' });
    expect(await within(region).findByText('413')).toBeVisible();
    expect(within(region).getByText('18')).toBeVisible();

    await user.click(within(region).getByRole('radio', { name: '7 天' }));

    // Previous metrics & calendar stay mounted while 7d is loading, with inline status spinner.
    expect(within(region).getByRole('status', { name: '正在加载工作区活动' })).toBeVisible();
    expect(within(region).getByText('413')).toBeVisible();
    expect(within(region).getByText('18')).toBeVisible();

    pending7d.resolve(
      summaryPayload({
        from: '2026-11-29',
        editedPages: 9,
        newCaptures: 3,
        activeDays: 4,
        modelRequests: 62,
      }),
    );

    expect(await within(region).findByText('62')).toBeVisible();
    const totals = within(region).getByRole('group', { name: '所选范围合计' });
    expect(within(totals).getByText('9')).toBeVisible();
    expect(within(region).queryByRole('status', { name: '正在加载工作区活动' })).not.toBeInTheDocument();
  });

  it('keeps current day activity items visible while loading the next page', async () => {
    const pendingPage2 = deferred<{
      data: { code: string; desc: string; data: Record<string, unknown> };
      error: undefined;
      response: Response;
    }>();
    mocks.get.mockImplementation((path: string, init?: { params?: { query?: { page?: number } } }) => {
      if (path === '/api/v1/workspace/activity') {
        return Promise.resolve(summaryPayload());
      }
      if (path === '/api/v1/workspace/activity/day') {
        if (init?.params?.query?.page === 2) {
          return pendingPage2.promise;
        }
        return Promise.resolve({
          data: {
            code: 'success',
            desc: '',
            data: {
              items: [{ kind: 'document', id: 'doc-1', title: '第一页文章' }],
              total: 2,
              page: 1,
              pageSize: 1,
            },
          },
          error: undefined,
          response: new Response(null, { status: 200 }),
        });
      }
      return Promise.resolve(summaryPayload());
    });

    const user = userEvent.setup();
    mountActivity();

    await user.click(await screen.findByRole('button', { name: '查看当天' }));
    const dialog = await screen.findByRole('dialog', { name: '12 月 5 日的活动' });
    expect(await within(dialog).findByText('第一页文章')).toBeVisible();

    await user.click(within(dialog).getByRole('button', { name: '下一页' }));

    // Page 1 items stay visible instead of collapsing to "正在加载当天活动…".
    expect(within(dialog).getByText('第一页文章')).toBeVisible();
    expect(within(dialog).queryByText('正在加载当天活动…')).not.toBeInTheDocument();

    pendingPage2.resolve({
      data: {
        code: 'success',
        desc: '',
        data: {
          items: [{ kind: 'document', id: 'doc-2', title: '第二页文章' }],
          total: 2,
          page: 2,
          pageSize: 1,
        },
      },
      error: undefined,
      response: new Response(null, { status: 200 }),
    });

    expect(await within(dialog).findByText('第二页文章')).toBeVisible();
  });

  it('keeps count units like 会话 N 个 unbroken inside whitespace-nowrap spans', async () => {
    mocks.get.mockResolvedValue(summaryPayload());
    mountActivity();

    const conversationStat = await screen.findByText('会话 4 个');
    expect(conversationStat.closest('.whitespace-nowrap')).not.toBeNull();
  });

  it('uses Segmented range switch, RollingNumber metrics, and SVG curve + now marker', async () => {
    mocks.get.mockResolvedValue(summaryPayload());
    mountActivity();

    const region = screen.getByRole('region', { name: '工作区活动' });
    expect(await within(region).findByText('413')).toHaveAttribute('data-slot', 'rolling-number');
    expect(within(region).getByRole('radiogroup', { name: '活动范围' })).toHaveAttribute('data-slot', 'segmented');
    expect(region.querySelector('[data-slot="activity-travelled-path"]')).toBeInTheDocument();
    expect(region.querySelector('[data-slot="activity-area-path"]')).toBeInTheDocument();
    expect(region.querySelector('[data-slot="activity-now-marker"]')).toBeInTheDocument();
  });

  it('supports horizontal curve scrubbing via PointerDown/PointerMove while keeping keyboard arrows intact', async () => {
    mocks.get.mockResolvedValue(
      summaryPayload({
        from: '2026-11-29',
        to: '2026-12-05',
        days: [
          { date: '2026-11-29', editedPages: 5, newCaptures: 1, activeConversations: 0 },
          { date: '2026-12-02', editedPages: 3, newCaptures: 4, activeConversations: 2 },
          { date: '2026-12-05', editedPages: 2, newCaptures: 2, activeConversations: 4 },
        ],
      }),
    );
    mountActivity();

    const region = screen.getByRole('region', { name: '工作区活动' });
    await within(region).findByText('会话 4 个');

    const chart = region.querySelector('[data-slot="activity-chart"]') as HTMLElement;
    expect(chart).not.toBeNull();
    vi.spyOn(chart, 'getBoundingClientRect').mockReturnValue({
      left: 0,
      top: 0,
      right: 700,
      bottom: 76,
      width: 700,
      height: 76,
      x: 0,
      y: 0,
      toJSON: () => ({}),
    });

    // PointerDown near start (day 0 = 2026-11-29)
    fireEvent.pointerDown(chart, { button: 0, pointerId: 1, pointerType: 'mouse', clientX: 50 });
    expect(chart).toHaveAttribute('data-scrubbing', 'true');
    expect(within(region).getByText('11 月 29 日')).toBeVisible();
    expect(within(region).getByText('编辑 5 篇')).toBeVisible();
    expect(chart.querySelector('[data-slot="activity-scrub-readout"]')).toHaveTextContent('11 月 29 日 · 6 次');

    // PointerMove to middle (day 3 = 2026-12-02)
    fireEvent.pointerMove(chart, { pointerId: 1, pointerType: 'mouse', clientX: 350 });
    expect(within(region).getByText('12 月 2 日')).toBeVisible();
    expect(within(region).getByText('收集 4 条')).toBeVisible();
    expect(chart.querySelector('[data-slot="activity-scrub-readout"]')).toHaveTextContent('12 月 2 日 · 9 次');

    // PointerUp preserves the scrubbed selection and hides the transient scrub badge
    fireEvent.pointerUp(window, { pointerId: 1 });
    expect(chart).not.toHaveAttribute('data-scrubbing');
    expect(within(region).getByText('12 月 2 日')).toBeVisible();

    // Keyboard ArrowRight advances from 12-02 to 12-03
    const activeDayBtn = region.querySelector('button[aria-pressed="true"]') as HTMLButtonElement;
    activeDayBtn.focus();
    fireEvent.keyDown(activeDayBtn, { key: 'ArrowRight' });
    expect(within(region).getByText('12 月 3 日')).toBeVisible();
  });
});

import { createBackendClient } from '@dontsapp/api-client';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';
import type { AuthSession } from '../../src/features/auth/auth-session';
import { createAuthenticatedFetch } from '../../src/features/auth/authenticated-fetch';
import { ProfileSettings } from '../../src/features/settings/profile-settings';

function makeUser(
  overrides: Partial<{
    id: string;
    email: string;
    displayName: string | null;
    avatarAssetId: string | null;
    createdAt: string;
  }> = {},
) {
  return {
    id: 'user-1',
    email: 'owner@example.test',
    displayName: 'Donts',
    avatarAssetId: null,
    createdAt: '2026-12-06T08:00:00Z',
    ...overrides,
  };
}

function renderProfileSettings(
  user = makeUser(),
  fetchImpl: typeof fetch = async () =>
    new Response(JSON.stringify({ code: 'success', desc: '成功', data: user }), {
      status: 200,
      headers: { 'Content-Type': 'application/json' },
    }),
) {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  queryClient.setQueryData(['auth', 'me'], user);
  const client = createBackendClient('http://127.0.0.1:8080', fetchImpl);
  const onOpenDevices = vi.fn();
  const rendered = render(
    <QueryClientProvider client={queryClient}>
      <ProfileSettings apiClient={client} onOpenDevices={onOpenDevices} />
    </QueryClientProvider>,
  );
  return { ...rendered, queryClient, onOpenDevices };
}

describe('ProfileSettings', () => {
  it('renders account details and updates or clears workspace displayName', async () => {
    const requests: Array<{ url: string; method: string; body: unknown }> = [];
    let currentUser = makeUser({ displayName: 'Donts' });
    const { queryClient } = renderProfileSettings(currentUser, async input => {
      const request = input instanceof Request ? input : new Request(String(input));
      const body = request.method === 'GET' ? null : await request.json();
      requests.push({ url: request.url, method: request.method, body });
      if (new URL(request.url).pathname === '/api/v1/auth/me' && request.method === 'PATCH') {
        const patch = body as { displayName?: string | null };
        currentUser = makeUser({ displayName: patch.displayName ?? null });
        return new Response(JSON.stringify({ code: 'success', desc: '成功', data: currentUser }), {
          status: 200,
          headers: { 'Content-Type': 'application/json' },
        });
      }
      return new Response(JSON.stringify({ code: 'success', desc: '成功', data: null }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' },
      });
    });

    expect(screen.getByText('owner@example.test')).toBeInTheDocument();
    const nicknameInput = screen.getByLabelText('用户名') as HTMLInputElement;
    expect(nicknameInput.value).toBe('Donts');
    expect(nicknameInput.placeholder).toBe('owner');

    const user = userEvent.setup();
    await user.clear(nicknameInput);
    await user.type(nicknameInput, 'Alice');
    await user.click(screen.getByRole('button', { name: '保存' }));

    await waitFor(() => expect(screen.getByText('用户名已保存。')).toBeInTheDocument());
    expect(requests.at(-1)).toMatchObject({ method: 'PATCH', body: { displayName: 'Alice' } });
    expect(queryClient.getQueryData(['auth', 'me'])).toMatchObject({ displayName: 'Alice' });

    await user.clear(nicknameInput);
    await user.click(screen.getByRole('button', { name: '保存' }));
    await waitFor(() => expect(screen.getByText('已清除用户名，将默认显示邮箱前缀。')).toBeInTheDocument());
    expect(requests.at(-1)).toMatchObject({ method: 'PATCH', body: { displayName: null } });
  });

  it('falls back avatar initial and placeholder to email local part when displayName is null', () => {
    renderProfileSettings(makeUser({ email: 'lin@example.test', displayName: null }));
    expect(screen.getByText('lin@example.test')).toBeInTheDocument();
    const input = screen.getByLabelText('用户名') as HTMLInputElement;
    expect(input.placeholder).toBe('lin');
    expect(screen.getByText('L')).toBeInTheDocument();
  });

  it('removes existing avatar via PATCH /api/v1/auth/me', async () => {
    const requests: unknown[] = [];
    const currentUser = makeUser({ avatarAssetId: '11111111-1111-4111-8111-111111111111' });
    const { queryClient } = renderProfileSettings(currentUser, async input => {
      const request = input instanceof Request ? input : new Request(String(input));
      if (new URL(request.url).pathname === '/api/v1/auth/me' && request.method === 'PATCH') {
        requests.push(await request.json());
        return new Response(
          JSON.stringify({
            code: 'success',
            desc: '成功',
            data: makeUser({ avatarAssetId: null }),
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } },
        );
      }
      return new Response(JSON.stringify({ code: 'success', desc: '成功', data: currentUser }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' },
      });
    });

    const user = userEvent.setup();
    await user.click(screen.getByRole('button', { name: '移除头像' }));
    await waitFor(() => expect(screen.getByText('头像已移除。')).toBeInTheDocument());
    expect(requests).toEqual([{ avatarAssetId: null }]);
    expect(queryClient.getQueryData(['auth', 'me'])).toMatchObject({ avatarAssetId: null });
  });

  it('validates password form and submits POST /api/v1/auth/password', async () => {
    const passwordPayloads: unknown[] = [];
    renderProfileSettings(makeUser(), async input => {
      const request = input instanceof Request ? input : new Request(String(input));
      if (new URL(request.url).pathname === '/api/v1/auth/password' && request.method === 'POST') {
        passwordPayloads.push(await request.json());
        return new Response(JSON.stringify({ code: 'success', desc: '成功', data: null }), {
          status: 200,
          headers: { 'Content-Type': 'application/json' },
        });
      }
      return new Response(JSON.stringify({ code: 'success', desc: '成功', data: null }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' },
      });
    });

    const user = userEvent.setup();
    await user.click(screen.getByRole('button', { name: '修改密码' }));

    await user.type(screen.getByLabelText('当前密码'), 'old-secret-1234');
    await user.type(screen.getByLabelText('新密码'), 'short');
    await user.type(screen.getByLabelText('确认新密码'), 'short');
    await user.click(screen.getByRole('button', { name: '确认修改密码' }));
    expect(screen.getByText('新密码至少需要 12 个字符。')).toBeInTheDocument();
    expect(passwordPayloads).toHaveLength(0);

    await user.clear(screen.getByLabelText('新密码'));
    await user.type(screen.getByLabelText('新密码'), 'new-secret-123456');
    await user.clear(screen.getByLabelText('确认新密码'));
    await user.type(screen.getByLabelText('确认新密码'), 'different-123456');
    await user.click(screen.getByRole('button', { name: '确认修改密码' }));
    expect(screen.getByText('两次输入的新密码不一致。')).toBeInTheDocument();

    await user.clear(screen.getByLabelText('确认新密码'));
    await user.type(screen.getByLabelText('确认新密码'), 'new-secret-123456');
    await user.click(screen.getByRole('button', { name: '确认修改密码' }));

    await waitFor(() =>
      expect(screen.getByText('密码已修改。当前设备保持登录，其他浏览器和已授权设备需重新登录。')).toBeInTheDocument(),
    );
    expect(passwordPayloads).toEqual([{ currentPassword: 'old-secret-1234', newPassword: 'new-secret-123456' }]);
  });
});

describe('createAuthenticatedFetch password 401 handling', () => {
  function makeSessionMock() {
    return {
      getAccessToken: vi.fn(async () => 'token-123'),
      rejectToken: vi.fn(async () => undefined),
      extendExpiry: vi.fn(async () => undefined),
      subscribe: vi.fn(() => () => undefined),
    } as unknown as AuthSession;
  }

  it('keeps session on 401 invalid_credentials from /api/v1/auth/password', async () => {
    const session = makeSessionMock();
    const authedFetch = createAuthenticatedFetch({
      apiOrigin: 'http://127.0.0.1:8080',
      session,
      fetch: async () =>
        new Response(JSON.stringify({ code: 'invalid_credentials', desc: '邮箱或密码错误', data: null }), {
          status: 401,
          headers: { 'Content-Type': 'application/json' },
        }),
    });

    const response = await authedFetch('/api/v1/auth/password', { method: 'POST', body: '{}' });
    expect(response.status).toBe(401);
    expect(session.rejectToken).not.toHaveBeenCalled();
  });

  it('rejects session on 401 unauthenticated from /api/v1/auth/password', async () => {
    const session = makeSessionMock();
    const authedFetch = createAuthenticatedFetch({
      apiOrigin: 'http://127.0.0.1:8080',
      session,
      fetch: async () =>
        new Response(JSON.stringify({ code: 'unauthenticated', desc: '请先登录', data: null }), {
          status: 401,
          headers: { 'Content-Type': 'application/json' },
        }),
    });

    const response = await authedFetch('/api/v1/auth/password', { method: 'POST', body: '{}' });
    expect(response.status).toBe(401);
    expect(session.rejectToken).toHaveBeenCalledWith('token-123');
  });
});

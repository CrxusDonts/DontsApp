import { useSyncExternalStore } from 'react';
import { getPlatform } from '../../platform/runtime';
import { authSession } from './auth-client';
import { readSession } from './auth-storage';

function currentUser() {
  if (authSession.sessionBoundary() === null) return undefined;
  const platform = getPlatform();
  const session = readSession(platform.storage, new URL(platform.apiOrigin).origin);
  return session && Date.parse(session.expiresAt) > Date.now() ? session.user : undefined;
}

/** 从登录邮箱截取首个 `@` 之前的本地部分；不含 `@` 或前缀为空时回退完整去空白串。 */
export function emailLocalPart(email: string | null | undefined): string {
  const trimmed = email?.trim() ?? '';
  if (!trimmed) return '';
  const at = trimmed.indexOf('@');
  return at > 0 ? trimmed.slice(0, at) : trimmed;
}

/** 工作区展示名称：优先 `displayName`，未设置或仅空白时回退登录邮箱 `@` 前缀。 */
export function resolveAccountDisplayName(
  displayName: string | null | undefined,
  email: string | null | undefined,
): string | undefined {
  const trimmed = displayName?.trim() ?? '';
  if (trimmed) return trimmed;
  const fallback = emailLocalPart(email);
  return fallback || undefined;
}

/** 用公开用户 ID 隔离界面缓存；受保护的写入仍由服务端校验。 */
export function useAccountId(): string | undefined {
  return useSyncExternalStore(authSession.subscribe, () => currentUser()?.id);
}

export function useAccountEmail(): string | undefined {
  return useSyncExternalStore(authSession.subscribe, () => currentUser()?.email);
}

export function useAccountDisplayName(): string | undefined {
  return useSyncExternalStore(authSession.subscribeUser, () => {
    const user = currentUser();
    return resolveAccountDisplayName(user?.displayName, user?.email);
  });
}

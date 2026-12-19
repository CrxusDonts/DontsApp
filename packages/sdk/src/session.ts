import type { BackendComponents } from '@dontsapp/api-client';
import { SdkError } from './errors.js';

export type Identity = BackendComponents['schemas']['User'];
export type LoginResult = BackendComponents['schemas']['LoginResult'];
export type SessionRecord = LoginResult & { version: 1; protocol: 'java-opaque-v1'; origin: string; state: 'active' };

/** Java Bearer 会话有有效期；持久化时要与其他会话分开，并用原子写入和排他锁保护。 */
export interface SessionStore {
  read(): Promise<SessionRecord | null>;
  write(record: SessionRecord): Promise<void>;
  clear(): Promise<void>;
  withExclusiveLock<T>(action: () => Promise<T>): Promise<T>;
}

export function memoryStore(): SessionStore {
  let record: SessionRecord | null = null;
  let tail = Promise.resolve();
  return {
    read: async () => record,
    write: async value => {
      record = structuredClone(value);
    },
    clear: async () => {
      record = null;
    },
    withExclusiveLock(action) {
      const result = tail.then(action);
      tail = result.then(
        () => {},
        () => {},
      );
      return result;
    },
  };
}

export function isValidLoginResult(value: unknown): value is LoginResult {
  if (!value || typeof value !== 'object') return false;
  const input = value as Partial<LoginResult>;
  return (
    typeof input.token === 'string' &&
    input.token.length > 0 &&
    input.tokenType === 'Bearer' &&
    typeof input.expiresAt === 'string' &&
    Number.isFinite(Date.parse(input.expiresAt)) &&
    !!input.user &&
    typeof input.user.id === 'string' &&
    input.user.id.length > 0 &&
    typeof input.user.email === 'string' &&
    input.user.email.length > 0
  );
}

/** 校验持久化会话是否属于指定服务器、格式完整且尚未过期。 */
export function isActiveSessionRecord(record: unknown, origin: string, now = Date.now()): record is SessionRecord {
  if (!record || typeof record !== 'object') return false;
  const candidate = record as Partial<SessionRecord>;
  return (
    candidate.protocol === 'java-opaque-v1' &&
    candidate.version === 1 &&
    candidate.origin === origin &&
    candidate.state === 'active' &&
    isValidLoginResult(candidate) &&
    Date.parse(candidate.expiresAt) > now
  );
}

const RETRYABLE_DEVICE_POLL_CODES = new Set(['authorization_pending', 'slow_down', 'rate_limited']);

export function isRetryableDevicePollError(error: unknown): error is SdkError {
  return error instanceof SdkError && RETRYABLE_DEVICE_POLL_CODES.has(error.code ?? '');
}

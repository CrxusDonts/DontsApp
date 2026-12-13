import type { SessionRecord, SessionStore } from '@dontsapp/sdk';
import { type ExclusiveLock, type StorageArea, TrustedStorage } from './storage';
/** 扩展只在可信上下文持久化12小时Java opaque会话；不认领旧JWT/refresh记录。 */
export class ExtensionSessionStore implements SessionStore {
  private readonly local: TrustedStorage;
  constructor(
    local: StorageArea,
    private lock: ExclusiveLock,
  ) {
    this.local = new TrustedStorage(local);
  }
  async read() {
    const record = await this.local.get<SessionRecord>('session');
    if (
      !record ||
      typeof record.user?.id !== 'string' ||
      !record.user.id ||
      typeof record.user?.email !== 'string' ||
      !record.user.email
    )
      return null;
    return record;
  }
  write(record: SessionRecord) {
    return this.local.set('session', record);
  }
  clear() {
    return this.local.remove('session');
  }
  withExclusiveLock<T>(action: () => Promise<T>) {
    return this.lock('java-session', action);
  }
}

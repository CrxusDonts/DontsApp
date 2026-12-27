import { Button } from '@dontsapp/ui/kit/button';
import { DisclosureBody } from '@dontsapp/ui/kit/disclosure-body';
import { Input } from '@dontsapp/ui/kit/input';
import type { ExtensionAuth } from '../auth';
import { openInbox } from './recent-jobs';

export type PopupStatus = Awaited<ReturnType<ExtensionAuth['status']>> & { pendingCount?: number };

function formatHost(raw: string | null | undefined) {
  if (!raw) return '';
  try {
    return new URL(raw).host;
  } catch {
    return raw;
  }
}

interface PopupHeaderProps {
  status: PopupStatus | null;
  available: boolean;
  settingsOpen: boolean;
  onToggleSettings: () => void;
}

export function PopupHeader({ status, available, settingsOpen, onToggleSettings }: PopupHeaderProps) {
  return (
    <header className="ext-head">
      <div className="ext-brand">
        <svg
          className="ext-brand-glyph"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.9"
          strokeLinecap="round"
          strokeLinejoin="round"
          aria-hidden="true"
        >
          <path d="M5 4.5A2.5 2.5 0 0 1 7.5 2H19v20H7.5A2.5 2.5 0 0 1 5 19.5v-15Z" />
          <path d="M9 7h6" />
          <path d="M9 11h4" />
          <path d="M5 18.5A2.5 2.5 0 0 1 7.5 16H19" />
        </svg>
        <h1 className="ext-brand-title">DontsApp</h1>
      </div>
      <div className="ext-head-right">
        {available ? (
          <>
            <span className="ext-conn" title={status?.server ?? undefined}>
              <span className="ext-status-dot" aria-hidden="true" />
              <span className="ext-conn-text">已连接 · {formatHost(status?.server)}</span>
            </span>
            {status?.server && (
              <button
                type="button"
                className="ext-icon-btn"
                aria-label="打开网页版收集箱"
                data-tip="打开收集箱"
                data-tip-pos="bottom-end"
                onClick={() => openInbox(status.server!)}
              >
                <svg className="ext-ico" viewBox="0 0 24 24" aria-hidden="true">
                  <path d="M15 3h6v6" />
                  <path d="M10 14 21 3" />
                  <path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6" />
                </svg>
              </button>
            )}
            <button
              type="button"
              className={`ext-icon-btn${settingsOpen ? ' is-active' : ''}`}
              aria-label="连接设置"
              aria-expanded={settingsOpen}
              aria-controls="connection-settings"
              data-tip="连接设置"
              data-tip-pos="bottom-end"
              onClick={onToggleSettings}
            >
              <svg className="ext-ico" viewBox="0 0 24 24" aria-hidden="true">
                <circle cx="12" cy="12" r="3" />
                <path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.26.6.77 1.02 1.51 1H21a2 2 0 1 1 0 4h-.09c-.74.02-1.25.44-1.51 1Z" />
              </svg>
            </button>
          </>
        ) : status?.state === 'permission_missing' ? (
          <span className="ext-conn">
            <span className="ext-status-dot ext-status-dot--warning" aria-hidden="true" />
            <span className="ext-conn-text">需要权限</span>
          </span>
        ) : (
          <span className="ext-conn">
            <span className="ext-status-dot ext-status-dot--muted" aria-hidden="true" />
            <span className="ext-conn-text">未连接</span>
          </span>
        )}
      </div>
    </header>
  );
}

interface ConnectionCardProps {
  status: PopupStatus | null;
  server: string;
  busy: boolean;
  onServerChange: (value: string) => void;
  onLogin: () => void;
  onRestorePermission: () => void;
}

export function ConnectionCard({
  status,
  server,
  busy,
  onServerChange,
  onLogin,
  onRestorePermission,
}: ConnectionCardProps) {
  if (status?.state === 'permission_missing') {
    return (
      <section className="ext-card">
        <h2 className="ext-card-title">服务器访问权限已关闭</h2>
        <p className="ext-mono-url">{status.server}</p>
        <p className="ext-card-copy">重新允许后会继续保存，原来的连接和队列会保留。</p>
        <Button
          variant="primary"
          className="ext-primary-btn"
          type="button"
          disabled={busy}
          onClick={onRestorePermission}
        >
          重新允许访问
        </Button>
      </section>
    );
  }

  return (
    <section className="ext-card">
      <div className="ext-field">
        <p className="ext-card-copy">留住网页正文快照、链接与片刻想法，同步至你的收集箱。</p>
      </div>
      <div className="ext-field">
        <label htmlFor="server" className="ext-field-label">
          你的 DontsApp 服务器
        </label>
        <Input
          id="server"
          className="ext-input text-base"
          type="url"
          placeholder="https://kb.example.com"
          value={server}
          onChange={event => onServerChange(event.target.value)}
          autoComplete="url"
          disabled={busy}
        />
      </div>
      <Button variant="primary" className="ext-primary-btn" type="button" onClick={onLogin} disabled={busy}>
        {busy ? '正在连接…' : status?.state === 'recovery_required' || status?.login ? '重新连接' : '连接收集箱'}
      </Button>
      {status?.login && (
        <p className="ext-notice-box" role="status">
          请在打开的页面确认授权。确认码 <strong>{status.login.userCode}</strong>
        </p>
      )}
      {status?.errorCode && (
        <p className="ext-error-banner" role="status">
          授权未完成，请重新连接。
        </p>
      )}
    </section>
  );
}

interface SettingsDisclosureProps {
  open: boolean;
  server: string | null | undefined;
  email: string | undefined;
  busy: boolean;
  onLogout: () => void;
}

export function SettingsDisclosure({ open, server, email, busy, onLogout }: SettingsDisclosureProps) {
  return (
    <DisclosureBody open={open} id="connection-settings">
      <section className="ext-settings-card" aria-label="连接设置">
        <p className="ext-settings-meta">
          已连接 · <span className="ext-settings-server">{server}</span>
          {email ? ` (${email})` : ''}
        </p>
        <Button className="ext-secondary-btn" variant="secondary" type="button" onClick={onLogout} disabled={busy}>
          退出连接
        </Button>
      </section>
    </DisclosureBody>
  );
}

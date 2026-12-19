import { Badge } from '@dontsapp/ui/kit/badge';
import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { useCallback, useEffect, useRef, useState } from 'react';
import { SettingsListSkeleton } from '../../../ui/settings-list-skeleton';
import { SettingsRow } from '../../settings/settings-layout';
import type { PersonalAgentApi } from '../personal-agent-api';
import { AgentSettingsSurface } from './agent-settings-surface';
import { connectionReady, McpConnectForm, type McpConnection, type McpOption } from './mcp-connect-form';

export function ConnectionSettingsPanel({
  api,
  scope,
  onReady,
}: {
  api: PersonalAgentApi;
  scope: string;
  onReady?: () => void;
}) {
  const [rows, setRows] = useState<McpConnection[]>([]),
    [options, setOptions] = useState<McpOption[]>([]);
  const [grants, setGrants] = useState<Awaited<ReturnType<PersonalAgentApi['connectionGrants']>>>([]);
  const [ready, setReady] = useState(false),
    [editing, setEditing] = useState(''),
    [busy, setBusy] = useState(false),
    [error, setError] = useState('');
  const mounted = useRef(false),
    epoch = useRef(0);
  const load = useCallback(async () => {
    const gen = ++epoch.current;
    const [choices, connections] = await Promise.all([api.connectionOptions(), api.connections()]);
    const visible = connections.filter(c => !c.revokedAt);
    if (!mounted.current || gen !== epoch.current) return;
    const permissions = await Promise.all(visible.map(c => api.connectionGrants(c.id)));
    if (mounted.current && gen === epoch.current) {
      setOptions(choices);
      setRows(visible);
      setGrants(permissions.flat().filter(g => !g.revokedAt));
      setReady(true);
    }
  }, [api]);
  useEffect(() => {
    mounted.current = true;
    void load().catch(() => {
      if (mounted.current) setError('服务连接未能读取。');
    });
    return () => {
      mounted.current = false;
      epoch.current++;
    };
  }, [load]);
  useEffect(() => {
    if (ready || error) onReady?.();
  }, [ready, error, onReady]);
  async function mutate(action: () => Promise<unknown>) {
    setBusy(true);
    setError('');
    try {
      await action();
      if (mounted.current) await load();
    } catch {
      if (mounted.current) setError('操作未完成，请重新读取。');
    } finally {
      if (mounted.current) setBusy(false);
    }
  }
  function done() {
    setEditing('');
    void mutate(async () => {});
  }
  return (
    <AgentSettingsSurface
      title="服务连接"
      description="管理 Agent 可使用的远程服务和已授权的资源。"
      titleControl={
        <Button size="sm" variant="ghost" disabled={busy} onClick={() => void mutate(async () => {})}>
          重新读取连接
        </Button>
      }
    >
      {!ready && !error && <SettingsListSkeleton label="正在读取连接" />}
      {error && (
        <SettingsRow
          label={error}
          control={
            <Button size="sm" variant="primary" onClick={() => void mutate(async () => {})}>
              重新读取
            </Button>
          }
        />
      )}
      {rows.map(c => {
        const scopes = grants.filter(grant => grant.connectionId === c.id);
        const connected = connectionReady(c);
        return (
          <SettingsRow
            key={c.id}
            label={c.name}
            description={scopes.length ? `${c.endpoint} · 已授权 ${scopes.length} 个范围` : c.endpoint}
            control={
              <div className="flex items-center gap-2">
                <Badge
                  tone={connected ? 'success' : c.errorCode ? 'danger' : 'warning'}
                  className={cn(
                    'h-6 rounded-da-ribbon border-0 px-2 text-xs',
                    !connected && !c.errorCode && 'text-da-warning',
                  )}
                >
                  {connected ? '已连接' : c.errorCode ? '连接异常' : '需要认证或检测'}
                </Badge>
                <Button
                  size="sm"
                  variant="ghost"
                  aria-expanded={editing === c.id}
                  disabled={busy}
                  onClick={() => setEditing(editing === c.id ? '' : c.id)}
                >
                  管理
                </Button>
              </div>
            }
          >
            {editing === c.id && (
              <div className="dm-inset space-y-2 p-3 text-sm">
                {c.authMode === 'oauth' && !connectionReady(c) && (
                  <McpConnectForm api={api} scope={scope} options={options} existing={c} onConnected={done} />
                )}
                <h4 className="dm-label m-0">授权范围</h4>
                {!scopes.length && <p className="m-0 text-xs text-da-fg-muted">尚未授权访问资源</p>}
                {scopes.map(g => (
                  <div
                    className="flex min-w-0 flex-wrap items-center justify-between gap-2 rounded-da-ribbon bg-da-surface px-2.5 py-1.5"
                    key={g.id}
                  >
                    <span className="min-w-0 text-[13px] [overflow-wrap:anywhere]">
                      {g.resource === 'connection' ? '整条连接' : g.resource}
                    </span>
                    <Button
                      size="sm"
                      variant="ghost"
                      disabled={busy}
                      onClick={() => void mutate(() => api.revokeConnectionGrant(g.id))}
                    >
                      撤销范围
                    </Button>
                  </div>
                ))}
                <Button
                  size="sm"
                  variant="secondary"
                  disabled={busy}
                  onClick={() => void mutate(() => api.probeConnection(c.id))}
                >
                  重新检测
                </Button>
                <Button
                  size="sm"
                  variant="ghost"
                  disabled={busy}
                  onClick={() => void mutate(() => api.revokeConnection(c.id))}
                >
                  断开连接
                </Button>
              </div>
            )}
          </SettingsRow>
        );
      })}
      {ready && (
        <SettingsRow
          label={rows.length ? '添加服务' : '尚未连接外部服务'}
          control={
            <Button
              size="sm"
              variant="primary"
              disabled={busy}
              onClick={() => setEditing(editing === 'new' ? '' : 'new')}
            >
              {editing === 'new' ? '取消' : '添加连接'}
            </Button>
          }
        >
          {editing === 'new' && <McpConnectForm api={api} scope={scope} options={options} onConnected={done} />}
        </SettingsRow>
      )}
    </AgentSettingsSurface>
  );
}

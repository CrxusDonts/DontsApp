import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button } from '@dontsapp/ui/kit/button';
import { preferredScrollBehavior } from '@dontsapp/ui/kit/motion';
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@dontsapp/ui/kit/select';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { useQuery } from '@tanstack/react-query';
import { Globe, Plug, ShieldCheck } from 'lucide-react';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useAuthenticatedFetch } from '../../app/auth-providers';
import { useBackendClient } from '../../app/providers';
import { queryKeys } from '../../app/query-keys';
import { getPlatform } from '../../platform/runtime';
import { SettingsListSkeleton } from '../../ui/settings-list-skeleton';
import { useAccountId } from '../auth/account-scope';
import { createPersonalAgentApi } from '../personal-agent/personal-agent-api';
import { CapturePermissions } from '../personal-agent/settings/capture-permissions';
import { ConnectionSettingsPanel } from '../personal-agent/settings/connection-settings';
import { ToolServiceSettingsPanel } from './tool-service-settings';
import { createToolServiceSettingsApi } from './tool-service-settings-api';

export function ConnectionsSettings({
  conversation,
  focusPermissions = false,
}: {
  conversation?: string | undefined;
  focusPermissions?: boolean;
}) {
  const client = useBackendClient();
  const authFetch = useAuthenticatedFetch();
  const services = useMemo(() => createToolServiceSettingsApi(client), [client]);
  const owner = useAccountId();
  const origin = getPlatform().apiOrigin;
  const api = useMemo(() => createPersonalAgentApi(client, authFetch, origin), [client, authFetch, origin]);
  const scope = JSON.stringify([origin, owner]);
  const [selected, setSelected] = useState(conversation ?? '');
  const servicesRef = useRef<HTMLDivElement>(null);
  const mcpRef = useRef<HTMLDivElement>(null);
  const permissions = useRef<HTMLDivElement>(null);
  const composing = useRef(false);
  useEffect(() => setSelected(conversation ?? ''), [conversation, owner]);
  const positionPermissions = useCallback(() => {
    if (focusPermissions) permissions.current?.scrollIntoView({ behavior: preferredScrollBehavior(), block: 'start' });
  }, [focusPermissions]);
  useEffect(positionPermissions, [positionPermissions, owner]);
  const conversations = useQuery({
    queryKey: queryKeys.personalAgent.conversations(origin, owner),
    queryFn: ({ signal }) => api.list(signal),
    enabled: !!owner,
  });
  if (!owner) {
    return (
      <div className="da-glass-panel rounded-da-panel">
        <SettingsListSkeleton label="正在读取账号…" rows={3} />
      </div>
    );
  }
  const active = conversations.data?.some(item => item.id === selected) ? selected : undefined;
  return (
    <>
      <nav aria-label="连接分区跳转" className="mb-5 flex flex-wrap items-center gap-2">
        <Button
          type="button"
          size="sm"
          variant="secondary"
          className="h-8 rounded-da-ribbon px-3.5 text-[12px] text-da-ink-2 hover:text-da-ink"
          onClick={() =>
            servicesRef.current?.scrollIntoView({
              behavior: preferredScrollBehavior(),
              block: 'start',
            })
          }
        >
          <Globe size={13} aria-hidden="true" />
          工具服务
        </Button>
        <Button
          type="button"
          size="sm"
          variant="secondary"
          className="h-8 rounded-da-ribbon px-3.5 text-[12px] text-da-ink-2 hover:text-da-ink"
          onClick={() => mcpRef.current?.scrollIntoView({ behavior: preferredScrollBehavior(), block: 'start' })}
        >
          <Plug size={13} aria-hidden="true" />
          MCP 服务
        </Button>
        <Button
          type="button"
          size="sm"
          variant="secondary"
          className="h-8 rounded-da-ribbon px-3.5 text-[12px] text-da-ink-2 hover:text-da-ink"
          onClick={() =>
            permissions.current?.scrollIntoView({
              behavior: preferredScrollBehavior(),
              block: 'start',
            })
          }
        >
          <ShieldCheck size={13} aria-hidden="true" />
          收集授权
        </Button>
      </nav>
      <div ref={servicesRef}>
        <ToolServiceSettingsPanel key={`services:${scope}`} api={services} scope={scope} />
      </div>
      <div ref={mcpRef}>
        <ConnectionSettingsPanel key={scope} api={api} scope={scope} onReady={positionPermissions} />
      </div>
      <div ref={permissions}>
        <CapturePermissions
          key={scope}
          api={api}
          scope={scope}
          conversation={active}
          titleControl={
            <Select
              value={active ?? ''}
              onValueChange={setSelected}
              disabled={conversations.isPending || conversations.isError || !conversations.data?.length}
            >
              <SelectTrigger
                aria-label="授权会话"
                className="h-7 max-w-[260px]"
                onCompositionStart={() => {
                  composing.current = true;
                }}
                onCompositionEnd={() => {
                  composing.current = false;
                }}
                onKeyDownCapture={event => {
                  if (
                    (composing.current || isImeComposing(event)) &&
                    (event.key === 'Enter' || event.key === 'Escape')
                  ) {
                    event.preventDefault();
                    event.stopPropagation();
                  }
                }}
              >
                <SelectValue placeholder="选择会话" />
              </SelectTrigger>
              <SelectContent
                onCompositionStart={() => {
                  composing.current = true;
                }}
                onCompositionEnd={() => {
                  composing.current = false;
                }}
                onKeyDownCapture={event => {
                  if (
                    (composing.current || isImeComposing(event)) &&
                    (event.key === 'Enter' || event.key === 'Escape')
                  ) {
                    event.preventDefault();
                    event.stopPropagation();
                  }
                }}
                onEscapeKeyDown={event => {
                  if (composing.current || isImeComposing(event)) event.preventDefault();
                }}
              >
                {conversations.data?.map(item => (
                  <SelectItem key={item.id} value={item.id}>
                    {item.title}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          }
          emptyState={
            conversations.isError ? (
              <p role="alert">
                会话暂时无法读取。
                <Button variant="ghost" size="sm" onClick={() => void conversations.refetch()}>
                  重试
                </Button>
              </p>
            ) : conversations.isPending ? (
              <p role="status">
                <Spinner className="me-1.5 align-middle" />
                正在读取会话…
              </p>
            ) : !conversations.data?.length ? (
              <p>
                还没有会话。
                <a className="text-da-accent-fg hover:underline" href="/agent">
                  前往 Agent 新建会话
                </a>
              </p>
            ) : (
              '选择会话后管理收集授权。'
            )
          }
        />
      </div>
    </>
  );
}

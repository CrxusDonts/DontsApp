import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Input } from '@dontsapp/ui/kit/input';
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@dontsapp/ui/kit/select';
import { Link, Rss } from 'lucide-react';
import { useCallback, useEffect, useId, useRef, useState } from 'react';
import { Field } from '../../ui/field';
import { InlineNotice } from '../../ui/inline-notice';
import { LoadingPlaceholder } from '../../ui/loading-placeholder';
import type {
  SubscriptionApi,
  SubscriptionCandidate,
  SubscriptionOverview,
  SubscriptionSource,
} from './subscription-api';
import { SubscriptionDialog, UNGROUPED_OPTION } from './subscription-dialog';
import { safeSubscriptionLink, subscriptionError } from './subscription-reading-session';

export function SubscriptionDiscoveryDialog({
  api,
  overview,
  initialUrl = '',
  initialGroupId = '',
  onClose,
  onSelected,
}: {
  api: SubscriptionApi;
  overview: SubscriptionOverview | undefined;
  initialUrl?: string;
  initialGroupId?: string;
  onClose: () => void;
  onSelected: (source: SubscriptionSource) => void;
}) {
  const [url, setUrl] = useState(initialUrl);
  const [groupId, setGroupId] = useState(initialGroupId);
  const [busy, setBusy] = useState(false);
  const [candidates, setCandidates] = useState<SubscriptionCandidate[]>([]);
  const [chosen, setChosen] = useState<SubscriptionCandidate>();
  const [error, setError] = useState<string>();
  const radioName = useId();
  const existing = overview?.sources.find(source => source.feedUrl === chosen?.feedUrl);
  const discoveredInitial = useRef(false);
  const discover = useCallback(
    async (address: string) => {
      const input = safeSubscriptionLink(address.trim(), '');
      if (!input) {
        setError('请输入公开的 HTTP 或 HTTPS 网页、RSS 或 Atom 地址。');
        return;
      }
      setBusy(true);
      setError(undefined);
      setChosen(undefined);
      try {
        const result = await api.discover(input);
        setCandidates(result.candidates);
        setChosen(result.candidates[0]);
        if (!result.candidates.length) setError('这个网页没有声明订阅源，请粘贴 RSS 或 Atom 地址。');
      } catch (error) {
        setCandidates([]);
        setError(subscriptionError(error, '暂时无法查找订阅源，请检查网址后重试。'));
      } finally {
        setBusy(false);
      }
    },
    [api],
  );
  useEffect(() => {
    if (!initialUrl || discoveredInitial.current) return;
    discoveredInitial.current = true;
    void discover(initialUrl);
  }, [discover, initialUrl]);
  const add = async () => {
    if (!chosen || busy) return;
    if (existing?.active) {
      onSelected(existing);
      return;
    }
    setBusy(true);
    setError(undefined);
    try {
      onSelected(await api.createSource(chosen.feedUrl, groupId || undefined));
    } catch (error) {
      setError(subscriptionError(error, '暂时无法添加订阅，请重试。'));
    } finally {
      setBusy(false);
    }
  };
  return (
    <SubscriptionDialog
      title="添加订阅"
      description="粘贴博客首页、RSS 或 Atom 地址，先查看可用的订阅源。"
      busy={busy}
      onClose={onClose}
      footer={
        chosen ? (
          <Button size="lg" variant="primary" busy={busy} onClick={() => void add()}>
            {existing?.active ? '已订阅 · 打开来源' : existing ? '重新订阅' : '确认订阅'}
          </Button>
        ) : undefined
      }
    >
      <form
        onSubmit={event => {
          event.preventDefault();
          void discover(url);
        }}
        className="flex items-end gap-2"
      >
        <Field label="网址" className="min-w-0 flex-1">
          {fieldProps => (
            <Input
              {...fieldProps}
              type="text"
              inputMode="url"
              autoCapitalize="none"
              spellCheck={false}
              className="h-10"
              value={url}
              placeholder="https://example.com"
              onChange={event => {
                setUrl(event.currentTarget.value);
                setCandidates([]);
                setChosen(undefined);
                setError(undefined);
              }}
              disabled={busy}
            />
          )}
        </Field>
        <Button size="lg" type="submit" variant="secondary" busy={busy && !chosen} disabled={busy}>
          <Link size={15} aria-hidden="true" /> 查找
        </Button>
      </form>
      {busy && !chosen && candidates.length === 0 && <LoadingPlaceholder compact label="正在查找订阅源…" />}
      {candidates.length > 0 && (
        <fieldset className="m-0 grid min-w-0 gap-2 border-0 p-0" disabled={busy}>
          <legend className="mb-1 text-[13px] font-medium text-da-ink">可订阅的来源</legend>
          {candidates.map(candidate => {
            const selected = chosen?.feedUrl === candidate.feedUrl;
            return (
              <label
                key={candidate.feedUrl}
                className={cn(
                  'flex min-w-0 cursor-pointer items-start gap-3 rounded-da-tile border-[0.5px] p-3.5 transition-[background-color,border-color,opacity] duration-(--da-dur-fast) active:opacity-70',
                  selected
                    ? 'border-da-amber/60 bg-da-well ring-1 ring-da-amber/30'
                    : 'border-da-hairline/70 bg-da-well/45 hover:bg-da-well/75',
                )}
              >
                <input
                  type="radio"
                  name={radioName}
                  className="mt-0.5 accent-da-amber"
                  checked={selected}
                  onChange={() => setChosen(candidate)}
                />
                <div className="min-w-0">
                  <span className="flex items-center gap-1.5 text-sm font-semibold text-da-ink">
                    <Rss size={14} className={selected ? 'text-da-amber' : 'text-da-ink-2'} aria-hidden="true" />
                    <span className="wrap-anywhere">{candidate.title}</span>
                  </span>
                  {candidate.siteUrl && (
                    <span className="mt-1 block wrap-anywhere text-xs text-da-ink-2">{candidate.siteUrl}</span>
                  )}
                  <span className="mt-1 block wrap-anywhere text-xs text-da-ink-2">{candidate.feedUrl}</span>
                  {candidate.recentTitles.length > 0 && (
                    <ul className="mb-0 mt-2 grid gap-1 pl-4 text-xs text-da-ink-2">
                      {candidate.recentTitles.map((title, index) => (
                        <li key={`${index}:${title}`}>{title}</li>
                      ))}
                    </ul>
                  )}
                </div>
              </label>
            );
          })}
        </fieldset>
      )}
      {chosen && !existing?.active && (
        <Field label="分组">
          {fieldProps => (
            <Select
              value={groupId || UNGROUPED_OPTION}
              disabled={busy}
              onValueChange={value => setGroupId(value === UNGROUPED_OPTION ? '' : value)}
            >
              <SelectTrigger id={fieldProps.id} aria-invalid={fieldProps['aria-invalid']} className="h-10 w-full">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value={UNGROUPED_OPTION}>未分组</SelectItem>
                {overview?.groups.map(group => (
                  <SelectItem key={group.id} value={group.id}>
                    {group.name}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          )}
        </Field>
      )}
      {error && <InlineNotice tone="error">{error}</InlineNotice>}
    </SubscriptionDialog>
  );
}

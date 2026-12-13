import { Button } from '@dontsapp/ui/kit/button';
import { Folder, RefreshCw, Rss } from 'lucide-react';
import { type SubmitEvent, useId, useState } from 'react';
import { formatLocalDateTime24 } from '../../ui/format-utils';
import type { SubscriptionApi, SubscriptionGroup, SubscriptionOverview, SubscriptionSource } from './subscription-api';
import { SubscriptionDialog, subscriptionFieldClass } from './subscription-dialog';
import { subscriptionError } from './subscription-reading-session';

type Edit =
  | { action: 'name'; group?: SubscriptionGroup }
  | { action: 'delete'; group: SubscriptionGroup }
  | { action: 'unsubscribe'; source: SubscriptionSource };

export function SubscriptionManagement({
  api,
  overview,
  onClose,
  onChanged,
  onRefresh,
}: {
  api: SubscriptionApi;
  overview: SubscriptionOverview | undefined;
  onClose: () => void;
  onChanged: () => Promise<unknown>;
  onRefresh: (id: string) => Promise<void>;
}) {
  const [edit, setEdit] = useState<Edit>();
  const [name, setName] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string>();
  const nameId = useId();
  const operation = async (run: () => Promise<unknown>) => {
    setBusy(true);
    setError(undefined);
    try {
      await run();
      await onChanged();
      setEdit(undefined);
    } catch (error) {
      setError(subscriptionError(error, '暂时无法更新订阅，请重试。'));
    } finally {
      setBusy(false);
    }
  };
  const changeGroup = (event: SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (edit?.action !== 'name') return;
    const next = name.trim();
    if (!next || Array.from(next).length > 100) {
      setError('分组名称须包含 1 至 100 个字符。');
      return;
    }
    void operation(() => (edit.group ? api.renameGroup(edit.group.id, next) : api.createGroup(next)));
  };
  const moveSource = (id: string, groupId: string | null) => operation(() => api.patchSource(id, { groupId }));
  const setActive = (id: string, active: boolean) => operation(() => api.patchSource(id, { active }));
  const title =
    edit?.action === 'name'
      ? edit.group
        ? '重命名分组'
        : '新建分组'
      : edit?.action === 'delete'
        ? '删除分组'
        : edit?.action === 'unsubscribe'
          ? '取消订阅'
          : '管理订阅';
  const choose = (next?: Edit) => {
    setEdit(next);
    setName(next?.action === 'name' ? (next.group?.name ?? '') : '');
    setError(undefined);
  };
  return (
    <SubscriptionDialog title={title} busy={busy} onClose={edit ? () => choose() : onClose}>
      {edit?.action === 'name' ? (
        <form className="grid gap-3" onSubmit={changeGroup}>
          <label htmlFor={nameId}>分组名称</label>
          <input
            id={nameId}
            value={name}
            className={subscriptionFieldClass}
            disabled={busy}
            onChange={event => setName(event.currentTarget.value)}
          />
          <div className="flex justify-end gap-2">
            <Button onClick={() => choose()} disabled={busy}>
              返回
            </Button>
            <Button type="submit" variant="primary" disabled={!name.trim()} busy={busy}>
              保存分组
            </Button>
          </div>
        </form>
      ) : edit?.action === 'delete' || edit?.action === 'unsubscribe' ? (
        <div className="grid gap-4">
          <p className="m-0 leading-relaxed text-da-ink-2">
            {edit.action === 'delete'
              ? `删除「${edit.group.name}」后，其中的来源会移到未分组。`
              : `「${edit.source.title}」将停止更新。已有文章可在「已退订」中查看。`}
          </p>
          <div className="flex justify-end gap-2">
            <Button onClick={() => choose()} disabled={busy}>
              返回
            </Button>
            {edit.action === 'delete' ? (
              <Button variant="danger" busy={busy} onClick={() => void operation(() => api.deleteGroup(edit.group.id))}>
                删除分组
              </Button>
            ) : (
              <Button variant="danger" busy={busy} onClick={() => void setActive(edit.source.id, false)}>
                取消订阅
              </Button>
            )}
          </div>
        </div>
      ) : (
        <>
          <section aria-label="分组" className="grid gap-2">
            <div className="flex items-center justify-between gap-2">
              <h3 className="m-0 text-sm font-semibold">分组</h3>
              <Button
                className="pointer-coarse:min-h-11"
                variant="ghost"
                disabled={busy}
                onClick={() => choose({ action: 'name' })}
              >
                新建分组
              </Button>
            </div>
            {overview?.groups.map(group => (
              <div
                key={group.id}
                className="flex min-w-0 flex-wrap items-center gap-1 rounded-da-tile bg-da-well/60 px-3 py-1"
              >
                <Folder size={15} aria-hidden="true" className="shrink-0 text-da-ink-2" />
                <span className="min-w-0 flex-1 wrap-anywhere px-1 font-medium">{group.name}</span>
                <Button
                  className="pointer-coarse:min-h-11"
                  variant="ghost"
                  disabled={busy}
                  onClick={() => choose({ action: 'name', group })}
                >
                  重命名
                </Button>
                <Button
                  className="pointer-coarse:min-h-11"
                  variant="ghost"
                  disabled={busy}
                  onClick={() => choose({ action: 'delete', group })}
                >
                  删除
                </Button>
              </div>
            ))}
          </section>
          <section aria-label="来源" className="grid gap-2">
            <h3 className="m-0 text-sm font-semibold">来源</h3>
            {!overview?.sources.length && <p className="m-0 mb-2 text-da-ink-2">还没有来源。</p>}
            {overview?.sources.map(source => (
              <div key={source.id} className="grid min-w-0 gap-2 rounded-da-tile bg-da-well/60 p-3">
                <div className="flex min-w-0 items-center gap-2">
                  <Rss size={15} aria-hidden="true" className="shrink-0 text-da-ink-2" />
                  <span className="wrap-anywhere font-semibold">{source.title}</span>
                </div>
                <div className="wrap-anywhere text-xs text-da-ink-2">{source.feedUrl}</div>
                <p className="m-0 text-xs text-da-ink-2">
                  {!source.active
                    ? '已退订'
                    : source.refreshing
                      ? '正在检查更新…'
                      : source.lastSuccessAt
                        ? `最近成功 ${formatLocalDateTime24(source.lastSuccessAt, 'zh-CN')}`
                        : '等待首次更新'}
                </p>
                {source.lastError && <p className="m-0 wrap-anywhere text-xs text-da-danger">{source.lastError}</p>}
                {source.active ? (
                  <div className="flex flex-wrap items-center gap-1.5">
                    <select
                      aria-label={`${source.title}的分组`}
                      className={`${subscriptionFieldClass} w-auto max-w-full flex-1`}
                      value={source.groupId ?? ''}
                      disabled={busy}
                      onChange={event => void moveSource(source.id, event.currentTarget.value || null)}
                    >
                      <option value="">未分组</option>
                      {overview.groups.map(group => (
                        <option key={group.id} value={group.id}>
                          {group.name}
                        </option>
                      ))}
                    </select>
                    <Button
                      className="pointer-coarse:min-h-11"
                      variant="ghost"
                      disabled={busy || source.refreshing}
                      onClick={() => void operation(() => onRefresh(source.id))}
                    >
                      <RefreshCw size={14} aria-hidden="true" /> 更新
                    </Button>
                    <Button
                      className="pointer-coarse:min-h-11"
                      variant="ghost"
                      disabled={busy}
                      onClick={() => choose({ action: 'unsubscribe', source })}
                    >
                      退订
                    </Button>
                  </div>
                ) : (
                  <Button
                    className="justify-self-end"
                    variant="secondary"
                    disabled={busy}
                    onClick={() => void setActive(source.id, true)}
                  >
                    重新订阅
                  </Button>
                )}
              </div>
            ))}
          </section>
        </>
      )}
      {error && (
        <p role="alert" className="m-0 text-sm text-da-danger">
          {error}
        </p>
      )}
    </SubscriptionDialog>
  );
}

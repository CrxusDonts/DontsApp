import { Button } from '@dontsapp/ui/kit/button';
import { DialogClose, DialogFooter } from '@dontsapp/ui/kit/dialog';
import { Input } from '@dontsapp/ui/kit/input';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@dontsapp/ui/kit/select';
import { Folder, Pencil, RefreshCw, Rss, Trash2 } from 'lucide-react';
import { type SubmitEvent, useState } from 'react';
import { EmptyState } from '../../ui/empty-state';
import { Field } from '../../ui/field';
import { formatLocalDateTime24 } from '../../ui/format-utils';
import { InlineNotice } from '../../ui/inline-notice';
import type { SubscriptionApi, SubscriptionGroup, SubscriptionOverview, SubscriptionSource } from './subscription-api';
import { SubscriptionDialog, UNGROUPED_OPTION } from './subscription-dialog';
import { SubscriptionOpmlPanel } from './subscription-opml-panel';
import { subscriptionError } from './subscription-reading-session';

type Edit =
  | { action: 'name'; group?: SubscriptionGroup }
  | { action: 'delete'; group: SubscriptionGroup }
  | { action: 'renameSource'; source: SubscriptionSource }
  | { action: 'unsubscribe'; source: SubscriptionSource }
  | { action: 'deleteSource'; source: SubscriptionSource };

type Tab = 'organize' | 'opml';

export function SubscriptionManagement({
  api,
  overview,
  initialTab = 'organize',
  onClose,
  onChanged,
  onRefresh,
}: {
  api: SubscriptionApi;
  overview: SubscriptionOverview | undefined;
  initialTab?: Tab | undefined;
  onClose: () => void;
  onChanged: () => Promise<unknown>;
  onRefresh: (id: string) => Promise<void>;
}) {
  const [tab, setTab] = useState<Tab>(initialTab);
  const [edit, setEdit] = useState<Edit>();
  const [name, setName] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string>();

  const operation = async (run: () => Promise<unknown>) => {
    setBusy(true);
    setError(undefined);
    try {
      await run();
      await onChanged();
      setEdit(undefined);
    } catch (err) {
      setError(subscriptionError(err, '暂时无法更新订阅，请重试。'));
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

  const changeSourceTitle = (event: SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (edit?.action !== 'renameSource') return;
    const next = name.trim();
    if (Array.from(next).length > 200) {
      setError('来源名称不能超过 200 个字符。');
      return;
    }
    void operation(() => api.patchSource(edit.source.id, { title: next || null }));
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
        : edit?.action === 'renameSource'
          ? '重命名来源'
          : edit?.action === 'unsubscribe'
            ? '取消订阅'
            : edit?.action === 'deleteSource'
              ? '删除订阅来源'
              : '管理订阅';

  const choose = (next?: Edit) => {
    setEdit(next);
    setName(
      next?.action === 'name' ? (next.group?.name ?? '') : next?.action === 'renameSource' ? next.source.title : '',
    );
    setError(undefined);
  };

  const hasActiveSources = Boolean(overview?.sources.some(source => source.active));

  return (
    <SubscriptionDialog
      title={title}
      busy={busy}
      onClose={onClose}
      onBack={edit ? () => choose() : undefined}
      footer={
        edit ? undefined : (
          <DialogClose asChild>
            <Button variant="secondary" disabled={busy}>
              关闭
            </Button>
          </DialogClose>
        )
      }
    >
      {edit?.action === 'name' ? (
        <form className="grid gap-3" onSubmit={changeGroup}>
          <Field label="分组名称">
            {fieldProps => (
              <Input
                {...fieldProps}
                value={name}
                placeholder="例如：技术博客、Newsletter"
                className="h-10"
                disabled={busy}
                onChange={event => setName(event.currentTarget.value)}
              />
            )}
          </Field>
          <DialogFooter>
            <Button onClick={() => choose()} disabled={busy}>
              返回
            </Button>
            <Button type="submit" variant="primary" disabled={!name.trim()} busy={busy}>
              保存分组
            </Button>
          </DialogFooter>
        </form>
      ) : edit?.action === 'renameSource' ? (
        <form className="grid gap-3" onSubmit={changeSourceTitle}>
          <Field label="自定义显示名称（留空则恢复源站原标题）">
            {fieldProps => (
              <Input
                {...fieldProps}
                value={name}
                placeholder={edit.source.title}
                className="h-10"
                disabled={busy}
                onChange={event => setName(event.currentTarget.value)}
              />
            )}
          </Field>
          <DialogFooter>
            <Button onClick={() => choose()} disabled={busy}>
              返回
            </Button>
            <Button
              type="button"
              variant="ghost"
              disabled={busy}
              onClick={() => void operation(() => api.patchSource(edit.source.id, { title: null }))}
            >
              恢复原标题
            </Button>
            <Button type="submit" variant="primary" busy={busy}>
              保存名称
            </Button>
          </DialogFooter>
        </form>
      ) : edit?.action === 'delete' || edit?.action === 'unsubscribe' || edit?.action === 'deleteSource' ? (
        <div className="grid gap-4">
          <p className="m-0 leading-relaxed text-da-ink-2">
            {edit.action === 'delete'
              ? `删除「${edit.group.name}」后，其中的来源会移到未分组。`
              : edit.action === 'unsubscribe'
                ? `「${edit.source.title}」将停止更新。已有文章可在「已退订」中查看。`
                : `彻底删除「${edit.source.title}」及其未收集的文章条目。已存入收集箱的卡片仍会完整保留，此操作不可撤销。`}
          </p>
          <DialogFooter>
            <Button onClick={() => choose()} disabled={busy}>
              返回
            </Button>
            {edit.action === 'delete' ? (
              <Button variant="danger" busy={busy} onClick={() => void operation(() => api.deleteGroup(edit.group.id))}>
                删除分组
              </Button>
            ) : edit.action === 'unsubscribe' ? (
              <Button variant="danger" busy={busy} onClick={() => void setActive(edit.source.id, false)}>
                取消订阅
              </Button>
            ) : (
              <Button
                variant="danger"
                busy={busy}
                onClick={() => void operation(() => api.deleteSource(edit.source.id))}
              >
                彻底删除
              </Button>
            )}
          </DialogFooter>
        </div>
      ) : (
        <div className="grid gap-4">
          <Segmented
            aria-label="管理选项"
            fullWidth
            value={tab}
            onValueChange={next => setTab(next as Tab)}
            options={[
              { value: 'organize', label: '分组与来源' },
              { value: 'opml', label: 'OPML 导入 / 导出' },
            ]}
          />
          {tab === 'opml' ? (
            <SubscriptionOpmlPanel api={api} hasActiveSources={hasActiveSources} onImported={onChanged} />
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
                {!overview?.groups.length && (
                  <p className="m-0 rounded-da-tile bg-da-well/45 px-3 py-2.5 text-xs text-da-ink-2">
                    暂无分组，点击右上角「新建分组」可归类订阅来源。
                  </p>
                )}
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
                {!overview?.sources.length && <EmptyState icon={<Rss size={24} />}>还没有来源。</EmptyState>}
                {overview?.sources.map(source => (
                  <div key={source.id} className="grid min-w-0 gap-2 rounded-da-tile bg-da-well/60 p-3">
                    <div className="flex min-w-0 items-center gap-2">
                      <Rss size={15} aria-hidden="true" className="shrink-0 text-da-ink-2" />
                      <span className="min-w-0 flex-1 wrap-anywhere font-semibold">{source.title}</span>
                      <Button
                        size="sm"
                        variant="ghost"
                        disabled={busy}
                        aria-label={`重命名${source.title}`}
                        onClick={() => choose({ action: 'renameSource', source })}
                      >
                        <Pencil size={13} aria-hidden="true" />
                        改名
                      </Button>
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
                        <Select
                          value={source.groupId ?? UNGROUPED_OPTION}
                          disabled={busy}
                          onValueChange={value => void moveSource(source.id, value === UNGROUPED_OPTION ? null : value)}
                        >
                          <SelectTrigger aria-label={`${source.title}的分组`} className="h-10 w-auto max-w-full flex-1">
                            <SelectValue />
                          </SelectTrigger>
                          <SelectContent>
                            <SelectItem value={UNGROUPED_OPTION}>未分组</SelectItem>
                            {overview.groups.map(group => (
                              <SelectItem key={group.id} value={group.id}>
                                {group.name}
                              </SelectItem>
                            ))}
                          </SelectContent>
                        </Select>
                        <Button
                          className="pointer-coarse:min-h-11"
                          variant="ghost"
                          disabled={busy || source.refreshing}
                          onClick={() => void operation(() => onRefresh(source.id))}
                        >
                          <RefreshCw
                            size={14}
                            className={source.refreshing ? 'motion-safe:animate-spin' : undefined}
                            aria-hidden="true"
                          />{' '}
                          更新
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
                      <div className="flex flex-wrap items-center justify-end gap-2">
                        <Button
                          variant="ghost"
                          disabled={busy}
                          onClick={() => choose({ action: 'deleteSource', source })}
                        >
                          <Trash2 size={14} aria-hidden="true" />
                          彻底删除
                        </Button>
                        <Button variant="secondary" disabled={busy} onClick={() => void setActive(source.id, true)}>
                          重新订阅
                        </Button>
                      </div>
                    )}
                  </div>
                ))}
              </section>
            </>
          )}
        </div>
      )}
      {error && <InlineNotice tone="error">{error}</InlineNotice>}
    </SubscriptionDialog>
  );
}

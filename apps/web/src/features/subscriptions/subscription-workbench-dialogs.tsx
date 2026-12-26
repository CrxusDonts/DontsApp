import { Button } from '@dontsapp/ui/kit/button';
import { DialogClose } from '@dontsapp/ui/kit/dialog';
import { Input } from '@dontsapp/ui/kit/input';
import { type SubmitEvent, useState } from 'react';
import { Field } from '../../ui/field';
import { InlineNotice } from '../../ui/inline-notice';
import type {
  SubscriptionApi,
  SubscriptionBatch,
  SubscriptionGroup,
  SubscriptionOverview,
  SubscriptionSource,
} from './subscription-api';
import { SubscriptionDialog } from './subscription-dialog';
import { SubscriptionDiscoveryDialog } from './subscription-discovery';
import type { SubscriptionScope } from './subscription-location';
import { SubscriptionManagement } from './subscription-management';
import { subscriptionError } from './subscription-reading-session';
import { SubscriptionSources, subscriptionScopeTitle } from './subscription-sources';

export type WorkbenchDialogState =
  | { type: 'add'; url?: string | undefined; groupId?: string | undefined }
  | { type: 'sources' }
  | { type: 'manage'; tab?: 'organize' | 'opml' | undefined }
  | { type: 'batch'; scope: SubscriptionScope }
  | { type: 'groupName'; group?: SubscriptionGroup | undefined }
  | { type: 'deleteGroup'; group: SubscriptionGroup }
  | { type: 'renameSource'; source: SubscriptionSource }
  | { type: 'deleteSource'; source: SubscriptionSource };

export function SubscriptionWorkbenchDialogs({
  api,
  overview,
  scope,
  dialog,
  batch,
  batchBusy,
  batchError,
  onSetDialog,
  onSelectScope,
  onAdded,
  onReload,
  onRefresh,
  onPreviewBatch,
  onApplyBatch,
}: {
  api: SubscriptionApi;
  overview: SubscriptionOverview | undefined;
  scope: SubscriptionScope;
  dialog: WorkbenchDialogState | undefined;
  batch: SubscriptionBatch | undefined;
  batchBusy: boolean;
  batchError: string | undefined;
  onSetDialog: (next: WorkbenchDialogState | undefined) => void;
  onSelectScope: (next: SubscriptionScope) => void;
  onAdded: (source: SubscriptionSource) => void;
  onReload: () => Promise<unknown>;
  onRefresh: (id?: string) => Promise<void>;
  onPreviewBatch: (targetScope: SubscriptionScope) => Promise<void>;
  onApplyBatch: () => Promise<void>;
}) {
  const [quickInput, setQuickInput] = useState('');
  const [quickBusy, setQuickBusy] = useState(false);
  const [quickError, setQuickError] = useState<string>();
  const [lastDialog, setLastDialog] = useState<WorkbenchDialogState>();

  if (dialog !== lastDialog) {
    setLastDialog(dialog);
    setQuickError(undefined);
    if (dialog?.type === 'groupName') setQuickInput(dialog.group?.name ?? '');
    else if (dialog?.type === 'renameSource') setQuickInput(dialog.source.title);
  }

  const runQuickMutation = async (run: () => Promise<unknown>, nextScope?: SubscriptionScope) => {
    setQuickBusy(true);
    setQuickError(undefined);
    try {
      await run();
      await onReload();
      if (nextScope) onSelectScope(nextScope);
      else onSetDialog(undefined);
    } catch (error) {
      setQuickError(subscriptionError(error, '操作失败，请重试。'));
    } finally {
      setQuickBusy(false);
    }
  };

  const submitGroupDialog = (event: SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (dialog?.type !== 'groupName') return;
    const trimmed = quickInput.trim();
    if (!trimmed || Array.from(trimmed).length > 100) {
      setQuickError('分组名称须包含 1 至 100 个字符。');
      return;
    }
    void runQuickMutation(() => (dialog.group ? api.renameGroup(dialog.group.id, trimmed) : api.createGroup(trimmed)));
  };

  const submitRenameSourceDialog = (event: SubmitEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (dialog?.type !== 'renameSource') return;
    const trimmed = quickInput.trim();
    if (Array.from(trimmed).length > 200) {
      setQuickError('来源名称不能超过 200 个字符。');
      return;
    }
    void runQuickMutation(() => api.patchSource(dialog.source.id, { title: trimmed || null }));
  };

  if (!dialog) return null;

  if (dialog.type === 'sources') {
    return (
      <SubscriptionDialog
        title="订阅源"
        onClose={() => onSetDialog(undefined)}
        footer={
          <>
            <Button onClick={() => onSetDialog({ type: 'manage' })}>管理订阅</Button>
            <Button variant="primary" onClick={() => onSetDialog({ type: 'add' })}>
              添加订阅
            </Button>
          </>
        }
      >
        <SubscriptionSources overview={overview} scope={scope} onSelect={onSelectScope} />
      </SubscriptionDialog>
    );
  }

  if (dialog.type === 'add') {
    return (
      <SubscriptionDiscoveryDialog
        api={api}
        overview={overview}
        initialUrl={dialog.url ?? ''}
        initialGroupId={dialog.groupId ?? scope.groupId ?? ''}
        onClose={() => onSetDialog(undefined)}
        onSelected={onAdded}
        onGroupsChanged={onReload}
      />
    );
  }

  if (dialog.type === 'manage') {
    return (
      <SubscriptionManagement
        api={api}
        overview={overview}
        initialTab={dialog.tab}
        onChanged={onReload}
        onRefresh={onRefresh}
        onClose={() => onSetDialog(undefined)}
      />
    );
  }

  if (dialog.type === 'batch') {
    const batchTitle = subscriptionScopeTitle(overview, dialog.scope);
    return (
      <SubscriptionDialog
        title="全部标为已读"
        busy={batchBusy}
        onClose={() => onSetDialog(undefined)}
        footer={
          <>
            <DialogClose asChild>
              <Button disabled={batchBusy}>取消</Button>
            </DialogClose>
            {batch ? (
              <Button variant="primary" disabled={!batch.count} busy={batchBusy} onClick={() => void onApplyBatch()}>
                标为已读
              </Button>
            ) : (
              batchError && <Button onClick={() => void onPreviewBatch(dialog.scope)}>重试</Button>
            )}
          </>
        }
      >
        <p className="m-0 text-sm leading-relaxed text-da-ink-2">
          {batch
            ? `「${batchTitle}」的当前筛选有 ${batch.count} 篇未读。此后新到的文章会保留未读状态。`
            : batchBusy
              ? '正在统计未读文章…'
              : '未取得未读文章数量。'}
        </p>
        {batchError && <InlineNotice tone="error">{batchError}</InlineNotice>}
      </SubscriptionDialog>
    );
  }

  if (dialog.type === 'groupName') {
    return (
      <SubscriptionDialog
        title={dialog.group ? '重命名分组' : '新建分组'}
        busy={quickBusy}
        onClose={() => onSetDialog(undefined)}
      >
        <form className="grid gap-3" onSubmit={submitGroupDialog}>
          <Field label="分组名称">
            {fieldProps => (
              <Input
                {...fieldProps}
                value={quickInput}
                placeholder="例如：技术博客、Newsletter"
                className="h-10"
                disabled={quickBusy}
                onChange={event => setQuickInput(event.currentTarget.value)}
              />
            )}
          </Field>
          {quickError && <InlineNotice tone="error">{quickError}</InlineNotice>}
          <div className="flex justify-end gap-2">
            <DialogClose asChild>
              <Button type="button" disabled={quickBusy}>
                取消
              </Button>
            </DialogClose>
            <Button type="submit" variant="primary" disabled={!quickInput.trim()} busy={quickBusy}>
              保存
            </Button>
          </div>
        </form>
      </SubscriptionDialog>
    );
  }

  if (dialog.type === 'renameSource') {
    return (
      <SubscriptionDialog title="重命名来源" busy={quickBusy} onClose={() => onSetDialog(undefined)}>
        <form className="grid gap-3" onSubmit={submitRenameSourceDialog}>
          <Field label="自定义显示名称（留空则恢复原标题）">
            {fieldProps => (
              <Input
                {...fieldProps}
                value={quickInput}
                placeholder={dialog.source.title}
                className="h-10"
                disabled={quickBusy}
                onChange={event => setQuickInput(event.currentTarget.value)}
              />
            )}
          </Field>
          {quickError && <InlineNotice tone="error">{quickError}</InlineNotice>}
          <div className="flex justify-end gap-2">
            <DialogClose asChild>
              <Button type="button" disabled={quickBusy}>
                取消
              </Button>
            </DialogClose>
            <Button type="submit" variant="primary" busy={quickBusy}>
              保存
            </Button>
          </div>
        </form>
      </SubscriptionDialog>
    );
  }

  if (dialog.type === 'deleteGroup') {
    return (
      <SubscriptionDialog
        title="删除分组"
        busy={quickBusy}
        onClose={() => onSetDialog(undefined)}
        footer={
          <>
            <DialogClose asChild>
              <Button disabled={quickBusy}>取消</Button>
            </DialogClose>
            <Button
              variant="danger"
              busy={quickBusy}
              onClick={() =>
                void runQuickMutation(
                  () => api.deleteGroup(dialog.group.id),
                  scope.groupId === dialog.group.id ? { view: scope.view } : undefined,
                )
              }
            >
              删除分组
            </Button>
          </>
        }
      >
        <p className="m-0 text-sm leading-relaxed text-da-ink-2">
          删除「{dialog.group.name}」后，其中的来源会移到未分组。
        </p>
        {quickError && <InlineNotice tone="error">{quickError}</InlineNotice>}
      </SubscriptionDialog>
    );
  }

  return (
    <SubscriptionDialog
      title="删除订阅来源"
      busy={quickBusy}
      onClose={() => onSetDialog(undefined)}
      footer={
        <>
          <DialogClose asChild>
            <Button disabled={quickBusy}>取消</Button>
          </DialogClose>
          <Button
            variant="danger"
            busy={quickBusy}
            onClick={() =>
              void runQuickMutation(
                () => api.deleteSource(dialog.source.id),
                scope.sourceId === dialog.source.id ? { view: scope.view } : undefined,
              )
            }
          >
            彻底删除
          </Button>
        </>
      }
    >
      <p className="m-0 text-sm leading-relaxed text-da-ink-2">
        彻底删除「{dialog.source.title}」及其未收集的文章条目。已存入收集箱的卡片仍会完整保留，此操作不可撤销。
      </p>
      {quickError && <InlineNotice tone="error">{quickError}</InlineNotice>}
    </SubscriptionDialog>
  );
}

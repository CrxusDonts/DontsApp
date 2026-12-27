import { Badge } from '@dontsapp/ui/kit/badge';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@dontsapp/ui/kit/dialog';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { Tooltip } from '@dontsapp/ui/kit/tooltip';
import { Check, CircleUser, Copy, ExternalLink, RefreshCw } from 'lucide-react';
import { LayoutGroup, motion } from 'motion/react';
import { type RefObject, useId } from 'react';
import { InlineNotice } from '../../ui/inline-notice';
import type { BlogPostRecord, BlogSiteDraft, createBlogApi } from './blog-api';
import { BlogAvatar } from './blog-site-fields';
import { BlogSiteOverview } from './blog-site-overview';

export type BlogSiteStep = 'basic' | 'about' | 'preview' | 'complete';

export const blogSiteSteps = [
  { value: 'basic', label: '基本信息' },
  { value: 'about', label: '关于' },
  { value: 'preview', label: '预览' },
] as const;

export function BlogDepartureDialog({
  open,
  saving,
  onKeepEditing,
  onDiscardAndLeave,
  onSaveAndLeave,
}: {
  open: boolean;
  saving: boolean;
  onKeepEditing: () => void;
  onDiscardAndLeave: () => void;
  onSaveAndLeave: () => void;
}) {
  return (
    <Dialog
      open={open}
      onOpenChange={nextOpen => {
        if (!nextOpen && !saving) onKeepEditing();
      }}
    >
      <DialogContent showCloseButton={false}>
        <DialogHeader>
          <DialogTitle>站点资料尚未保存</DialogTitle>
          <DialogDescription>保存草稿后可以离开，也可以继续编辑或放弃本次修改。</DialogDescription>
        </DialogHeader>
        <DialogFooter className="border-t border-da-line pt-4">
          <Button variant="ghost" disabled={saving} onClick={onKeepEditing}>
            继续编辑
          </Button>
          <Button variant="ghost" disabled={saving} onClick={onDiscardAndLeave}>
            放弃并离开
          </Button>
          <Button variant="primary" disabled={saving} onClick={onSaveAndLeave}>
            保存草稿并离开
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

export function BlogSettingsHeader({
  loaded,
  loading,
  dirty,
  revision,
  draft,
  origin,
  publicBlogUrl,
  copiedUrl,
  statusLabel,
  onCopyUrl,
  readOverview,
  overviewRevision,
}: {
  loaded: boolean;
  loading: boolean;
  dirty: boolean;
  revision: number;
  draft: BlogSiteDraft;
  origin: string | null;
  publicBlogUrl: string | null;
  copiedUrl: boolean;
  statusLabel: string;
  onCopyUrl: () => void;
  readOverview: ReturnType<typeof createBlogApi>['overview'];
  overviewRevision: number;
}) {
  return (
    <header
      className="da-glass-panel mb-5 flex flex-col gap-4 rounded-da-panel p-5 @2xl:flex-row @2xl:items-center @2xl:justify-between"
      aria-label="站点状态"
    >
      <div className="grid min-w-0 grid-cols-[auto_minmax(0,1fr)] items-start gap-x-4 gap-y-2">
        <div className="flex size-14 items-center @lg:row-span-2 justify-center overflow-hidden rounded-full border-0 bg-da-well text-da-ink-3">
          {loaded && draft.avatarAssetId ? (
            <BlogAvatar assetId={draft.avatarAssetId} iconSize={28} />
          ) : (
            <CircleUser size={28} aria-hidden="true" />
          )}
        </div>
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-2">
            <p className="m-0 min-w-0 wrap-anywhere font-da-ui text-[19px] font-semibold tracking-[-0.015em] text-da-ink">
              {loaded ? draft.name || '个人博客' : '个人博客'}
            </p>
            {loaded && draft.role.trim() && <Badge tone="neutral">{draft.role.trim()}</Badge>}
          </div>
          {loaded && draft.tagline.trim() && (
            <p className="mt-1 mb-0 break-words text-[13px] text-da-ink-2">{draft.tagline.trim()}</p>
          )}
        </div>
        <div className="col-span-2 flex min-w-0 flex-wrap items-center gap-1.5 @lg:col-span-1">
          <span
            title={publicBlogUrl || origin || undefined}
            className="min-w-0 max-w-full truncate rounded-da-ribbon border-0 bg-da-well px-2.5 py-0.5 font-da-mono text-[11.5px] text-da-accent-fg"
          >
            {!loaded ? '读取站点配置后显示访问地址' : publicBlogUrl || origin || '博客地址尚未配置'}
          </span>
          {publicBlogUrl && (
            <div className="flex shrink-0 items-center gap-1.5">
              <Tooltip content={copiedUrl ? '已复制' : '复制博客地址'}>
                <IconButton
                  type="button"
                  size="sm"
                  variant="ghost"
                  label="复制博客地址"
                  icon={copiedUrl ? <Check size={13} aria-hidden="true" /> : <Copy size={13} aria-hidden="true" />}
                  onClick={onCopyUrl}
                />
              </Tooltip>
              <Tooltip content="在新标签页打开公开博客">
                <Button asChild size="sm" variant="ghost" className="h-7 px-2 text-[11.5px] text-da-ink-2">
                  <a href={publicBlogUrl} target="_blank" rel="noopener noreferrer">
                    访问博客
                    <ExternalLink size={12} aria-hidden="true" />
                  </a>
                </Button>
              </Tooltip>
            </div>
          )}
        </div>
      </div>
      <div className="flex shrink-0 flex-col items-start gap-2.5 border-0 border-t-[0.5px] border-solid border-da-hairline pt-3 @2xl:items-end @2xl:border-t-0 @2xl:pt-0">
        <div className="inline-flex items-center gap-1.5 rounded-da-ribbon border-0 bg-da-well px-3 py-1 text-[12px] text-da-ink-2">
          {loading ? (
            <Spinner />
          ) : (
            <span
              aria-hidden="true"
              className={cn(
                'size-2 rounded-full',
                !loaded ? 'bg-da-danger' : dirty ? 'bg-da-warning' : revision > 0 ? 'bg-da-success' : 'bg-da-ink-3',
              )}
            />
          )}
          <span>{statusLabel}</span>
        </div>
        <BlogSiteOverview read={readOverview} revision={overviewRevision} />
      </div>
    </header>
  );
}

export function BlogSiteStepper({
  step,
  busy,
  unknown,
  loaded,
  hasPreview,
  onMoveTo,
}: {
  step: BlogSiteStep;
  busy: boolean;
  unknown: boolean;
  loaded: boolean;
  hasPreview: boolean;
  onMoveTo: (step: BlogSiteStep) => void;
}) {
  const activeIndex = blogSiteSteps.findIndex(entry => entry.value === step);
  const stepperId = useId();
  const reduced = usePrefersReducedMotion();
  return (
    <LayoutGroup id={stepperId}>
      <nav aria-label="站点发布步骤" className="mb-5 flex flex-wrap items-center gap-2">
        {blogSiteSteps.map((item, index) => {
          const isActive = step === item.value;
          const isDone = activeIndex > index;
          return (
            <div key={item.value} className="flex items-center gap-2">
              <Button
                type="button"
                variant="ghost"
                size="sm"
                className={cn(
                  'relative h-8.5 gap-1.5 rounded-da-ribbon border-0 px-3 text-[12.5px] transition-colors duration-(--da-dur-fast) sm:gap-2 sm:px-3.5',
                  isActive
                    ? 'bg-transparent font-semibold text-da-ink hover:bg-transparent'
                    : isDone
                      ? 'bg-da-well/70 font-medium text-da-ink hover:bg-da-well'
                      : 'bg-transparent font-normal text-da-ink-3',
                )}
                aria-current={isActive ? 'step' : undefined}
                disabled={
                  busy ||
                  unknown ||
                  !loaded ||
                  (item.value === 'about' && step === 'basic') ||
                  (item.value === 'preview' && !hasPreview)
                }
                onClick={() => onMoveTo(item.value)}
              >
                {isActive && (
                  <motion.span
                    aria-hidden="true"
                    layoutId={`blog-site-stepper-pill-${stepperId}`}
                    transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
                    className="da-glass-chrome pointer-events-none absolute inset-0 z-0 rounded-full"
                  />
                )}
                <span
                  className={cn(
                    'relative z-1 inline-flex size-5 items-center justify-center rounded-full text-[11px] font-semibold',
                    isActive
                      ? 'bg-da-accent-fg text-da-on-solid'
                      : isDone
                        ? 'bg-da-well text-da-ink'
                        : 'bg-da-well text-da-ink-3',
                  )}
                  aria-hidden="true"
                >
                  {index + 1}
                </span>
                <span className="relative z-1">{item.label}</span>
              </Button>
              {index < blogSiteSteps.length - 1 && (
                <span className="hidden h-[0.5px] w-6 bg-da-hairline sm:inline-block" aria-hidden="true" />
              )}
            </div>
          );
        })}
      </nav>
    </LayoutGroup>
  );
}

export function BlogSettingsActionBar({
  tab,
  step,
  notice,
  noticeTone,
  unknown,
  hasPendingFlow,
  pendingWithdrawal,
  busy,
  busyLabel,
  dirty,
  loaded,
  revision,
  draftName,
  previewReady,
  resultButton,
  onRetryWithdraw,
  onMoveTo,
  onSaveDraft,
  onReload,
  onNext,
  onPrepare,
  onConfirm,
}: {
  tab: 'site' | 'posts' | 'tags' | 'shares';
  step: BlogSiteStep;
  notice: string;
  noticeTone: 'error' | 'success' | 'info';
  unknown: boolean;
  hasPendingFlow: boolean;
  pendingWithdrawal: BlogPostRecord | null;
  busy: boolean;
  busyLabel: string;
  dirty: boolean;
  loaded: boolean;
  revision: number;
  draftName: string;
  previewReady: boolean;
  resultButton: RefObject<HTMLButtonElement | null>;
  onRetryWithdraw: (post: BlogPostRecord) => void;
  onMoveTo: (step: BlogSiteStep) => void;
  onSaveDraft: () => void;
  onReload: () => void;
  onNext: () => void;
  onPrepare: () => void;
  onConfirm: () => void;
}) {
  const hasSiteBar = tab === 'site';
  const hasWithdrawRetry = Boolean(unknown && pendingWithdrawal);
  const hasBackgroundBusy = Boolean(busy && tab !== 'site');
  if (!notice && !hasWithdrawRetry && !hasSiteBar && !hasBackgroundBusy) {
    return null;
  }

  const siteStatusText = dirty
    ? '有未保存的修改'
    : step === 'preview'
      ? '核对预览后确认发布，公开站点才会更新'
      : revision > 0
        ? '资料已保存为草稿，博客尚未更新'
        : '填写资料后可保存草稿';

  return (
    <div
      className="mx-auto w-full max-w-[980px] min-w-0 shrink-0 border-t-[0.5px] border-da-hairline/70 px-6 pt-2.5 pb-4 max-sm:px-4 max-sm:pb-3"
      data-blog-settings-actions
    >
      <div className="da-glass-chrome min-w-0 rounded-da-panel px-4 py-2.5 sm:px-5">
        {notice && (
          <div
            className={cn(hasWithdrawRetry || hasSiteBar || hasBackgroundBusy ? 'mb-2.5' : '')}
            data-blog-settings-notice
          >
            <InlineNotice tone={noticeTone}>
              <span>{notice}</span>
              {unknown && <p className="mt-1 mb-0">操作结果尚未确认，请沿用原请求重试。</p>}
            </InlineNotice>
          </div>
        )}
        {hasWithdrawRetry && pendingWithdrawal && (
          <div className="flex flex-wrap items-center justify-between gap-3">
            <span className="min-w-0 flex-1 text-xs break-words text-da-fg-muted [overflow-wrap:anywhere]">
              确认「{pendingWithdrawal.metadata.title}」的撤回结果
            </span>
            <Button
              aria-label={busy ? '正在确认撤回…' : undefined}
              variant="primary"
              aria-busy={busy}
              disabled={busy}
              onClick={() => onRetryWithdraw(pendingWithdrawal)}
            >
              重试撤回
            </Button>
          </div>
        )}
        {hasSiteBar && (
          <div className="flex items-center justify-between gap-2 sm:gap-3">
            {step === 'complete' ? (
              <>
                <span className="min-w-0 truncate text-xs text-da-fg-muted">站点公开版本已确认</span>
                <Button
                  key="complete-continue"
                  ref={resultButton}
                  className="shrink-0"
                  onClick={() => onMoveTo('basic')}
                >
                  继续编辑
                </Button>
              </>
            ) : unknown && hasPendingFlow ? (
              <>
                <span className="min-w-0 truncate text-xs text-da-fg-muted">请先确认站点发布结果</span>
                <Button
                  aria-label={busy ? '正在确认站点发布…' : undefined}
                  variant="primary"
                  className="shrink-0"
                  aria-busy={busy}
                  disabled={busy}
                  onClick={onConfirm}
                >
                  重试并确认站点发布结果
                </Button>
              </>
            ) : (
              <>
                <div className={cn('min-w-0 items-center gap-1.5', dirty ? 'flex' : 'hidden sm:flex')}>
                  {dirty && <span aria-hidden="true" className="size-1.5 shrink-0 rounded-full bg-da-warning" />}
                  <p
                    className={cn(
                      'm-0 min-w-0 truncate text-xs leading-5',
                      dirty ? 'font-medium text-da-warning' : 'text-da-fg-muted',
                    )}
                  >
                    {siteStatusText}
                  </p>
                </div>
                <div className="ml-auto flex shrink-0 items-center gap-1.5 sm:gap-2">
                  {step === 'about' && (
                    <Button variant="ghost" disabled={busy} onClick={() => onMoveTo('basic')}>
                      上一步
                    </Button>
                  )}
                  {step === 'preview' && (
                    <Button variant="ghost" disabled={busy || unknown} onClick={() => onMoveTo('about')}>
                      返回修改
                    </Button>
                  )}
                  {step !== 'preview' && (
                    <Button
                      busy={busy && busyLabel === '正在保存草稿…'}
                      aria-label={busy && busyLabel === '正在保存草稿…' ? busyLabel : undefined}
                      disabled={!loaded || busy || unknown || !dirty || !draftName.trim()}
                      onClick={onSaveDraft}
                    >
                      保存草稿
                    </Button>
                  )}
                  {step !== 'preview' && (
                    <Button
                      variant="ghost"
                      aria-label="重新读取"
                      className="max-sm:px-2"
                      disabled={busy || unknown}
                      onClick={onReload}
                    >
                      <RefreshCw size={15} aria-hidden="true" />
                      <span className="hidden sm:inline">重新读取</span>
                    </Button>
                  )}
                  {step === 'basic' ? (
                    <Button
                      variant="primary"
                      className="shrink-0"
                      disabled={!loaded || busy || unknown}
                      onClick={onNext}
                    >
                      下一步
                    </Button>
                  ) : step === 'about' ? (
                    <Button
                      aria-label={busy && busyLabel === '正在保存草稿并生成预览…' ? busyLabel : undefined}
                      variant="primary"
                      className="shrink-0"
                      busy={busy && busyLabel === '正在保存草稿并生成预览…'}
                      disabled={!loaded || busy || unknown}
                      onClick={onPrepare}
                    >
                      保存草稿并预览
                    </Button>
                  ) : (
                    <Button
                      aria-label={busy ? '正在确认站点发布…' : undefined}
                      variant="primary"
                      className="shrink-0"
                      aria-busy={busy}
                      disabled={busy || !previewReady || unknown}
                      onClick={onConfirm}
                    >
                      确认发布站点资料
                    </Button>
                  )}
                </div>
              </>
            )}
          </div>
        )}
        {hasBackgroundBusy && (
          <p role="status" className="m-0 text-xs text-da-fg-muted">
            {busyLabel}
          </p>
        )}
      </div>
    </div>
  );
}

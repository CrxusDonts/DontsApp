import type { BackendComponents } from '@dontsapp/api-client';
import { Badge } from '@dontsapp/ui/kit/badge';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Dialog, DialogContent, DialogTitle } from '@dontsapp/ui/kit/dialog';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { FilePenLine, FileText, MoreHorizontal } from 'lucide-react';
import type { ReactNode, RefObject } from 'react';
import { createPortal } from 'react-dom';
import type { useReviewHost } from '../approval/review-host';
import { Checkpoint } from '../designme/checkpoint';
import { AgentInternalLink } from '../navigation';
import { articleReceipt } from './document-receipt';
import type { ProposalDiffStats } from './proposal-diff';
import { DiffStatPills } from './proposal-diff-view';

type Proposal = BackendComponents['schemas']['AgentProposal'];
type ProposalDetail = BackendComponents['schemas']['AgentProposalDetail'];

export function ProposalReviewPortal({
  open,
  reviewHost,
  review,
  onClose,
}: {
  open: boolean;
  reviewHost: ReturnType<typeof useReviewHost>;
  review: ReactNode;
  onClose: () => void;
}) {
  return (
    <>
      {open && reviewHost?.target && createPortal(review, reviewHost.target)}
      {!reviewHost && (
        <Dialog
          open={open}
          onOpenChange={value => {
            if (!value) onClose();
          }}
        >
          <DialogContent size="xl" aria-describedby={undefined} className="designme-agent p-0">
            <DialogTitle className="sr-only">审阅文章</DialogTitle>
            {review}
          </DialogContent>
        </Dialog>
      )}
    </>
  );
}

export function ProposalCheckpointGroupRow({
  proposalId,
  current,
  detail,
  error,
  label,
  status,
  open,
  shouldFetchDetail,
  checkpointTitle,
  isOlderSameDocRevision,
  formattedCheckpointTime,
  restoring,
  restored,
  restoreError,
  reviewTrigger,
  onInspectClick,
  onRestoreCheckpoint,
}: {
  proposalId: string;
  current: Proposal;
  detail: ProposalDetail | null;
  error: string | null;
  label: string;
  status: Proposal['status'];
  open: boolean;
  shouldFetchDetail: boolean;
  checkpointTitle: string;
  isOlderSameDocRevision: boolean;
  formattedCheckpointTime: string | undefined;
  restoring: boolean;
  restored: boolean;
  restoreError: string | null;
  reviewTrigger: RefObject<HTMLButtonElement | null>;
  onInspectClick: () => void;
  onRestoreCheckpoint: () => void;
}) {
  const rowTitleTooltip =
    current.summary && current.summary !== checkpointTitle
      ? `《${checkpointTitle}》· ${current.summary}`
      : `《${checkpointTitle}》`;

  return (
    <section
      data-proposal-id={proposalId}
      data-location-ready={!shouldFetchDetail || detail !== null || error !== null}
      tabIndex={-1}
      aria-label={label}
      role="region"
      data-state={status}
      data-reviewing={open ? 'true' : undefined}
      onBlur={event => {
        delete event.currentTarget.dataset.locationFocus;
      }}
      className={cn(
        'min-w-0 max-w-full outline-none transition-colors focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-da-ring data-[location-focus=true]:focus:ring-2 data-[location-focus=true]:focus:ring-inset data-[location-focus=true]:focus:ring-da-accent',
        open && 'bg-da-accent-soft/35',
      )}
    >
      <Checkpoint
        variant="revision"
        label={`《${checkpointTitle}》`}
        title={rowTitleTooltip}
        earlier={isOlderSameDocRevision}
        time={formattedCheckpointTime}
        inspectRef={reviewTrigger}
        onInspect={onInspectClick}
        onRestore={onRestoreCheckpoint}
        restoring={restoring}
        restored={restored}
        error={restoreError}
      />
    </section>
  );
}

export function ProposalInlineDocumentCard({
  proposalId,
  current,
  detail,
  error,
  label,
  status,
  busy,
  open,
  shouldFetchDetail,
  isAutoAppliedCheckpoint,
  checkpointTitle,
  formattedCheckpointTime,
  restoring,
  restored,
  restoreError,
  inlineDiffStats,
  requiresSplitVerification,
  workflow,
  reviewHost,
  reviewTrigger,
  reviewFromMenu,
  onInspectClick,
  onRestoreCheckpoint,
  onOpenLocalReview,
  onConfirm,
}: {
  proposalId: string;
  current: Proposal;
  detail: ProposalDetail | null;
  error: string | null;
  label: string;
  status: Proposal['status'];
  busy: boolean;
  open: boolean;
  shouldFetchDetail: boolean;
  isAutoAppliedCheckpoint: boolean;
  checkpointTitle: string;
  formattedCheckpointTime: string | undefined;
  restoring: boolean;
  restored: boolean;
  restoreError: string | null;
  inlineDiffStats: ProposalDiffStats | null;
  requiresSplitVerification: boolean;
  workflow?: BackendComponents['schemas']['AgentTask']['workflow'];
  reviewHost: ReturnType<typeof useReviewHost>;
  reviewTrigger: RefObject<HTMLButtonElement | null>;
  reviewFromMenu: RefObject<boolean>;
  onInspectClick: () => void;
  onRestoreCheckpoint: () => void;
  onOpenLocalReview: () => void;
  onConfirm: () => void;
}) {
  if (isAutoAppliedCheckpoint) {
    return (
      <section
        data-proposal-id={proposalId}
        data-location-ready={!shouldFetchDetail || detail !== null || error !== null}
        tabIndex={-1}
        aria-label={label}
        role="region"
        data-state={status}
        data-reviewing={open ? 'true' : undefined}
        className="designme-agent w-full min-w-0 max-w-[580px] outline-none focus-visible:ring-2 focus-visible:ring-ring"
      >
        <Checkpoint
          variant="single"
          inspectRef={reviewTrigger}
          label={`已自动编辑《${checkpointTitle}》`}
          time={formattedCheckpointTime}
          restoring={restoring}
          restored={restored}
          error={restoreError}
          onInspect={onInspectClick}
          onRestore={onRestoreCheckpoint}
        />
      </section>
    );
  }

  return (
    <section
      data-proposal-id={proposalId}
      data-location-ready={detail !== null || error !== null}
      tabIndex={-1}
      aria-label={label}
      role="region"
      data-state={status}
      data-reviewing={open ? 'true' : undefined}
      onBlur={event => {
        delete event.currentTarget.dataset.locationFocus;
      }}
      className={cn(
        'dm-panel w-full min-w-0 max-w-[580px] overflow-hidden text-sm text-da-ink outline-none transition-shadow duration-(--da-dur-fast) focus-visible:ring-2 focus-visible:ring-da-ring data-[location-focus=true]:focus:ring-2',
        'rounded-da-tile',
        open && 'ring-1 ring-da-accent-fg/40',
      )}
    >
      {articleReceipt(current) && current.receipt ? (
        <div className="flex items-center gap-2 px-4 py-3.5">
          <AgentInternalLink
            href={`/documents/${encodeURIComponent(current.receipt.targetId)}`}
            aria-label={detail?.afterTitle || current.summary}
            className="group flex min-w-0 flex-1 items-center gap-3 rounded-da-tile text-da-ink no-underline outline-none focus-visible:ring-2 focus-visible:ring-da-ring"
          >
            <FileText aria-hidden className="size-[18px] shrink-0 text-da-ink-2" />
            <div className="min-w-0">
              <h3 className="m-0 truncate text-sm font-semibold group-hover:text-da-accent-fg">
                {detail?.afterTitle || current.summary}
              </h3>
              <p className="m-0 mt-0.5 text-xs text-da-ink-2">
                {current.kind === 'document_create' ? '已创建文章' : '已保存修改'}
              </p>
            </div>
          </AgentInternalLink>
          {current.autoApproved ? (
            <Badge tone="warning" className="h-5 shrink-0 rounded-da-ribbon border-0 px-2 text-[11px] text-da-warning">
              Bypass
            </Badge>
          ) : null}
          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <IconButton ref={reviewTrigger} label="文章操作" icon={<MoreHorizontal aria-hidden />} />
            </DropdownMenuTrigger>
            <DropdownMenuContent
              align="end"
              onCloseAutoFocus={event => {
                if (!reviewFromMenu.current) return;
                reviewFromMenu.current = false;
                event.preventDefault();
                reviewTrigger.current?.focus({ preventScroll: true });
                if (reviewHost) reviewHost.open(proposalId);
                else onOpenLocalReview();
              }}
            >
              <DropdownMenuItem
                onSelect={() => {
                  reviewFromMenu.current = true;
                }}
              >
                查看本次变更
              </DropdownMenuItem>
            </DropdownMenuContent>
          </DropdownMenu>
        </div>
      ) : (
        <div>
          <header className="flex flex-wrap items-center gap-2 border-b-[0.5px] border-da-hairline px-4 py-3 text-[13px]">
            <FilePenLine aria-hidden className="size-4 shrink-0 text-da-accent-fg" />
            <h3 className="m-0 min-w-0 flex-[1_1_9rem] break-words text-[14px] font-semibold text-da-ink">
              {detail
                ? `${current.kind === 'document_create' ? '新建' : '修改'}《${current.kind === 'document_create' ? detail.afterTitle : detail.beforeTitle}》`
                : current.summary}
            </h3>
            <div className="flex items-center gap-2">
              <DiffStatPills stats={inlineDiffStats} />
              {status === 'pending' && (
                <span className="rounded-da-ribbon bg-da-warning-tint px-2 py-0.5 text-[11px] font-medium text-da-warning">
                  待确认
                </span>
              )}
            </div>
          </header>
          <div className="space-y-2.5 px-4 py-3 text-[13px]">
            <div className="flex flex-wrap items-baseline justify-between gap-2">
              <p className="m-0 min-w-0 flex-1 text-da-ink-2">{current.summary}</p>
              {current.kind === 'document_edit' && (
                <span className="da-tabular shrink-0 text-[11px] text-da-ink-3">基于第 {current.baseRevision} 版</span>
              )}
            </div>
            {status === 'conflicted' && (
              <p role="alert" className="m-0 text-xs text-da-warning">
                文章已更新，此次修改尚未保存。
              </p>
            )}
            {status === 'unknown' && (
              <p role="status" className="m-0 text-xs text-da-danger">
                结果尚未确认，原操作已保留。
              </p>
            )}
            {status !== 'pending' && status !== 'unknown' && status !== 'conflicted' && (
              <p role="status" className="m-0 text-xs text-da-fg-muted">
                {status === 'executing' && <Spinner className="me-1.5 align-middle" />}
                {status === 'expired'
                  ? '提案已过期'
                  : status === 'cancelled'
                    ? '提案已取消'
                    : status === 'rejected'
                      ? '提案已拒绝'
                      : '正在处理'}
              </p>
            )}
            <div className="flex flex-wrap items-center gap-2 pt-0.5">
              <Button
                ref={reviewTrigger}
                size="sm"
                variant={
                  open ? 'secondary' : status === 'pending' && requiresSplitVerification ? 'primary' : 'secondary'
                }
                aria-pressed={open}
                className={cn(
                  open &&
                    'border-[0.5px] border-da-accent-fg/35 bg-da-accent-soft text-da-accent-fg hover:bg-da-accent-soft',
                )}
                onClick={event => (reviewHost ? reviewHost.open(proposalId, event.currentTarget) : onOpenLocalReview())}
              >
                {open ? (
                  <>
                    <span
                      aria-hidden
                      className="inline-block size-1.5 rounded-full bg-da-accent-fg motion-safe:animate-pulse"
                    />
                    正在审阅
                  </>
                ) : status === 'pending' ? (
                  workflow?.type === 'replace_article_diagram' ? (
                    '审阅图表'
                  ) : current.kind === 'document_create' ? (
                    '预览文章'
                  ) : (
                    '查看差异'
                  )
                ) : (
                  '查看原提案'
                )}
              </Button>
              {status === 'pending' && !open && !requiresSplitVerification && (
                <Button size="sm" variant="primary" disabled={busy} onClick={onConfirm}>
                  确认保存
                </Button>
              )}
            </div>
          </div>
        </div>
      )}
      {error && !open && (
        <p role="alert" className="m-0 px-3.5 pb-3 text-xs text-da-danger">
          {error}
        </p>
      )}
    </section>
  );
}

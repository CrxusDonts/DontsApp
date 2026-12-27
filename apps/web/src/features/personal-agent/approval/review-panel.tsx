import type { BackendComponents } from '@dontsapp/api-client';
import { parseDiagramAttributes } from '@dontsapp/editor';
import { Badge } from '@dontsapp/ui/kit/badge';
import { Button } from '@dontsapp/ui/kit/button';
import { Skeleton } from '@dontsapp/ui/kit/skeleton';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@dontsapp/ui/kit/tabs';
import { ExternalLink } from 'lucide-react';
import { useEffect, useMemo, useState } from 'react';
import { assetAccess } from '../../assets/asset-access';
import { AgentInternalLink } from '../navigation';
import { ArtifactReports } from '../proposals/artifact-reports';
import { NativeProposalContent, parseNativeProposal } from '../proposals/native-proposal-content';
import { buildProposalArticleDiff } from '../proposals/proposal-diff';
import { DiffStatPills, ProposalDiffView } from '../proposals/proposal-diff-view';

type Detail = BackendComponents['schemas']['AgentProposalDetail'];
type Proposal = Detail['proposal'];

function attachmentIds(value: unknown): string[] {
  const ids = new Set<string>();
  function visit(node: unknown) {
    if (Array.isArray(node)) {
      node.forEach(visit);
      return;
    }
    if (!node || typeof node !== 'object') return;
    for (const [key, item] of Object.entries(node)) {
      if ((key === 'assetId' || key.endsWith('AssetId')) && typeof item === 'string' && item) ids.add(item);
      else visit(item);
    }
  }
  visit(value);
  return [...ids];
}

function diagramPreviewIds(value: unknown): string[] {
  if (!value || typeof value !== 'object') return [];
  const node = value as { type?: unknown; attrs?: unknown; content?: unknown };
  const ids: string[] = [];
  if (node.type === 'diagram') {
    try {
      const { previewAssetId } = parseDiagramAttributes(node.attrs);
      if (previewAssetId) ids.push(previewAssetId);
    } catch {
      // Invalid native content is handled by the normal preview guard.
    }
  }
  if (Array.isArray(node.content)) node.content.forEach(child => ids.push(...diagramPreviewIds(child)));
  return ids;
}

function humanReceiptSummary(proposal: Proposal): string {
  const receipt = proposal.receipt;
  if (!receipt) return '已应用修改';
  if (receipt.action === 'mcp_action') return '已收到外部服务回执';
  const prefix =
    receipt.action === 'document_create' || proposal.kind === 'document_create' ? '已新建文章' : '已写入文章';
  return receipt.revision > 0 ? `${prefix} · 第 ${receipt.revision} 版` : prefix;
}

export function ReviewPanel({
  proposal,
  detail,
  status,
  busy,
  onConfirm,
  onReject,
  onAdjust,
  onVerify,
  onClose,
  error,
  onReload,
  diagramBlockId,
  embeddedInWorkspace = false,
}: {
  proposal: Proposal;
  detail: Detail | null;
  status: Proposal['status'];
  busy: boolean;
  onConfirm: () => void;
  onReject: () => void;
  onAdjust?: (() => void) | undefined;
  onVerify: () => void;
  onClose: () => void;
  error: string | null;
  onReload: () => void;
  diagramBlockId?: string | undefined;
  embeddedInWorkspace?: boolean | undefined;
}) {
  const [selectedMode, setMode] = useState<'preview' | 'diff'>();
  const [artifactReady, setArtifactReady] = useState(false);
  const [previewReady, setPreviewReady] = useState(false);
  const [attachmentCheck, setAttachmentCheck] = useState<{ key: string; status: 'loading' | 'ready' | 'error' }>({
    key: '',
    status: 'loading',
  });
  const [attachmentAttempt, setAttachmentAttempt] = useState(0);
  const native = useMemo(
    () => parseNativeProposal(detail?.afterContent, diagramBlockId),
    [detail?.afterContent, diagramBlockId],
  );
  const beforeDiagram = useMemo(
    () => (diagramBlockId ? parseNativeProposal(detail?.beforeContent, diagramBlockId) : null),
    [detail?.beforeContent, diagramBlockId],
  );
  const attachments = useMemo(
    () => attachmentIds(diagramBlockId ? (native.status === 'valid' ? native.document : null) : detail?.afterContent),
    [detail?.afterContent, diagramBlockId, native],
  );
  const attachmentsKey = JSON.stringify(attachments);
  const attachmentState = attachmentCheck.key === attachmentsKey ? attachmentCheck.status : 'loading';

  useEffect(() => {
    const controller = new AbortController();
    if (!attachments.length) {
      setAttachmentCheck({ key: attachmentsKey, status: 'ready' });
      return () => controller.abort();
    }
    setAttachmentCheck({ key: attachmentsKey, status: 'loading' });
    void Promise.all(attachments.map(id => assetAccess.probe(id, controller.signal))).then(
      () => {
        if (!controller.signal.aborted) setAttachmentCheck({ key: attachmentsKey, status: 'ready' });
      },
      () => {
        if (!controller.signal.aborted) setAttachmentCheck({ key: attachmentsKey, status: 'error' });
      },
    );
    return () => controller.abort();
  }, [attachments, attachmentsKey, attachmentAttempt]);

  const create = proposal.kind === 'document_create';
  const diffStats = useMemo(
    () => (diagramBlockId ? null : buildProposalArticleDiff(detail, create)),
    [detail, create, diagramBlockId],
  );
  const title = detail
    ? `${create ? '新建' : '修改'}《${create ? detail.afterTitle : detail.beforeTitle}》`
    : proposal.summary;

  const hasArtifacts = Boolean(detail?.artifacts?.length);
  const showChanges =
    status === 'pending' &&
    !create &&
    !hasArtifacts &&
    native.status !== 'invalid' &&
    diffStats &&
    (diffStats.added > 0 || diffStats.removed > 0);
  const mode = selectedMode ?? (showChanges ? 'diff' : 'preview');
  const waitingPreview = native.status === 'valid' && !previewReady;
  const hasBlockingError =
    attachmentState === 'error' || native.status === 'invalid' || (!!diagramBlockId && native.status !== 'valid');
  const confirmBusy =
    busy ||
    (!hasBlockingError && (attachmentState === 'loading' || waitingPreview || (hasArtifacts && !artifactReady)));
  const confirmDisabled = confirmBusy || hasBlockingError || attachmentState !== 'ready';
  const confirmLabel = busy
    ? '保存中…'
    : !hasBlockingError && attachmentState === 'loading'
      ? '校验附件…'
      : !hasBlockingError && waitingPreview
        ? '准备预览…'
        : !hasBlockingError && hasArtifacts && !artifactReady
          ? '校验作品…'
          : '确认保存';
  const receiptTargetId = proposal.receipt?.targetId;

  const previewLabel = create || mode === 'preview' ? '审阅内容' : undefined;
  const previewNode = detail && (
    <div
      role={previewLabel ? 'region' : undefined}
      aria-label={previewLabel}
      className="dm-inset min-w-0 rounded-da-hero-panel p-5"
    >
      <h3 className="m-0 mb-3 text-lg font-semibold text-da-ink">{detail.afterTitle}</h3>
      {native.status === 'valid' ? (
        <NativeProposalContent content={native.document} label="候选正文预览" onAvailabilityChange={setPreviewReady} />
      ) : native.status === 'invalid' ? (
        <p role="alert" className="text-da-danger">
          完整正文无法显示，请重新生成提案后再确认。
        </p>
      ) : (
        <pre className="whitespace-pre-wrap break-words font-da-ui text-sm leading-7">{detail.afterMarkdown}</pre>
      )}
    </div>
  );

  return (
    <section aria-label="审阅文章" className="flex min-h-0 min-w-0 flex-1 flex-col bg-transparent text-da-ink">
      {!embeddedInWorkspace && (
        <header className="flex shrink-0 items-center gap-2.5 border-b-[0.5px] border-da-hairline bg-transparent px-4 py-2.5">
          <h2 className="m-0 min-w-0 flex-1 truncate text-[14px] font-semibold">{title}</h2>
          <DiffStatPills stats={diffStats} />
          <Button variant="ghost" size="sm" onClick={onClose}>
            返回对话
          </Button>
        </header>
      )}
      <div className="min-h-0 flex-1 overflow-y-auto px-4 py-4">
        {status === 'conflicted' && (
          <p role="alert" className="text-da-warning">
            文章已更新，此次修改尚未保存。{' '}
            <AgentInternalLink className="text-da-accent-fg underline" href={`/documents/${proposal.targetId}`}>
              查看当前文章
            </AgentInternalLink>
          </p>
        )}
        {status === 'executing' && (
          <p role="status" className="flex items-center gap-2 text-da-fg-muted">
            <Spinner />
            正在处理…
          </p>
        )}
        {status === 'unknown' && (
          <p role="alert" className="text-da-danger">
            结果尚未确认，原操作已保留。
          </p>
        )}
        {detail ? (
          <>
            {create ? (
              previewNode
            ) : (
              <Tabs value={mode} onValueChange={value => setMode(value as 'preview' | 'diff')}>
                <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
                  <TabsList aria-label="审阅视图">
                    <TabsTrigger value="preview">{diagramBlockId ? '修改后' : '正文预览'}</TabsTrigger>
                    <TabsTrigger value="diff">{diagramBlockId ? '原图' : '查看差异'}</TabsTrigger>
                  </TabsList>
                  {embeddedInWorkspace && <DiffStatPills stats={diffStats} />}
                </div>
                <TabsContent
                  value="preview"
                  forceMount
                  hidden={mode !== 'preview'}
                  aria-hidden={mode !== 'preview' || undefined}
                  className="data-[state=inactive]:hidden"
                >
                  {previewNode}
                </TabsContent>
                <TabsContent value="diff">
                  <div role="region" aria-label="审阅内容" className="min-w-0">
                    {diagramBlockId ? (
                      beforeDiagram?.status === 'valid' ? (
                        <NativeProposalContent content={beforeDiagram.document} label="原图预览" />
                      ) : (
                        <p role="alert">原图暂时无法读取。</p>
                      )
                    ) : (
                      <ProposalDiffView
                        before={`# ${detail.beforeTitle}\n\n${detail.beforeMarkdown}`}
                        after={`# ${detail.afterTitle}\n\n${detail.afterMarkdown}`}
                      />
                    )}
                  </div>
                </TabsContent>
              </Tabs>
            )}
            {attachmentState === 'error' && (
              <div role="alert" className="mt-3 text-da-danger">
                附件无法读取，请重试。{' '}
                <Button size="sm" variant="ghost" onClick={() => setAttachmentAttempt(value => value + 1)}>
                  重新加载附件
                </Button>
              </div>
            )}
            {attachmentState === 'loading' && attachments.length > 0 && (
              <p role="status" className="mt-3 flex items-center gap-1.5 text-xs text-da-fg-muted">
                <Spinner />
                正在并发校验附件…
              </p>
            )}
            {!!detail.warnings.length && (
              <p role="alert" className="mt-3 text-da-warning">
                {detail.warnings.map(item => item.desc).join('；')}
              </p>
            )}
            {!!detail.artifacts?.length && (
              <div className="mt-4">
                <ArtifactReports
                  reports={detail.artifacts}
                  previewInBody={native.status === 'valid'}
                  onAvailabilityChange={setArtifactReady}
                  compact
                  proposalStatus={status}
                  bodyAssetIds={native.status === 'valid' ? diagramPreviewIds(native.document) : []}
                />
              </div>
            )}
          </>
        ) : error ? (
          <div role="alert" className="space-y-2 py-4">
            <p className="m-0 text-sm text-da-danger">{error}</p>
            <Button size="sm" variant="primary" disabled={busy} onClick={onReload}>
              重新读取
            </Button>
          </div>
        ) : (
          <div role="status" aria-label="正在读取完整提案" className="space-y-2.5 py-2">
            <Skeleton className="h-5 w-1/3 rounded-full bg-da-well" />
            <Skeleton className="h-3.5 w-full rounded-full bg-da-well" />
            <Skeleton className="h-3.5 w-5/6 rounded-full bg-da-well" />
            <Skeleton className="h-28 w-full rounded-da-tile bg-da-well" />
            <span className="sr-only">正在读取完整提案…</span>
          </div>
        )}
      </div>
      {error && detail && (
        <p role="alert" className="m-0 px-4 pt-3 text-sm text-da-danger">
          {error}
        </p>
      )}
      {status === 'applied' ? (
        <footer className="flex shrink-0 flex-wrap items-center justify-between gap-2 border-t-[0.5px] border-da-hairline bg-transparent px-4 py-2.5">
          <div className="flex min-w-0 items-center gap-2 text-xs text-da-ink-2">
            <Badge tone="success" className="h-6 shrink-0 rounded-da-ribbon border-0 px-2 text-xs">
              已应用
            </Badge>
            <span className="truncate">{humanReceiptSummary(proposal)}</span>
          </div>
          {receiptTargetId && (
            <AgentInternalLink
              href={`/documents/${encodeURIComponent(receiptTargetId)}`}
              className="dm-chip inline-flex h-8 items-center gap-1.5 rounded-da-ribbon px-3 text-xs font-medium text-da-ink no-underline transition-colors hover:bg-da-well/70"
            >
              <ExternalLink aria-hidden className="size-3.5" />
              打开文章
            </AgentInternalLink>
          )}
        </footer>
      ) : (
        <footer className="flex shrink-0 flex-wrap items-center justify-between gap-2 border-t-[0.5px] border-da-hairline bg-transparent px-4 py-2.5">
          <div className="flex flex-wrap items-center gap-1.5">
            {onAdjust && (status === 'pending' || status === 'conflicted') && (
              <Button
                variant="ghost"
                size="sm"
                className="text-da-fg-muted hover:text-da-fg"
                disabled={busy}
                onClick={onAdjust}
              >
                {status === 'conflicted' ? '起草重试请求' : '让助手调整…'}
              </Button>
            )}
            {status === 'pending' && detail && (
              <Button
                variant="ghost"
                size="sm"
                className="text-da-fg-muted hover:text-da-danger"
                disabled={busy}
                onClick={onReject}
              >
                放弃提案
              </Button>
            )}
          </div>
          <div className="flex items-center gap-2">
            {status === 'pending' && detail && (
              <Button
                aria-busy={confirmBusy || undefined}
                aria-label={confirmLabel}
                data-variant="primary"
                size="sm"
                variant="primary"
                disabled={confirmDisabled}
                onClick={onConfirm}
              >
                {confirmBusy && <Spinner aria-hidden className="size-3.5" />}
                {confirmLabel}
              </Button>
            )}
            {status === 'unknown' && (
              <Button size="sm" variant="primary" disabled={busy} onClick={onVerify}>
                核实结果
              </Button>
            )}
          </div>
        </footer>
      )}
    </section>
  );
}

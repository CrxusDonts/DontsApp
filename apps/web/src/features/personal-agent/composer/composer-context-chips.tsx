import type { BackendComponents } from '@dontsapp/api-client';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { FileName } from '@dontsapp/ui/kit/file-name';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { FileText, Inbox, Layers, Pencil, RotateCcw, Sparkles, TextQuote, X } from 'lucide-react';
import { LayoutGroup, motion } from 'motion/react';
import { useId } from 'react';
import type { AssetUploadSnapshot } from '../../assets/asset-upload-controller';
import type { AgentDocumentWorkflow } from '../conversation/agent-selection';
import { AgentInternalLink } from '../navigation';
import type {
  AgentDraft,
  DocumentDraftSelection,
  OutputContext,
  ReplaceTaskTarget,
  TargetRefMeta,
} from './agent-draft-storage';
import type { Attachment } from './attachment-picker';
import { ComposerFileChips } from './file-upload-bar';

function ComposerAttachmentChip({
  item,
  kind,
  frozenInput,
  onRemove,
}: {
  item: Attachment;
  kind: 'page' | 'capture';
  frozenInput: boolean;
  onRemove: (item: Attachment, kind: 'page' | 'capture') => void;
}) {
  const reduced = usePrefersReducedMotion();
  const Icon = kind === 'page' ? FileText : Inbox;
  return (
    <motion.span
      layout={reduced ? false : 'position'}
      initial={reduced ? false : { opacity: 0, scale: 0.94 }}
      animate={{ opacity: 1, scale: 1 }}
      transition={reduced ? { duration: 0 } : DA_SPRINGS.fluid}
      className="inline-flex h-7 pointer-coarse:h-11 max-w-full items-center gap-1.5 rounded-da-control bg-da-well pl-2.5 pr-1 text-xs text-da-ink"
    >
      <Icon aria-hidden className="size-3.5 shrink-0 text-da-ink-2" />
      <AgentInternalLink
        className="max-w-44 pointer-coarse:leading-[44px] pointer-coarse:min-h-11 pointer-coarse:min-w-11 truncate text-da-ink no-underline hover:underline"
        href={`/${kind === 'page' ? 'documents' : 'captures'}/${encodeURIComponent(item.id)}`}
        aria-label={`查看当前${kind === 'page' ? '文章' : '收集项'} ${item.title}`}
      >
        {item.title}
      </AgentInternalLink>
      <Tooltip content="移除附件">
        <IconButton
          size="sm"
          variant="ghost"
          label={`${kind === 'page' ? '移除上下文' : '移除卡片'} ${item.title}`}
          icon={<X aria-hidden />}
          className="size-5 text-da-ink-2 hover:text-da-ink [&_svg]:size-3"
          disabled={frozenInput}
          onClick={() => onRemove(item, kind)}
        />
      </Tooltip>
    </motion.span>
  );
}

export function ComposerContextArea({
  replaceTask,
  onCancelReplaceTask,
  workflow,
  currentDocument,
  currentCapture,
  contexts,
  captures,
  inputAssets,
  pendingUploads,
  selectedSkills,
  outputContext,
  documentDraft,
  targetRef,
  targetRefMeta,
  isRework,
  selection,
  frozenInput,
  full,
  canSelectArticleTarget,
  onQuickAttach,
  onClearWorkflow,
  onClearOutputContext,
  onOpenArticleTargetPicker,
  onClearDocumentDraft,
  onToggleRework,
  onClearTargetRef,
  onRemoveAttachment,
  onClearSelection,
  onRemoveSkill,
  onRemoveUploadedFile,
  onRetryPendingUpload,
  onRemovePendingUpload,
}: {
  replaceTask?: ReplaceTaskTarget | undefined;
  onCancelReplaceTask?: (() => void) | undefined;
  workflow?: AgentDocumentWorkflow | undefined;
  currentDocument?: (Attachment & { revision: number }) | undefined;
  currentCapture?: (Attachment & { revision: number }) | undefined;
  contexts: readonly Attachment[];
  captures: readonly Attachment[];
  inputAssets: NonNullable<AgentDraft['inputAssets']>;
  pendingUploads: readonly AssetUploadSnapshot[];
  selectedSkills: NonNullable<AgentDraft['selectedSkills']>;
  outputContext?: OutputContext | undefined;
  documentDraft?: DocumentDraftSelection | undefined;
  targetRef?: BackendComponents['schemas']['AgentWorkRef'] | undefined;
  targetRefMeta?: TargetRefMeta | undefined;
  isRework: boolean;
  selection?: AgentDraft['selection'] | undefined;
  frozenInput: boolean;
  full: boolean;
  canSelectArticleTarget: boolean;
  onQuickAttach: (kind: 'page' | 'capture', item: Attachment) => void;
  onClearWorkflow: () => void;
  onClearOutputContext: () => void;
  onOpenArticleTargetPicker: (source: OutputContext) => void;
  onClearDocumentDraft: () => void;
  onToggleRework: () => void;
  onClearTargetRef: () => void;
  onRemoveAttachment: (item: Attachment, kind: 'page' | 'capture') => void;
  onClearSelection: () => void;
  onRemoveSkill: (id: string) => void;
  onRemoveUploadedFile: (assetId: string) => void;
  onRetryPendingUpload: (uploadId: string) => void;
  onRemovePendingUpload: (uploadId: string) => void;
}) {
  const chipGroupId = useId();
  const hasQuickAttach =
    !workflow &&
    ((currentDocument && !contexts.some(item => item.id === currentDocument.id)) ||
      (currentCapture && !captures.some(item => item.id === currentCapture.id)));
  const hasAttachedContext =
    !!targetRef ||
    !!outputContext ||
    contexts.length > 0 ||
    captures.length > 0 ||
    inputAssets.length > 0 ||
    pendingUploads.length > 0 ||
    selectedSkills.length > 0 ||
    !!selection;

  return (
    <TooltipProvider delayDuration={150} skipDelayDuration={300}>
      {replaceTask && (
        <div
          data-slot="composer-replace-task-banner"
          role="status"
          className="mx-1 mt-0.5 mb-1 flex flex-col gap-1 rounded-da-ribbon bg-da-well/70 px-2.5 py-1.5 text-xs text-da-ink-2"
        >
          <div className="flex items-center justify-between gap-2">
            <span className="inline-flex min-w-0 items-center gap-1.5 font-medium text-da-ink">
              <Pencil aria-hidden className="size-3.5 shrink-0 text-da-accent-fg" />
              <span className="truncate">正在修改上一条消息</span>
            </span>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              className="h-6 shrink-0 px-2 text-[11.5px] text-da-ink-2 hover:text-da-ink"
              disabled={frozenInput}
              onClick={onCancelReplaceTask}
            >
              取消
            </Button>
          </div>
          {replaceTask.hasSideEffects && (
            <p data-slot="composer-replace-side-effects-notice" className="m-0 text-[11px] leading-4 text-da-ink-3">
              上一轮已保存的文档、记忆或定时任务不会自动撤销，发送后将基于当前最新状态重新生成。
            </p>
          )}
        </div>
      )}
      {(workflow || hasQuickAttach) && (
        <div className="flex flex-wrap items-center gap-1.5 px-2 pt-1 pb-0.5 text-xs text-da-fg-muted">
          {workflow && (
            <>
              <span className="inline-flex items-center gap-1.5 font-medium text-da-ink">
                <Sparkles aria-hidden className="size-3.5 text-da-accent-fg" />
                {workflow.type === 'organize_capture' ? '按卡片生成文章' : '修改选定图表'}
              </span>
              <IconButton
                size="sm"
                variant="ghost"
                label="移除任务目标"
                icon={<X aria-hidden />}
                className="size-5 text-da-ink-2 hover:text-da-ink [&_svg]:size-3"
                disabled={frozenInput}
                onClick={onClearWorkflow}
              />
            </>
          )}
          {!workflow && currentDocument && !contexts.some(item => item.id === currentDocument.id) && (
            <Button
              type="button"
              variant="ghost"
              size="sm"
              className="h-6 max-w-full gap-1.5 rounded-da-ribbon border-0 bg-da-well px-2.5 text-[11.5px] font-medium text-da-ink-2 hover:text-da-ink"
              disabled={frozenInput || full}
              onClick={() => onQuickAttach('page', currentDocument)}
            >
              <FileText aria-hidden className="size-3 shrink-0 text-da-accent-fg" />
              附加当前文章
            </Button>
          )}
          {!workflow && currentCapture && !captures.some(item => item.id === currentCapture.id) && (
            <Button
              type="button"
              variant="ghost"
              size="sm"
              className="h-6 max-w-full gap-1.5 rounded-da-ribbon border-0 bg-da-well px-2.5 text-[11.5px] font-medium text-da-ink-2 hover:text-da-ink"
              disabled={frozenInput || full}
              onClick={() => onQuickAttach('capture', currentCapture)}
            >
              <Inbox aria-hidden className="size-3 shrink-0 text-da-accent-fg" />
              附加当前卡片
            </Button>
          )}
        </div>
      )}
      {hasAttachedContext && (
        <LayoutGroup id={chipGroupId}>
          <div aria-label="已附加上下文" className="flex flex-wrap gap-1.5 px-2 pt-1 pb-0.5">
            {outputContext && (
              <span className="inline-flex h-7 pointer-coarse:h-11 max-w-full items-center gap-1.5 rounded-da-control bg-da-well pl-2.5 pr-1 text-xs text-da-ink">
                <Layers aria-hidden className="size-3.5 shrink-0 text-da-ink-2" />
                <FileName
                  name={outputContext.title}
                  className="max-w-44"
                  title={outputContext.ref.relativePath ?? outputContext.title}
                />
                <span className="da-tabular shrink-0 text-da-ink-2"> · v{outputContext.ref.version}</span>
                <Tooltip content={documentDraft ? '移除源文件和文章目标' : '移除源文件'}>
                  <IconButton
                    size="sm"
                    variant="ghost"
                    label={`移除源文件 ${outputContext.title}`}
                    icon={<X aria-hidden />}
                    className="size-5 text-da-ink-2 hover:text-da-ink [&_svg]:size-3"
                    disabled={frozenInput}
                    onClick={onClearOutputContext}
                  />
                </Tooltip>
              </span>
            )}
            {documentDraft && (
              <span className="inline-flex h-7 pointer-coarse:h-11 max-w-full items-center gap-1.5 rounded-da-control bg-da-accent-soft pl-2.5 pr-1 text-xs font-medium text-da-accent-fg">
                <FileText aria-hidden className="size-3.5 shrink-0" />
                {documentDraft.request.kind === 'insert' ? (
                  <>
                    <button
                      type="button"
                      aria-label={`重新选择目标文章 ${documentDraft.title}`}
                      title={documentDraft.title}
                      className="min-w-0 max-w-44 pointer-coarse:min-h-11 cursor-pointer truncate hover:underline disabled:cursor-default"
                      disabled={frozenInput || !outputContext || !canSelectArticleTarget}
                      onClick={() => {
                        if (outputContext) onOpenArticleTargetPicker(outputContext);
                      }}
                    >
                      插入《{documentDraft.title}》
                    </button>
                    <span className="da-tabular shrink-0 text-da-ink-2">
                      第 {documentDraft.request.baseRevision} 版
                    </span>
                  </>
                ) : (
                  <span>新建文章</span>
                )}
                <Tooltip content="移除文章目标">
                  <IconButton
                    size="sm"
                    variant="ghost"
                    label="移除文章目标"
                    icon={<X aria-hidden />}
                    className="size-5 text-da-accent-fg/80 hover:text-da-accent-fg [&_svg]:size-3"
                    disabled={frozenInput}
                    onClick={onClearDocumentDraft}
                  />
                </Tooltip>
              </span>
            )}
            {targetRef && (
              <span
                data-slot="composer-target-ref-chip"
                className="inline-flex h-7 pointer-coarse:h-11 max-w-full items-center gap-1.5 rounded-da-control bg-da-accent-soft pl-2.5 pr-1 text-xs font-medium text-da-accent-fg"
              >
                {isRework ? (
                  <RotateCcw aria-hidden className="size-3.5 shrink-0" />
                ) : (
                  <Layers aria-hidden className="size-3.5 shrink-0" />
                )}
                <span className="min-w-0 max-w-56 truncate">
                  {isRework ? '返工' : '正在修改'}《{targetRefMeta?.title || '已选成果'}》
                  {targetRefMeta?.versionLabel ?? ''}
                </span>
                <button
                  type="button"
                  disabled={frozenInput}
                  aria-pressed={isRework}
                  onClick={onToggleRework}
                  className="dm-chip shrink-0 cursor-pointer rounded-da-ribbon px-2 py-0.5 text-[10.5px] font-medium text-da-accent-fg transition-colors hover:brightness-95 disabled:pointer-events-none disabled:opacity-50"
                >
                  {isRework ? '改为修改' : '标记返工'}
                </button>
                <Tooltip content="取消修改目标">
                  <IconButton
                    size="sm"
                    variant="ghost"
                    label="取消修改目标"
                    icon={<X aria-hidden />}
                    className="size-5 text-da-accent-fg/80 hover:text-da-accent-fg [&_svg]:size-3"
                    disabled={frozenInput}
                    onClick={onClearTargetRef}
                  />
                </Tooltip>
              </span>
            )}
            {contexts.map(item => (
              <ComposerAttachmentChip
                key={`page:${item.id}`}
                item={item}
                kind="page"
                frozenInput={frozenInput}
                onRemove={onRemoveAttachment}
              />
            ))}
            {selection && (
              <span className="inline-flex h-7 pointer-coarse:h-11 max-w-full items-center gap-1.5 rounded-da-control bg-da-well pl-2.5 pr-1 text-xs text-da-ink">
                <TextQuote aria-hidden className="size-3.5 shrink-0 text-da-ink-2" />
                <span className="min-w-0 truncate">
                  选区 · {Array.from(selection.text).slice(0, 40).join('')}
                  {Array.from(selection.text).length > 40 ? '…' : ''}
                </span>
                <Tooltip content="移除选区">
                  <IconButton
                    size="sm"
                    variant="ghost"
                    label="移除选区"
                    icon={<X aria-hidden />}
                    className="size-5 text-da-ink-2 hover:text-da-ink [&_svg]:size-3"
                    disabled={frozenInput}
                    onClick={onClearSelection}
                  />
                </Tooltip>
              </span>
            )}
            {captures.map(item => (
              <ComposerAttachmentChip
                key={`capture:${item.id}`}
                item={item}
                kind="capture"
                frozenInput={frozenInput}
                onRemove={onRemoveAttachment}
              />
            ))}
            {selectedSkills.map(skill => (
              <span
                key={`skill:${skill.id}`}
                className="inline-flex h-7 pointer-coarse:h-11 max-w-full items-center gap-1.5 rounded-da-control bg-da-accent-soft pl-2.5 pr-1 text-xs font-medium text-da-accent-fg"
              >
                <Sparkles aria-hidden className="size-3.5 shrink-0" />
                <span className="min-w-0 max-w-44 truncate">{skill.name}</span>
                <Tooltip content="移除技能">
                  <IconButton
                    size="sm"
                    variant="ghost"
                    label={`移除技能 ${skill.name}`}
                    icon={<X aria-hidden />}
                    className="size-5 text-da-accent-fg/80 hover:text-da-accent-fg [&_svg]:size-3"
                    disabled={frozenInput}
                    onClick={() => onRemoveSkill(skill.id)}
                  />
                </Tooltip>
              </span>
            ))}
            <ComposerFileChips
              uploaded={inputAssets}
              pending={[...pendingUploads]}
              disabled={frozenInput}
              onRemoveUploaded={onRemoveUploadedFile}
              onRetryPending={onRetryPendingUpload}
              onRemovePending={onRemovePendingUpload}
            />
          </div>
        </LayoutGroup>
      )}
    </TooltipProvider>
  );
}

export function ComposerStatusNotices({
  attachmentError,
  adjustmentTooLong,
  selectionError,
  hasWorkflowStarter,
  storageError,
  onRetrySaveDraft,
}: {
  attachmentError: string | null;
  adjustmentTooLong: boolean;
  selectionError: boolean;
  hasWorkflowStarter: boolean;
  storageError: boolean;
  onRetrySaveDraft: () => void;
}) {
  return (
    <TooltipProvider delayDuration={150} skipDelayDuration={300}>
      {attachmentError && (
        <p role="alert" className="mt-2 text-xs text-da-danger">
          {attachmentError}
        </p>
      )}
      {adjustmentTooLong && (
        <p role="alert" className="mt-2 text-xs text-da-warning">
          调整要求会超过 18,000 字符上限，请缩短草稿。原稿已保留。
        </p>
      )}
      {selectionError && (
        <p role="alert" className="mt-2 text-xs text-da-warning">
          {hasWorkflowStarter
            ? '请先移除其他材料，再开始处理当前目标。'
            : '最多 5 个页面或收集卡片，请移除一个后再附加选区。'}
        </p>
      )}
      {storageError && (
        <div role="alert" className="mt-2 text-xs text-da-danger">
          草稿尚未保存到本机。
          <Button size="sm" variant="primary" onClick={onRetrySaveDraft}>
            重试保存草稿
          </Button>
        </div>
      )}
    </TooltipProvider>
  );
}

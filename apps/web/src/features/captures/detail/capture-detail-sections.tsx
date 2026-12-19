import { isImeComposing } from '@dontsapp/editor/browser/ime';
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
import { DisclosureBody } from '@dontsapp/ui/kit/disclosure-body';
import { DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { Check, ChevronDown, Hash, RefreshCw, Sparkles, X } from 'lucide-react';
import { AnimatePresence, motion, useIsPresent } from 'motion/react';
import { type KeyboardEvent, type ReactNode, useLayoutEffect, useRef, useState } from 'react';
import { InlineNotice } from '../../../ui/inline-notice';
import type { CaptureDetail, CaptureEnrichment } from '../capture-api';
import { formatCaptureShortTime } from '../listing/capture-copy';
import type { TitleSaveStatus } from './use-capture-detail-mutations';

export { CaptureEntryComposer, CaptureEntryTimeline } from './capture-entries-section';

export function CaptureActionStatus({ error, promoting }: { error: string | null; promoting: boolean }) {
  if (!error && !promoting) return null;
  return (
    <div className="shrink-0 border-b-[0.5px] border-da-hairline px-4 py-2">
      {error ? (
        <InlineNotice tone="error">{error}</InlineNotice>
      ) : (
        <div role="status" className="flex items-center gap-2 text-[13px] text-da-ink-2">
          <Spinner />
          正在转为文章…
        </div>
      )}
    </div>
  );
}

export function CaptureInlineTitleField({
  trashed,
  copyTitle,
  createdAt,
  titleDraft,
  titleStatus,
  readOnly = false,
  compact = false,
  prominent = compact,
  onTitleChange,
  onTitleBlur,
  onTitleFocusChange,
}: {
  trashed: boolean;
  copyTitle: string;
  createdAt: string;
  titleDraft: string;
  titleStatus: TitleSaveStatus;
  readOnly?: boolean;
  compact?: boolean;
  prominent?: boolean;
  onTitleChange: (value: string) => void;
  onTitleBlur: () => void;
  onTitleFocusChange?: ((focused: boolean) => void) | undefined;
}) {
  const titleComposing = useRef(false);
  const titleRef = useRef<HTMLTextAreaElement>(null);
  const [focused, setFocused] = useState(false);
  const reduced = usePrefersReducedMotion();
  const placeholder = trashed ? copyTitle || '无自定义标题' : focused ? '添加标题…' : copyTitle || '添加标题…';
  const compactPlaceholderClass =
    !focused && (trashed || Boolean(copyTitle)) ? 'placeholder:text-da-fg' : 'placeholder:text-da-fg-faint';

  useLayoutEffect(() => {
    const el = titleRef.current;
    if (!el) return;
    el.style.height = 'auto';
    el.style.height = `${el.scrollHeight}px`;
  }, [titleDraft, placeholder]);

  return (
    <div className="grid min-w-0 gap-1">
      {!compact && (
        <div className="flex items-center justify-between text-[11px] text-da-fg-faint">
          <span>标题</span>
          {titleStatus === 'error' ? (
            <span role="status" aria-label="标题保存状态" className="text-da-danger">
              保存失败
            </span>
          ) : titleStatus === 'saving' ? (
            <span role="status" aria-label="标题保存状态" title="正在保存标题…" className="inline-flex items-center">
              <Spinner />
              <span className="sr-only">保存中…</span>
            </span>
          ) : titleStatus === 'saved' ? (
            <motion.span
              role="status"
              aria-label="标题保存状态"
              title="标题已保存"
              initial={reduced ? false : { opacity: 0, scale: 0.65 }}
              animate={{ opacity: 1, scale: 1 }}
              transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
              className="inline-flex items-center"
            >
              <Check aria-hidden className="size-3 text-da-success" />
              <span className="sr-only">已保存</span>
            </motion.span>
          ) : (
            <span className="da-tabular">{formatCaptureShortTime(createdAt)}</span>
          )}
        </div>
      )}
      <textarea
        ref={titleRef}
        rows={1}
        aria-label="卡片标题"
        value={titleDraft}
        readOnly={trashed || readOnly}
        placeholder={placeholder}
        onFocus={() => {
          setFocused(true);
          onTitleFocusChange?.(true);
        }}
        onCompositionStart={() => {
          titleComposing.current = true;
        }}
        onCompositionEnd={() => {
          titleComposing.current = false;
        }}
        onChange={event => onTitleChange(event.target.value.replace(/[\r\n]+/g, ' '))}
        onBlur={() => {
          setFocused(false);
          onTitleFocusChange?.(false);
          onTitleBlur();
        }}
        onKeyDown={(event: KeyboardEvent<HTMLTextAreaElement>) => {
          if (event.key === 'Enter' && !titleComposing.current && !isImeComposing(event)) {
            event.preventDefault();
            event.currentTarget.blur();
          }
        }}
        className={cn(
          'w-full min-w-0 resize-none overflow-hidden rounded-da-ribbon border border-transparent bg-transparent px-1.5 py-0.5 font-da-ui break-words outline-none transition-colors hover:border-da-hairline focus-visible:border-da-amber focus-visible:bg-da-reading-surface-solid',
          prominent
            ? `text-[22px] leading-[1.3] font-bold tracking-[-0.02em] text-da-ink ${compactPlaceholderClass}`
            : 'text-[16px] leading-[1.4] font-semibold text-da-ink',
        )}
      />
    </div>
  );
}

function TagSuggestionsOverlay({ children }: { children: ReactNode }) {
  const isPresent = useIsPresent();
  const reduced = usePrefersReducedMotion();
  return (
    <motion.div
      role="listbox"
      aria-label="已有标签建议"
      aria-hidden={!isPresent || undefined}
      inert={!isPresent}
      initial={reduced ? false : { opacity: 0, y: 4, scale: 0.985 }}
      animate={{ opacity: 1, y: 0, scale: 1 }}
      exit={
        reduced
          ? { opacity: 0, transition: { duration: 0 } }
          : { opacity: 0, transition: { duration: DA_DURATIONS.fast } }
      }
      transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
      className="da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] absolute top-full left-0 z-30 mt-1.5 max-h-48 w-44 overflow-y-auto rounded-da-panel p-1.5 font-da-ui text-da-ink"
    >
      {children}
    </motion.div>
  );
}

export function CaptureTagEditor({
  detail,
  trashed,
  existingTags,
  newTagInput,
  onNewTagInputChange,
  tagBusy,
  onAddTag,
  onRemoveTag,
}: {
  detail: CaptureDetail;
  trashed: boolean;
  existingTags: readonly string[];
  newTagInput: string;
  onNewTagInputChange: (value: string) => void;
  tagBusy: boolean;
  onAddTag: (raw: string) => void;
  onRemoveTag: (name: string) => void;
}) {
  const tagComposing = useRef(false);
  const [suggestOpen, setSuggestOpen] = useState(false);

  const existingTagSet = new Set(detail.tags.map(tag => tag.name.toLocaleLowerCase()));
  const query = newTagInput.trim().replace(/^#+/u, '').toLocaleLowerCase();
  const suggestions = existingTags
    .filter(tag => !existingTagSet.has(tag.toLocaleLowerCase()))
    .filter(tag => !query || tag.toLocaleLowerCase().includes(query))
    .slice(0, 8);

  return (
    <div className="grid gap-2">
      <div className="text-[12px] font-medium text-da-ink-3">标签</div>
      <div className="flex flex-wrap items-center gap-1.5">
        {detail.tags.map(tag => (
          <span
            key={`${tag.origin}:${tag.name}`}
            className={`inline-flex h-7 items-center gap-1 rounded-full border-0 px-2.5 text-[12px] ${
              tag.origin === 'ai' ? 'bg-da-accent-soft text-da-accent-fg' : 'bg-da-well text-da-ink-2'
            }`}
          >
            {tag.origin === 'ai' && (
              <Sparkles size={11} className="shrink-0 text-da-amber" role="img" aria-label="AI 自动标签" />
            )}
            <span>#{tag.name}</span>
            {!trashed && (
              <button
                type="button"
                disabled={tagBusy}
                aria-label={`删除标签 ${tag.name}`}
                onClick={() => onRemoveTag(tag.name)}
                className="grid size-4 cursor-pointer appearance-none place-items-center rounded-full border-0 bg-transparent p-0 text-da-ink-3 hover:bg-da-hover hover:text-da-ink"
              >
                <X size={11} aria-hidden />
              </button>
            )}
          </span>
        ))}
        {!trashed && (
          <div className="relative inline-flex items-center">
            <Hash
              size={11}
              className="pointer-events-none absolute top-1/2 left-2.5 -translate-y-1/2 text-da-ink-3"
              aria-hidden
            />
            <input
              type="text"
              aria-label="添加标签"
              value={newTagInput}
              disabled={tagBusy}
              placeholder="添加标签"
              onFocus={() => setSuggestOpen(true)}
              onBlur={() => setSuggestOpen(false)}
              onCompositionStart={() => {
                tagComposing.current = true;
              }}
              onCompositionEnd={() => {
                tagComposing.current = false;
              }}
              onChange={event => {
                onNewTagInputChange(event.target.value);
                setSuggestOpen(true);
              }}
              onKeyDown={event => {
                if (event.key === 'Enter' && !tagComposing.current && !isImeComposing(event)) {
                  event.preventDefault();
                  onAddTag(newTagInput);
                  setSuggestOpen(false);
                } else if (event.key === 'Escape' && !isImeComposing(event)) {
                  setSuggestOpen(false);
                }
              }}
              className="h-7 w-28 rounded-full border-0 bg-da-well pr-2.5 pl-6 text-[12px] max-md:text-base text-da-ink placeholder:text-da-ink-3 focus:bg-da-reading-surface-solid focus:ring-2 focus:ring-da-ring focus:outline-none"
            />
            <AnimatePresence>
              {suggestOpen && suggestions.length > 0 && (
                <TagSuggestionsOverlay>
                  {suggestions.map(tag => (
                    <button
                      key={tag}
                      type="button"
                      role="option"
                      aria-selected={false}
                      onMouseDown={event => {
                        event.preventDefault();
                        onAddTag(tag);
                        setSuggestOpen(false);
                      }}
                      className="flex w-full cursor-pointer items-center gap-1.5 rounded-da-ribbon border-0 bg-transparent px-2.5 py-1.5 text-left text-[12px] text-da-ink hover:bg-da-well"
                    >
                      <Hash size={11} className="shrink-0 text-da-ink-3" aria-hidden />
                      <span className="truncate">{tag}</span>
                    </button>
                  ))}
                </TagSuggestionsOverlay>
              )}
            </AnimatePresence>
          </div>
        )}
      </div>
    </div>
  );
}

const enrichmentBasisLabels: Record<NonNullable<CaptureEnrichment['basis']>, string> = {
  page_text: '网页正文',
  page_description: '网页简介',
  user_content: '收集内容',
  image: '收集图片',
  web_lookup: '联网资料',
};

export function CaptureAiSummaryCard({
  detail,
  trashed,
  expanded,
  actionBusy,
  onToggle,
  onReEnrich,
}: {
  detail: CaptureDetail;
  trashed: boolean;
  expanded: boolean;
  actionBusy: boolean;
  onToggle: () => void;
  onReEnrich: () => void;
}) {
  const reduced = usePrefersReducedMotion();
  const enrichmentStatus = detail.enrichment?.status;
  const basis = detail.enrichment?.basis;
  const hasSummaryBody = Boolean(detail.enrichment?.summary?.trim() || detail.enrichment?.imageCaption?.trim());
  const insufficientMaterial =
    enrichmentStatus === 'skipped' && detail.enrichment?.errorCode === 'insufficient_material';
  const tagsOnly =
    (enrichmentStatus === 'skipped' && detail.enrichment?.errorCode === 'tags_only') ||
    (enrichmentStatus === 'ready' && !hasSummaryBody);

  if (insufficientMaterial || tagsOnly) {
    return (
      <section
        aria-label="AI 摘要"
        className="flex items-center justify-between gap-2 rounded-da-tile border-[0.5px] border-da-hairline bg-da-reading-surface-solid/85 p-4"
      >
        <span className="inline-flex items-center gap-1.5 text-[12.5px] font-semibold text-da-ink">
          <Sparkles size={13} className="shrink-0 text-da-amber" aria-hidden />
          AI 摘要
        </span>
        <div className="flex items-center gap-1.5">
          <Badge tone="neutral">{insufficientMaterial ? '材料不足，暂无摘要' : '仅提取标签，暂无摘要'}</Badge>
          {tagsOnly && !trashed && (
            <TooltipProvider delayDuration={300}>
              <Tooltip content="重新生成 AI 摘要">
                <IconButton
                  size="sm"
                  label="重新生成 AI 摘要"
                  disabled={actionBusy}
                  onClick={onReEnrich}
                  icon={<RefreshCw size={12} aria-hidden />}
                />
              </Tooltip>
            </TooltipProvider>
          )}
        </div>
      </section>
    );
  }

  return (
    <section
      aria-label="AI 摘要"
      className="rounded-da-tile border-[0.5px] border-da-hairline bg-da-reading-surface-solid/85 p-4"
    >
      <div className="flex items-center justify-between gap-2">
        <button
          type="button"
          onClick={onToggle}
          aria-expanded={expanded}
          className="inline-flex cursor-pointer appearance-none items-center gap-1.5 border-0 bg-transparent p-0 text-[12.5px] font-semibold text-da-ink"
        >
          <Sparkles size={13} className="shrink-0 text-da-amber" aria-hidden />
          <span>AI 摘要</span>
          <motion.span
            aria-hidden
            animate={{ rotate: expanded ? 180 : 0 }}
            initial={false}
            transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
            className="inline-flex items-center text-da-ink-2"
          >
            <ChevronDown size={13} />
          </motion.span>
        </button>
        <div className="flex items-center gap-1.5">
          {enrichmentStatus === 'ready' && <Badge tone="success">已生成</Badge>}
          {enrichmentStatus === 'pending' && <Badge tone="accent">生成中</Badge>}
          {enrichmentStatus === 'failed' && <Badge tone="danger">失败</Badge>}
          {!trashed && (
            <TooltipProvider delayDuration={300}>
              <Tooltip content="重新生成 AI 摘要">
                <IconButton
                  size="sm"
                  label="重新生成 AI 摘要"
                  disabled={actionBusy}
                  onClick={onReEnrich}
                  icon={<RefreshCw size={12} aria-hidden />}
                />
              </Tooltip>
            </TooltipProvider>
          )}
        </div>
      </div>
      <DisclosureBody open={expanded}>
        <div className="mt-2.5 grid gap-2 text-[13px] leading-[1.65] text-da-ink">
          {enrichmentStatus === 'pending' && (
            <div className="flex items-center gap-1.5 text-[12.5px] text-da-amber">
              <Spinner />
              <span>正在分析内容并生成摘要与标签…</span>
            </div>
          )}
          {detail.enrichment?.summary && <p className="m-0 text-da-ink">{detail.enrichment.summary}</p>}
          {detail.enrichment?.imageCaption && (
            <div className="rounded-da-ribbon border-0 bg-da-well/80 p-3 text-[12px] text-da-ink-2">
              <span className="font-medium text-da-ink-3">图片识别 / OCR：</span>
              {detail.enrichment.imageCaption}
            </div>
          )}
          {enrichmentStatus === 'failed' && (
            <p className="m-0 text-[12.5px] text-da-danger">
              AI 摘要生成失败{detail.enrichment?.errorCode ? `（${detail.enrichment.errorCode}）` : ''}
            </p>
          )}
          {(!detail.enrichment || enrichmentStatus === 'skipped') && (
            <p className="m-0 text-[12.5px] text-da-ink-2">暂无 AI 摘要。</p>
          )}
          {enrichmentStatus === 'ready' && basis && (
            <span className="text-[11.5px] text-da-ink-3">依据：{enrichmentBasisLabels[basis]}</span>
          )}
          {detail.enrichment?.modelName && (
            <span className="font-da-mono text-[11px] text-da-ink-3">模型：{detail.enrichment.modelName}</span>
          )}
        </div>
      </DisclosureBody>
    </section>
  );
}

export function CaptureDeleteConfirmDialog({
  open,
  busy,
  onOpenChange,
  onConfirm,
}: {
  open: boolean;
  busy: boolean;
  onOpenChange: (open: boolean) => void;
  onConfirm: () => void;
}) {
  return (
    <Dialog
      open={open}
      onOpenChange={nextOpen => {
        if (!nextOpen && !busy) onOpenChange(false);
      }}
    >
      <DialogContent size="sm" className="da-reading-sheet rounded-da-hero-panel">
        <DialogHeader>
          <DialogTitle>永久删除这张卡片？</DialogTitle>
          <DialogDescription>永久删除后无法恢复，相关追记与快照内容也会一并清除。</DialogDescription>
        </DialogHeader>
        <DialogFooter>
          <Button variant="ghost" disabled={busy} onClick={() => onOpenChange(false)}>
            取消
          </Button>
          <Button variant="danger" disabled={busy} onClick={onConfirm}>
            确认永久删除
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

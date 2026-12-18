import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { ArrowRight, ExternalLink, Image as ImageIcon } from 'lucide-react';
import { useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import Markdown from 'react-markdown';
import remarkGfm from 'remark-gfm';
import { useReadingFontPreference, useReadingWidthPreference } from '../../app/reading-preference';
import { InlineNotice } from '../../ui/inline-notice';
import { LoadingPlaceholder } from '../../ui/loading-placeholder';
import { notify } from '../../ui/notifications';
import { readableParagraphs } from '../../ui/readable-paragraphs';
import { usePrefersReducedMotion } from '../../ui/use-media-query';
import type { SubscriptionApi, SubscriptionEntry } from './subscription-api';
import { SubscriptionExcerptDialog } from './subscription-excerpt-dialog';
import { SubscriptionTime } from './subscription-list';
import { useSubscriptionReaderPosition } from './subscription-reader-position';
import { SubscriptionReaderToolbar } from './subscription-reader-toolbar';
import {
  estimateReadingMinutes,
  safeSubscriptionLink,
  useSubscriptionReadingSession,
} from './subscription-reading-session';
import type { SubscriptionEntryField } from './subscription-timeline';

const markdownClass = cn(
  'text-[1.03rem] leading-[1.85] text-da-ink [&>*]:mt-0 [&>*]:mb-4',
  '[&_h1]:mt-7 [&_h1]:mb-3 [&_h1]:text-[1.42em] [&_h1]:font-bold [&_h1]:tracking-[-0.02em] [&_h1]:leading-[1.3]',
  '[&_h2]:mt-6 [&_h2]:mb-2.5 [&_h2]:text-[1.22em] [&_h2]:font-semibold [&_h2]:tracking-[-0.015em] [&_h2]:leading-[1.35]',
  '[&_h3]:mt-5 [&_h3]:mb-2 [&_h3]:text-[1.08em] [&_h3]:font-semibold [&_h3]:leading-[1.4]',
  '[&_h4]:mt-4 [&_h4]:mb-1.5 [&_h4]:text-[1em] [&_h4]:font-semibold [&_h4]:leading-[1.45]',
  '[&_h5]:mt-3.5 [&_h5]:mb-1.5 [&_h5]:text-[0.94em] [&_h5]:font-semibold [&_h5]:text-da-ink-2',
  '[&_h6]:mt-3 [&_h6]:mb-1 [&_h6]:text-[0.88em] [&_h6]:font-semibold [&_h6]:text-da-ink-2',
  '[&_ul]:my-3.5 [&_ul]:list-disc [&_ul]:space-y-1.5 [&_ul]:ps-5',
  '[&_ol]:my-3.5 [&_ol]:list-decimal [&_ol]:space-y-1.5 [&_ol]:ps-5',
  '[&_blockquote]:mx-0 [&_blockquote]:my-4 [&_blockquote]:border-s-2 [&_blockquote]:border-da-amber/75 [&_blockquote]:bg-transparent [&_blockquote]:py-1 [&_blockquote]:pe-3 [&_blockquote]:ps-4 [&_blockquote]:text-da-ink',
  '[&_pre]:my-4 [&_pre]:max-w-full [&_pre]:overflow-x-auto [&_pre]:rounded-da-tile [&_pre]:border-[0.5px] [&_pre]:border-da-hairline [&_pre]:bg-da-code-bg [&_pre]:p-4 [&_pre]:font-da-mono [&_pre]:text-[12.5px] [&_pre]:leading-[1.65] [&_pre]:text-da-code-fg',
  '[&_code]:rounded-da-ribbon [&_code]:bg-da-well [&_code]:px-1.5 [&_code]:py-0.5 [&_code]:font-da-mono [&_code]:text-[0.86em]',
  '[&_pre_code]:bg-transparent [&_pre_code]:p-0 [&_pre_code]:text-inherit',
  '[&_table]:my-4 [&_table]:block [&_table]:w-max [&_table]:max-w-full [&_table]:border-collapse [&_table]:overflow-x-auto',
  '[&_td]:border-[0.5px] [&_td]:border-da-hairline [&_td]:px-3 [&_td]:py-1.5',
  '[&_th]:border-[0.5px] [&_th]:border-da-hairline [&_th]:bg-da-well/65 [&_th]:px-3 [&_th]:py-1.5 [&_th]:font-semibold',
  '[&_hr]:my-6 [&_hr]:border-0 [&_hr]:border-t-[0.5px] [&_hr]:border-da-hairline',
);

function useSubscriptionArticleTurn(id: string, index: number, ready: boolean) {
  const ref = useRef<HTMLElement>(null);
  const previous = useRef({ id, index });
  const reduced = usePrefersReducedMotion();
  const active = useRef<Animation | null>(null);
  useLayoutEffect(() => {
    const last = previous.current;
    if (reduced) {
      active.current?.cancel();
      active.current = null;
    }
    if (!ready && last.id) return;
    previous.current = { id, index };
    const el = ref.current;
    if (!el?.animate || !ready || reduced || last.id === id) return;
    active.current?.cancel();
    const x = last.index >= 0 && index >= 0 && index < last.index ? -10 : 10;
    active.current = el.animate(
      [
        { opacity: 0.72, translate: `${x}px` },
        { opacity: 1, translate: '0px' },
      ],
      { duration: 160, easing: 'cubic-bezier(0.22, 1, 0.36, 1)' },
    );
  }, [id, index, ready, reduced]);
  useLayoutEffect(() => () => active.current?.cancel(), []);
  return ref;
}

interface ReaderProps {
  api: SubscriptionApi;
  id: string;
  orderIndex: number;
  explicit: boolean;
  mobile: boolean;
  focused: boolean;
  blocked: boolean;
  previous?: SubscriptionEntry | undefined;
  next?: SubscriptionEntry | undefined;
  canLoadNext: boolean;
  loadingNext: boolean;
  nextError?: string | undefined;
  onLoadNext: () => void;
  onOpen: (id: string) => void;
  onClose: () => void;
  onFocusChange: (next: boolean) => void;
  onEntry: (entry: SubscriptionEntry, fields: readonly SubscriptionEntryField[]) => Promise<void>;
  onSaved: (captureId: string, trashed: boolean, excerpt: boolean) => void;
  onOpenCapture: (id: string, trashed: boolean) => void;
}

export function SubscriptionReader(props: ReaderProps) {
  const { explicit, mobile, focused, previous, next } = props;
  const session = useSubscriptionReadingSession(props);
  const { detail, query } = session;
  const entry = detail?.entry;
  const view = useRef<HTMLDivElement>(null);
  const reader = useRef<HTMLElement>(null);
  const articleRef = useSubscriptionArticleTurn(
    props.id,
    props.orderIndex,
    Boolean(detail && detail.entry.id === props.id),
  );
  const [font, setFont] = useReadingFontPreference();
  const [width, setWidth] = useReadingWidthPreference();
  const rememberPosition = useSubscriptionReaderPosition(view, font, width, Boolean(entry), props.id);
  const [scrollProgress, setScrollProgress] = useState(0);
  const original = safeSubscriptionLink(entry?.url);

  useEffect(() => {
    setScrollProgress(0);
  }, [props.id]);

  useEffect(() => {
    if (explicit) reader.current?.focus({ preventScroll: true });
  }, [explicit, props.id]);

  const toggleStar = () => {
    if (entry && !session.starBusy) session.patchEntry({ starred: !entry.starred });
  };
  const goNext = () => {
    if (next) props.onOpen(next.id);
    else if (props.canLoadNext) props.onLoadNext();
  };
  const toggleRead = () => {
    if (entry && !session.readingBusy) session.patchEntry({ read: !entry.read });
  };
  const canExtract = Boolean(detail?.extractedMarkdown || (original && detail?.contentKind !== 'body'));
  const toggleExtract = () => {
    if (!entry || session.extractBusy) return;
    if (session.contentSource === 'extracted') session.setContentSource('feed');
    else if (detail?.extractedMarkdown) session.setContentSource('extracted');
    else if (original && detail?.contentKind !== 'body') void session.extract();
  };
  const triggerSave = () => {
    if (!entry || session.saveStage) return;
    if (entry.captureId) props.onOpenCapture(entry.captureId, entry.captureTrashed);
    else void session.save();
  };

  const firstLine = session.markdown.split('\n', 1)[0] ?? '';
  const leadingHeading = /^#\s+(.+?)\s*#*\s*$/.exec(firstLine)?.[1];
  const markdownBody =
    detail && leadingHeading && leadingHeading.trim() === detail.entry.title.trim()
      ? session.markdown.slice(firstLine.length).trimStart()
      : session.markdown;
  const readingMinutes = useMemo(
    () => (markdownBody.trim() ? estimateReadingMinutes(markdownBody) : undefined),
    [markdownBody],
  );

  const handleScroll = () => {
    rememberPosition();
    const el = view.current;
    if (!el) return;
    const max = el.scrollHeight - el.clientHeight;
    setScrollProgress(max <= 16 ? 0 : Math.min(1, Math.max(0, el.scrollTop / max)));
  };

  const copyLink = async () => {
    if (!original) return;
    try {
      await navigator.clipboard?.writeText(original);
      notify({ topic: 'subscription-copy', tone: 'success', message: '已复制原文链接' });
    } catch {
      notify({ topic: 'subscription-copy', tone: 'error', message: '无法复制链接，请手动打开原文' });
    }
  };

  return (
    <section
      ref={reader}
      tabIndex={-1}
      className="flex min-h-0 min-w-0 flex-col gap-2 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-da-amber"
      aria-label="订阅阅读器"
      onKeyDown={event => {
        if (
          event.defaultPrevented ||
          props.blocked ||
          mobile ||
          isImeComposing(event.nativeEvent) ||
          event.ctrlKey ||
          event.metaKey ||
          event.altKey ||
          !(event.target instanceof Element) ||
          !event.currentTarget.contains(event.target) ||
          event.target.closest('input, textarea, select, [contenteditable], [role="menu"], [role="dialog"]')
        )
          return;
        const key = event.key.toLowerCase();
        if (key === 'j' && (next || props.canLoadNext)) goNext();
        else if (key === 'k' && previous) props.onOpen(previous.id);
        else if (key === 'm' && entry) toggleRead();
        else if (key === 's' && entry) toggleStar();
        else if (key === 'e' && entry && canExtract) toggleExtract();
        else if (key === 'c' && entry) triggerSave();
        else if (key === 'o' && original) window.open(original, '_blank', 'noopener,noreferrer');
        else if (key === 'f' || (key === 'escape' && focused)) props.onFocusChange(!focused);
        else return;
        event.preventDefault();
      }}
    >
      <SubscriptionReaderToolbar
        entry={entry}
        mobile={mobile}
        focused={focused}
        previous={previous}
        next={next}
        canLoadNext={props.canLoadNext}
        loadingNext={props.loadingNext}
        original={original}
        canExtract={canExtract}
        extractedMode={session.contentSource === 'extracted'}
        extractBusy={session.extractBusy}
        readingBusy={session.readingBusy}
        starBusy={session.starBusy}
        saveBusy={Boolean(session.saveStage)}
        font={font}
        width={width}
        onClose={props.onClose}
        onOpen={props.onOpen}
        onGoNext={goNext}
        onToggleRead={toggleRead}
        onToggleStar={toggleStar}
        onSave={triggerSave}
        onToggleExtract={toggleExtract}
        onCopyLink={() => void copyLink()}
        onFocusChange={props.onFocusChange}
        onToggleFont={() => setFont(font === 'serif' ? 'sans' : 'serif')}
        onToggleWidth={() => setWidth(width === 'wide' ? 'standard' : 'wide')}
      />
      <div
        ref={view}
        data-subscription-scroll="reader"
        className="da-reading-sheet relative min-h-0 min-w-0 flex-1 overflow-auto overscroll-contain rounded-da-panel outline-none [overflow-anchor:none] [scrollbar-width:thin]"
        aria-busy={query.isPending}
        onScroll={handleScroll}
        tabIndex={-1}
      >
        {detail && scrollProgress > 0.01 && (
          <div className="sticky top-0 z-10 h-0.5 w-full bg-da-hairline/40" aria-hidden="true">
            <div
              className="h-full bg-da-amber transition-[width] duration-75"
              style={{ width: `${Math.round(scrollProgress * 100)}%` }}
            />
          </div>
        )}
        {!detail ? (
          <div className="mx-auto w-full max-w-[49rem] p-[clamp(1.4rem,4.5vw,3.6rem)] max-md:px-5">
            {query.isError ? (
              <InlineNotice
                tone="error"
                action={
                  <Button size="sm" onClick={() => void query.refetch()}>
                    重试
                  </Button>
                }
              >
                暂时无法打开文章。
              </InlineNotice>
            ) : (
              <LoadingPlaceholder article label="正在打开文章…" />
            )}
          </div>
        ) : (
          <article
            ref={articleRef}
            className={cn(
              'mx-auto box-border w-full max-w-[49rem] wrap-anywhere p-[clamp(1.4rem,4.5vw,3.6rem)] text-da-ink',
              'max-md:px-5 max-md:pt-[1.15rem] max-md:pb-[1.65rem] data-[reading-width=wide]:max-w-[65rem]',
              font === 'serif' && 'font-da-serif',
            )}
            data-reading-width={width}
            data-reading-font={font}
          >
            <div data-subscription-reading-anchor="">
              <div className="flex items-start gap-1.5">
                <p className="m-0 flex min-w-0 flex-1 flex-wrap items-center gap-x-2 gap-y-1 font-da-ui text-[0.78rem] text-da-ink-2 [&>time]:whitespace-nowrap [&>:not(:first-child)]:before:me-1.5 [&>:not(:first-child)]:before:content-['·']">
                  <strong title={detail.entry.sourceTitle} className="min-w-0 truncate font-semibold text-da-ink">
                    {detail.entry.sourceTitle}
                  </strong>
                  {detail.entry.author && (
                    <span className="min-w-0 truncate" title={detail.entry.author}>
                      {detail.entry.author}
                    </span>
                  )}
                  <SubscriptionTime
                    publishedAt={detail.entry.publishedAt}
                    discoveredAt={detail.entry.discoveredAt}
                    full
                  />
                  {readingMinutes !== undefined && <span className="whitespace-nowrap">约 {readingMinutes} 分钟</span>}
                </p>
                {mobile && original && (
                  <a
                    className="inline-grid size-11 shrink-0 place-items-center self-start rounded-full text-da-ink-2 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-da-amber"
                    href={original}
                    target="_blank"
                    rel="noopener noreferrer"
                    referrerPolicy="no-referrer"
                    aria-label="打开原文"
                  >
                    <ExternalLink size={16} aria-hidden="true" />
                  </a>
                )}
              </div>
              <h1 className="mt-4 mb-5 text-[clamp(1.5rem,2.4vw,2.2rem)] leading-[1.28] font-semibold max-md:mt-2.5 max-md:mb-4">
                {detail.entry.title}
              </h1>
            </div>
            <div className="mb-5 grid gap-2.5 empty:hidden">
              {query.isError && (
                <InlineNotice
                  tone="error"
                  action={
                    <Button size="sm" onClick={() => void query.refetch()}>
                      重试
                    </Button>
                  }
                >
                  未能同步文章。
                </InlineNotice>
              )}
              {session.stateError && (
                <InlineNotice
                  tone="error"
                  action={
                    <Button
                      size="sm"
                      onClick={() => session.stateError && session.patchEntry(session.stateError.patch)}
                    >
                      重试
                    </Button>
                  }
                >
                  {session.stateError.message}
                </InlineNotice>
              )}
              {session.saveStage === 'checking' && <InlineNotice tone="info">正在核对存入结果…</InlineNotice>}
              {session.saveError && !session.excerptOpen && (
                <InlineNotice tone="error">{session.saveError}</InlineNotice>
              )}
              {detail.entry.captureTrashed && (
                <InlineNotice tone="info">已关联的卡片在收集回收站，可打开后恢复。</InlineNotice>
              )}
              {(detail.contentKind !== 'body' || detail.extractedMarkdown) && (
                <div className="flex flex-wrap items-center justify-between gap-2 rounded-da-tile bg-da-well/65 px-3.5 py-2 text-xs text-da-ink-2">
                  <span>
                    {session.contentSource === 'extracted'
                      ? '提取正文'
                      : detail.contentKind === 'summary'
                        ? '来源摘要'
                        : detail.contentKind === 'link'
                          ? '来源仅提供链接'
                          : '订阅正文'}
                  </span>
                  {session.contentSource === 'extracted' ? (
                    <Button size="sm" variant="ghost" onClick={() => session.setContentSource('feed')}>
                      查看订阅内容
                    </Button>
                  ) : detail.extractedMarkdown ? (
                    <Button size="sm" variant="secondary" onClick={() => session.setContentSource('extracted')}>
                      查看提取正文
                    </Button>
                  ) : original && detail.contentKind !== 'body' ? (
                    <Button
                      size="sm"
                      variant="secondary"
                      busy={session.extractBusy}
                      onClick={() => void session.extract()}
                    >
                      {session.extractError ? '重试提取' : '提取正文'}
                    </Button>
                  ) : null}
                </div>
              )}
              {session.extractError && <InlineNotice tone="error">{session.extractError}</InlineNotice>}
            </div>
            {!!markdownBody && (
              <div data-subscription-markdown="" className={markdownClass}>
                <Markdown
                  skipHtml
                  remarkPlugins={[remarkGfm, readableParagraphs]}
                  urlTransform={value => safeSubscriptionLink(value)}
                  components={{
                    a: ({ href, children }) =>
                      href ? (
                        <a
                          className="text-da-amber underline decoration-da-amber/40 underline-offset-2"
                          href={href}
                          target="_blank"
                          rel="noopener noreferrer"
                          referrerPolicy="no-referrer"
                        >
                          {children}
                        </a>
                      ) : (
                        <span>{children}</span>
                      ),
                    img: ({ alt }) => (
                      <span className="inline-flex items-center gap-1 rounded-da-ribbon border-[0.5px] border-da-hairline bg-da-well/80 px-2 py-0.5 font-da-ui text-xs text-da-ink-2">
                        <ImageIcon size={12} aria-hidden="true" />
                        <span>[图片{alt ? `：${alt}` : ''}]</span>
                      </span>
                    ),
                  }}
                >
                  {markdownBody}
                </Markdown>
              </div>
            )}
            {props.nextError && (
              <div className="mt-4">
                <InlineNotice tone="error">{props.nextError}</InlineNotice>
              </div>
            )}
            {(next || props.canLoadNext) && (
              <button
                type="button"
                data-subscription-reading-anchor=""
                className="mt-8 mb-0 flex w-full cursor-pointer items-center justify-between gap-3 rounded-da-tile border-[0.5px] border-da-hairline/70 bg-da-well/75 px-4 py-3 text-start font-da-ui text-da-ink transition-[background-color,opacity] duration-(--da-dur-fast) hover:bg-da-well active:opacity-70 motion-reduce:active:opacity-100 disabled:cursor-wait disabled:opacity-60 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-da-amber"
                disabled={props.loadingNext}
                onClick={goNext}
              >
                <span className="grid min-w-0 gap-1">
                  <span className="text-xs text-da-ink-2">下一篇</span>
                  <strong className="truncate font-semibold">
                    {next?.title ?? (props.loadingNext ? '正在加载…' : '继续阅读')}
                  </strong>
                </span>
                {props.loadingNext ? (
                  <Spinner />
                ) : (
                  <ArrowRight size={18} className="shrink-0 text-da-ink-2" aria-hidden="true" />
                )}
              </button>
            )}
          </article>
        )}
      </div>
      {session.excerptOpen && (
        <SubscriptionExcerptDialog
          markdown={session.markdown}
          error={session.saveError}
          busy={Boolean(session.saveStage)}
          onClose={() => session.setExcerptOpen(false)}
          onConfirm={excerpt => void session.save(excerpt)}
        />
      )}
    </section>
  );
}

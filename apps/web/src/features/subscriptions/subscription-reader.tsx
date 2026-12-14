import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { Textarea } from '@dontsapp/ui/kit/textarea';
import { Tooltip } from '@dontsapp/ui/kit/tooltip';
import {
  ArrowRight,
  ChevronLeft,
  ChevronRight,
  Circle,
  CircleCheck,
  Ellipsis,
  ExternalLink,
  Inbox,
  Maximize2,
  Minimize2,
  Star,
} from 'lucide-react';
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react';
import Markdown from 'react-markdown';
import remarkGfm from 'remark-gfm';
import { useReadingFontPreference, useReadingWidthPreference } from '../../app/reading-preference';
import { InlineNotice } from '../../ui/inline-notice';
import { LoadingPlaceholder } from '../../ui/loading-placeholder';
import { readableParagraphs } from '../../ui/readable-paragraphs';
import { usePrefersReducedMotion } from '../../ui/use-media-query';
import type { SubscriptionApi, SubscriptionEntry } from './subscription-api';
import { SubscriptionDialog } from './subscription-dialog';
import { SubscriptionTime } from './subscription-list';
import { useSubscriptionReaderPosition } from './subscription-reader-position';
import {
  safeSubscriptionLink,
  selectedMarkdownExcerpt,
  subscriptionExcerptLength,
  useSubscriptionReadingSession,
  validSubscriptionExcerpt,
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

function ExcerptDialog({
  markdown,
  busy,
  error,
  onClose,
  onConfirm,
}: {
  markdown: string;
  busy: boolean;
  error?: string | undefined;
  onClose: () => void;
  onConfirm: (excerpt: string) => void;
}) {
  const [selection, setSelection] = useState('');
  const field = useCallback(
    (input: HTMLTextAreaElement | null) => {
      if (!input) return;
      const update = () => setSelection(selectedMarkdownExcerpt(markdown, input.selectionStart, input.selectionEnd));
      input.addEventListener('select', update);
      input.addEventListener('selectionchange', update);
      return () => {
        input.removeEventListener('select', update);
        input.removeEventListener('selectionchange', update);
      };
    },
    [markdown],
  );
  return (
    <SubscriptionDialog
      title="选择摘录"
      description="在原始正文中连续选择一段，最多 20,000 字符。"
      busy={busy}
      onClose={onClose}
    >
      <Textarea
        ref={field}
        readOnly
        aria-label="选择摘录范围"
        value={markdown}
        className="h-56 max-h-[45dvh] [field-sizing:fixed]"
      />
      <div className="flex items-center justify-between gap-2">
        <span role="status" className="da-tabular text-xs text-da-ink-2">
          已选择 {subscriptionExcerptLength(selection)} / 20,000 字符
        </span>
        <Button
          variant="primary"
          busy={busy}
          disabled={!validSubscriptionExcerpt(markdown, selection)}
          onClick={() => onConfirm(selection)}
        >
          存入摘录
        </Button>
      </div>
      {error && <InlineNotice tone="error">{error}</InlineNotice>}
    </SubscriptionDialog>
  );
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
  const [font] = useReadingFontPreference();
  const [width] = useReadingWidthPreference();
  const rememberPosition = useSubscriptionReaderPosition(view, font, width, Boolean(entry), props.id);
  const original = safeSubscriptionLink(entry?.url);
  const starLabel = entry?.starred ? '取消星标' : '加星标';
  const readLabel = entry?.read ? '标为未读' : '标为已读';
  const focusLabel = focused ? '退出专注阅读' : '专注阅读';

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

  const firstLine = session.markdown.split('\n', 1)[0] ?? '';
  const leadingHeading = /^#\s+(.+?)\s*#*\s*$/.exec(firstLine)?.[1];
  const markdownBody =
    detail && leadingHeading && leadingHeading.trim() === detail.entry.title.trim()
      ? session.markdown.slice(firstLine.length).trimStart()
      : session.markdown;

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
        else if (key === 's' && entry) toggleStar();
        else if (key === 'f' || (key === 'escape' && focused)) props.onFocusChange(!focused);
        else return;
        event.preventDefault();
      }}
    >
      <div className="flex min-w-0 shrink-0 flex-wrap items-center justify-between gap-1 px-0.5 max-[340px]:gap-0.5">
        {mobile ? (
          <Button variant="glass" size="lg" className="gap-1 px-3" aria-label="返回列表" onClick={props.onClose}>
            <ChevronLeft size={17} aria-hidden="true" /> 列表
          </Button>
        ) : (
          <div className="da-glass-chrome flex shrink-0 items-center rounded-full" role="group" aria-label="切换文章">
            <Tooltip content="上一篇" shortcut="K">
              <span className="inline-flex">
                <IconButton
                  size="lg"
                  label="上一篇"
                  aria-keyshortcuts="K"
                  disabled={!previous}
                  icon={<ChevronLeft size={17} aria-hidden="true" />}
                  onClick={() => previous && props.onOpen(previous.id)}
                />
              </span>
            </Tooltip>
            <Tooltip content="下一篇" shortcut="J">
              <span className="inline-flex">
                <IconButton
                  size="lg"
                  label="下一篇"
                  aria-keyshortcuts="J"
                  disabled={!next && !props.canLoadNext}
                  busy={props.loadingNext}
                  icon={<ChevronRight size={17} aria-hidden="true" />}
                  onClick={goNext}
                />
              </span>
            </Tooltip>
          </div>
        )}
        <div className="ms-auto flex min-w-0 items-center gap-1 [&>*]:shrink-0">
          <Tooltip content={starLabel} shortcut="S">
            <span className="inline-flex">
              <IconButton
                size="lg"
                variant="glass"
                label={starLabel}
                aria-keyshortcuts="S"
                aria-pressed={entry?.starred ?? false}
                disabled={!entry}
                busy={session.starBusy}
                onClick={toggleStar}
                className={entry?.starred ? 'text-da-amber' : undefined}
                icon={<Star size={17} fill={entry?.starred ? 'currentColor' : 'none'} aria-hidden="true" />}
              />
            </span>
          </Tooltip>
          <Button
            variant="glass"
            size="lg"
            className="gap-1.5 px-3.5 max-md:min-h-11 max-[340px]:px-2"
            aria-label={
              entry?.captureId ? (entry.captureTrashed ? '查看回收站中的卡片' : '已存入，查看卡片') : '存入收集箱'
            }
            disabled={!entry}
            busy={Boolean(session.saveStage)}
            onClick={() => {
              if (entry?.captureId) props.onOpenCapture(entry.captureId, entry.captureTrashed);
              else void session.save();
            }}
          >
            {entry?.captureId ? <CircleCheck size={17} aria-hidden="true" /> : <Inbox size={17} aria-hidden="true" />}
            <span>{entry?.captureId ? (entry.captureTrashed ? '回收站' : '已存入') : '存入收集箱'}</span>
          </Button>
          {!mobile && original && (
            <Tooltip content="打开原文">
              <Button asChild variant="glass" size="lg" className="size-10 px-0">
                <a
                  href={original}
                  target="_blank"
                  rel="noopener noreferrer"
                  referrerPolicy="no-referrer"
                  aria-label="打开原文"
                >
                  <ExternalLink size={16} aria-hidden="true" />
                </a>
              </Button>
            </Tooltip>
          )}
          {!mobile && (
            <Tooltip content={focusLabel} shortcut={focused ? 'Esc' : 'F'}>
              <IconButton
                size="lg"
                variant="glass"
                label={focusLabel}
                aria-keyshortcuts={focused ? 'F Escape' : 'F'}
                aria-pressed={focused}
                onClick={() => props.onFocusChange(!focused)}
                icon={focused ? <Minimize2 size={16} aria-hidden="true" /> : <Maximize2 size={16} aria-hidden="true" />}
              />
            </Tooltip>
          )}
          <DropdownMenu>
            <Tooltip content="文章操作">
              <span className="inline-flex">
                <DropdownMenuTrigger asChild>
                  <IconButton
                    size="lg"
                    variant="glass"
                    label="文章操作"
                    icon={<Ellipsis size={18} aria-hidden="true" />}
                  />
                </DropdownMenuTrigger>
              </span>
            </Tooltip>
            <DropdownMenuContent align="end">
              <DropdownMenuItem disabled={!entry || session.readingBusy} onSelect={toggleRead}>
                {entry?.read ? <Circle aria-hidden="true" /> : <CircleCheck aria-hidden="true" />}
                {readLabel}
              </DropdownMenuItem>
              {mobile && previous && (
                <DropdownMenuItem onSelect={() => props.onOpen(previous.id)}>上一篇</DropdownMenuItem>
              )}
              {mobile && (next || props.canLoadNext) && (
                <DropdownMenuItem disabled={props.loadingNext} onSelect={goNext}>
                  下一篇
                </DropdownMenuItem>
              )}
            </DropdownMenuContent>
          </DropdownMenu>
        </div>
      </div>
      <div
        ref={view}
        data-subscription-scroll="reader"
        className="da-reading-sheet min-h-0 min-w-0 flex-1 overflow-auto overscroll-contain rounded-da-panel outline-none [overflow-anchor:none] [scrollbar-width:thin]"
        aria-busy={query.isPending}
        onScroll={rememberPosition}
        tabIndex={-1}
      >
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
              <h1 className="mt-4 mb-[1.9rem] text-[clamp(1.5rem,2.4vw,2.2rem)] leading-[1.28] font-semibold max-md:mt-2.5 max-md:mb-5.5">
                {detail.entry.title}
              </h1>
            </div>
            <div className="mb-4 grid gap-2.5 empty:hidden">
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
                <InlineNotice
                  tone="info"
                  action={
                    session.contentSource === 'extracted' ? (
                      <Button size="sm" onClick={() => session.setContentSource('feed')}>
                        查看订阅内容
                      </Button>
                    ) : detail.extractedMarkdown ? (
                      <Button size="sm" onClick={() => session.setContentSource('extracted')}>
                        查看提取正文
                      </Button>
                    ) : original && detail.contentKind !== 'body' ? (
                      <Button size="sm" busy={session.extractBusy} onClick={() => void session.extract()}>
                        {session.extractError ? '重试提取' : '提取正文'}
                      </Button>
                    ) : undefined
                  }
                >
                  {session.contentSource === 'extracted'
                    ? '提取正文'
                    : detail.contentKind === 'summary'
                      ? '来源摘要'
                      : detail.contentKind === 'link'
                        ? '来源仅提供链接'
                        : '订阅正文'}
                </InlineNotice>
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
                      <span className="inline-block rounded-da-ribbon border-[0.5px] border-da-hairline bg-da-well px-1.5 py-0.5 font-da-ui text-xs text-da-ink-2">
                        [图片{alt ? `：${alt}` : ''}]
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
        <ExcerptDialog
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

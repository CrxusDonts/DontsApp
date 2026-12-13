import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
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
import { useCallback, useEffect, useRef, useState } from 'react';
import Markdown from 'react-markdown';
import remarkGfm from 'remark-gfm';
import { useReadingFontPreference, useReadingWidthPreference } from '../../app/reading-preference';
import type { SubscriptionApi, SubscriptionEntry } from './subscription-api';
import { SubscriptionDialog, subscriptionFieldClass } from './subscription-dialog';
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

const readerStatusClass =
  'mb-3.5 mt-0 flex flex-wrap items-center gap-2 rounded-2xl bg-da-well px-3 py-2 font-da-ui text-[0.82rem] leading-[1.45] text-da-ink-2';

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
      <textarea
        ref={field}
        readOnly
        aria-label="选择摘录范围"
        value={markdown}
        className={`${subscriptionFieldClass} min-h-48`}
      />
      <div className="flex items-center justify-between gap-2">
        <span role="status" className="text-da-ink-2">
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
      {error && (
        <p role="alert" className="m-0 text-sm text-da-danger">
          {error}
        </p>
      )}
    </SubscriptionDialog>
  );
}

interface ReaderProps {
  api: SubscriptionApi;
  id: string;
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
  const [font] = useReadingFontPreference();
  const [width] = useReadingWidthPreference();
  const rememberPosition = useSubscriptionReaderPosition(view, font, width, Boolean(entry));
  const original = safeSubscriptionLink(entry?.url);
  const starLabel = entry?.starred ? '取消星标' : '加星标';
  const readLabel = entry?.read ? '标为未读' : '标为已读';
  const focusLabel = focused ? '退出专注阅读' : '专注阅读';

  useEffect(() => {
    if (explicit) reader.current?.focus({ preventScroll: true });
  }, [explicit]);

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
            <IconButton
              label="上一篇"
              title="上一篇 (K)"
              aria-keyshortcuts="K"
              disabled={!previous}
              icon={<ChevronLeft size={17} aria-hidden="true" />}
              onClick={() => previous && props.onOpen(previous.id)}
            />
            <IconButton
              label="下一篇"
              title="下一篇 (J)"
              aria-keyshortcuts="J"
              disabled={!next && !props.canLoadNext}
              busy={props.loadingNext}
              icon={<ChevronRight size={17} aria-hidden="true" />}
              onClick={goNext}
            />
          </div>
        )}
        <div className="ms-auto flex min-w-0 items-center gap-1 [&>*]:shrink-0">
          <IconButton
            size="lg"
            variant="glass"
            label={starLabel}
            title={`${starLabel} (S)`}
            aria-keyshortcuts="S"
            aria-pressed={entry?.starred ?? false}
            disabled={!entry}
            busy={session.starBusy}
            onClick={toggleStar}
            className={entry?.starred ? 'text-da-amber' : undefined}
            icon={<Star size={17} fill={entry?.starred ? 'currentColor' : 'none'} aria-hidden="true" />}
          />
          <Button
            variant="glass"
            size="lg"
            className="gap-1.5 px-3.5 max-md:min-h-11 max-[340px]:px-2"
            aria-label={
              entry?.captureId ? (entry.captureTrashed ? '查看回收站中的卡片' : '已存入，查看卡片') : '存入收集箱'
            }
            disabled={!entry}
            aria-busy={Boolean(session.saveStage)}
            onClick={() => {
              if (entry?.captureId) props.onOpenCapture(entry.captureId, entry.captureTrashed);
              else void session.save();
            }}
          >
            {entry?.captureId ? <CircleCheck size={17} aria-hidden="true" /> : <Inbox size={17} aria-hidden="true" />}
            <span>{entry?.captureId ? (entry.captureTrashed ? '回收站' : '已存入') : '存入收集箱'}</span>
          </Button>
          {!mobile && original && (
            <Button asChild variant="glass" size="lg" className="size-10 px-0">
              <a href={original} target="_blank" rel="noopener noreferrer" title="打开原文" aria-label="打开原文">
                <ExternalLink size={16} aria-hidden="true" />
              </a>
            </Button>
          )}
          {!mobile && (
            <IconButton
              size="lg"
              variant="glass"
              label={focusLabel}
              title={`${focusLabel} (${focused ? 'Esc' : 'F'})`}
              aria-keyshortcuts={focused ? 'F Escape' : 'F'}
              aria-pressed={focused}
              onClick={() => props.onFocusChange(!focused)}
              icon={focused ? <Minimize2 size={16} aria-hidden="true" /> : <Maximize2 size={16} aria-hidden="true" />}
            />
          )}
          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <IconButton
                size="lg"
                variant="glass"
                label="文章操作"
                title="文章操作"
                icon={<Ellipsis size={18} aria-hidden="true" />}
              />
            </DropdownMenuTrigger>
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
          <div className="p-8 text-center text-da-ink-2">
            {query.isError ? (
              <>
                <p role="alert">暂时无法打开文章。</p>
                <Button onClick={() => void query.refetch()}>重试</Button>
              </>
            ) : (
              <p role="status">正在打开文章…</p>
            )}
          </div>
        ) : (
          <article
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
            {query.isError && (
              <p className={readerStatusClass} role="alert">
                未能同步文章。{' '}
                <Button size="sm" onClick={() => void query.refetch()}>
                  重试
                </Button>
              </p>
            )}
            {session.stateError && (
              <p className={readerStatusClass} role="alert">
                {session.stateError.message}
                <Button size="sm" onClick={() => session.stateError && session.patchEntry(session.stateError.patch)}>
                  重试
                </Button>
              </p>
            )}
            {(session.saveStage === 'checking' || session.saveStage === 'saving') && (
              <p className={readerStatusClass} role="status">
                {session.saveStage === 'checking' ? '正在核对存入结果…' : '正在存入收集箱…'}
              </p>
            )}
            {session.saveError && !session.excerptOpen && (
              <p className={readerStatusClass} role="alert">
                {session.saveError}
              </p>
            )}
            {detail.entry.captureTrashed && (
              <p className={readerStatusClass} role="status">
                已关联的卡片在收集回收站，可打开后恢复。
              </p>
            )}
            {(detail.contentKind !== 'body' || detail.extractedMarkdown) && (
              <div className={readerStatusClass}>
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
                  <Button size="sm" onClick={() => session.setContentSource('feed')}>
                    查看订阅内容
                  </Button>
                ) : detail.extractedMarkdown ? (
                  <Button size="sm" onClick={() => session.setContentSource('extracted')}>
                    查看提取正文
                  </Button>
                ) : (
                  original &&
                  detail.contentKind !== 'body' && (
                    <Button size="sm" busy={session.extractBusy} onClick={() => void session.extract()}>
                      {session.extractError ? '重试提取' : '提取正文'}
                    </Button>
                  )
                )}
              </div>
            )}
            {session.extractError && (
              <p className={readerStatusClass} role="alert">
                {session.extractError}
              </p>
            )}
            {!!session.markdown && (
              <div
                data-subscription-markdown=""
                className={cn(
                  'text-[1.03rem] leading-[1.85] [&>*]:mt-0 [&>*]:mb-[1.15rem]',
                  '[&_:is(h1,h2,h3,h4,h5,h6)]:mt-[1.7em] [&_:is(h1,h2,h3,h4,h5,h6)]:mb-[0.65em] [&_:is(h1,h2,h3,h4,h5,h6)]:leading-[1.35] [&_:is(h1,h2,h3,h4,h5,h6)]:font-semibold',
                  '[&_blockquote]:border-s-3 [&_blockquote]:border-da-hairline [&_blockquote]:ps-4 [&_blockquote]:text-da-ink-2',
                  '[&_:is(pre,code)]:rounded-md [&_:is(pre,code)]:bg-da-well [&_:is(pre,code)]:font-da-mono [&_:is(pre,code)]:text-[0.86em] [&_:is(pre,code)]:leading-[1.65]',
                  '[&_code]:px-1 [&_code]:py-0.5 [&_pre]:overflow-auto [&_pre]:p-3.5 [&_pre_code]:p-0 [&_pre_code]:text-[1em]',
                  '[&_table]:block [&_table]:w-max [&_table]:max-w-full [&_table]:border-collapse [&_table]:overflow-auto [&_:is(td,th)]:border [&_:is(td,th)]:border-da-hairline [&_:is(td,th)]:px-2.5 [&_:is(td,th)]:py-1.5',
                )}
              >
                <Markdown
                  skipHtml
                  remarkPlugins={[remarkGfm]}
                  urlTransform={value => safeSubscriptionLink(value)}
                  components={{
                    a: ({ href, children }) =>
                      href ? (
                        <a
                          className="text-da-ink underline decoration-da-amber underline-offset-[0.19em]"
                          href={href}
                          target="_blank"
                          rel="noopener noreferrer"
                        >
                          {children}
                        </a>
                      ) : (
                        <span>{children}</span>
                      ),
                    img: ({ alt }) => (alt ? <span>{alt}</span> : null),
                  }}
                >
                  {session.markdown}
                </Markdown>
              </div>
            )}
            {props.nextError && (
              <p className={readerStatusClass} role="alert">
                {props.nextError}
              </p>
            )}
            {(next || props.canLoadNext) && (
              <button
                type="button"
                data-subscription-reading-anchor=""
                className="mt-8 mb-0 flex w-full cursor-pointer items-center justify-between gap-3 rounded-2xl border-0 bg-da-well px-4 py-3 text-start font-[inherit] text-da-ink focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-da-amber"
                disabled={props.loadingNext}
                onClick={goNext}
              >
                <span className="grid gap-1">
                  <span className="text-[0.78rem] text-da-ink-2">下一篇</span>
                  <strong>{next?.title ?? (props.loadingNext ? '正在加载…' : '继续阅读')}</strong>
                </span>
                <ArrowRight size={18} aria-hidden="true" />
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

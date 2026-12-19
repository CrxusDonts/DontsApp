import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Badge } from '@dontsapp/ui/kit/badge';
import { Button, buttonVariants } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Input } from '@dontsapp/ui/kit/input';
import { DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@dontsapp/ui/kit/select';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { ExternalLink, FileText, Link, Search, ShieldCheck } from 'lucide-react';
import { AnimatePresence, motion, useIsPresent } from 'motion/react';
import { type KeyboardEvent, type ReactNode, useEffect, useMemo, useRef, useState } from 'react';
import { useBackendClient } from '../../app/providers';
import { EmptyState } from '../../ui/empty-state';
import { getErrorMessage } from '../../ui/error-message';
import { Field } from '../../ui/field';
import { InlineNotice } from '../../ui/inline-notice';
import { LoadingPlaceholder } from '../../ui/loading-placeholder';
import { type BlogPostRecord, createBlogApi } from './blog-api';

function BlogPostRowMotion({ children }: { children: ReactNode }) {
  const isPresent = useIsPresent();
  const reduced = usePrefersReducedMotion();
  return (
    <motion.li
      layout={reduced ? false : 'position'}
      initial={false}
      animate={{ opacity: 1 }}
      exit={
        reduced
          ? { opacity: 0, transition: { duration: 0 } }
          : { opacity: 0, transition: { duration: DA_DURATIONS.fast, ease: 'easeOut' } }
      }
      transition={reduced ? { duration: 0 } : { layout: DA_SPRINGS.fluid }}
      aria-hidden={!isPresent || undefined}
      inert={!isPresent}
      className="relative flex flex-col gap-3 px-[18px] py-4 transition-colors hover:bg-da-well/45 after:pointer-events-none after:absolute after:right-0 after:bottom-0 after:left-[18px] after:h-[0.5px] after:bg-da-hairline last:after:hidden @2xl:flex-row @2xl:items-center @2xl:justify-between"
    >
      {children}
    </motion.li>
  );
}

export function BlogSettingsPosts({
  receipts,
  enabled,
  siteKey,
  origin,
  busy,
  unknown,
  onWithdraw,
}: {
  enabled: boolean;
  receipts: ReadonlyMap<string, BlogPostRecord>;
  siteKey: string;
  origin: string | null;
  busy: boolean;
  unknown: boolean;
  onWithdraw: (post: BlogPostRecord) => void;
}) {
  const [query, setQuery] = useState('');
  const [status, setStatus] = useState('all');
  const composing = useRef(false);
  const guardComposition = (event: KeyboardEvent) => {
    if ((composing.current || isImeComposing(event)) && ['Enter', 'Escape'].includes(event.key)) {
      event.preventDefault();
      event.stopPropagation();
    }
  };
  const client = useBackendClient();
  const api = useMemo(() => createBlogApi(client), [client]);
  const [cursors, setCursors] = useState<(string | undefined)[]>([undefined]);
  const [page, setPage] = useState<Awaited<ReturnType<typeof api.posts>>>({ items: [], total: 0, nextCursor: null });
  const [loading, setLoading] = useState(false);
  const [retry, setRetry] = useState(0);
  const [error, setError] = useState('');
  const cursor = cursors.at(-1);
  const pageKey = JSON.stringify([query.trim(), status, cursor]);
  const [loadedKey, setLoadedKey] = useState<string | null>(null);
  const hasLoadedOnce = loadedKey !== null;
  const currentPage = pageKey === loadedKey;
  useEffect(() => {
    if (!enabled) return;
    const controller = new AbortController();
    setLoading(true);
    setError('');
    void api
      .posts(
        {
          ...(cursor ? { cursor } : {}),
          ...(query.trim() ? { q: query.trim() } : {}),
          ...(status !== 'all' ? { status: status as BlogPostRecord['status'] } : {}),
        },
        controller.signal,
      )
      .then(value => {
        if (controller.signal.aborted) return;
        if (!value.items.length && cursor) setCursors(old => old.slice(0, -1));
        else {
          setPage(value);
          setLoadedKey(pageKey);
        }
      })
      .catch(error => {
        if (!controller.signal.aborted) setError(getErrorMessage(error, '无法读取文章'));
      })
      .finally(() => {
        if (!controller.signal.aborted) setLoading(false);
      });
    return () => {
      controller.abort();
    };
  }, [api, cursor, query, status, receipts, enabled, retry, pageKey]);
  const visible = page.items.map(post => {
    const updated = receipts.get(post.id);
    return updated && updated.revision > post.revision ? updated : post;
  });
  return (
    <div className="min-w-0">
      <h3 className="sr-only">文章管理</h3>
      <p className="mt-0 mb-4 text-[13px] leading-relaxed text-pretty text-da-fg-muted">
        管理公开版本，或打开来源编辑下一次发布。标签修改先保存在发布草稿中。
      </p>
      <search
        aria-label="筛选博客文章"
        className="da-glass-panel mb-4 grid items-end gap-3 rounded-da-panel p-4 min-[640px]:grid-cols-[minmax(0,1fr)_168px_auto]"
      >
        <Field label="搜索博客文章" className="[&>label]:text-[12.5px] [&>label]:font-medium [&>label]:text-da-ink">
          {props => (
            <div className="relative flex items-center">
              <Search size={14} aria-hidden="true" className="pointer-events-none absolute left-3 text-da-ink-3" />
              <Input
                {...props}
                type="search"
                autoCorrect="off"
                autoCapitalize="none"
                spellCheck={false}
                className="pl-8"
                value={query}
                onChange={event => {
                  setQuery(event.target.value);
                  setCursors([undefined]);
                }}
                placeholder="搜索文章标题或标签"
              />
            </div>
          )}
        </Field>
        <div>
          <Select
            value={status}
            onValueChange={value => {
              setStatus(value);
              setCursors([undefined]);
            }}
          >
            <SelectTrigger
              aria-label="文章状态"
              onCompositionStart={() => {
                composing.current = true;
              }}
              onCompositionEnd={() => {
                composing.current = false;
              }}
              onKeyDownCapture={guardComposition}
            >
              <SelectValue />
            </SelectTrigger>
            <SelectContent
              onCompositionStart={() => {
                composing.current = true;
              }}
              onCompositionEnd={() => {
                composing.current = false;
              }}
              onKeyDownCapture={guardComposition}
              onEscapeKeyDown={event => {
                if (composing.current || isImeComposing(event)) event.preventDefault();
              }}
            >
              <SelectItem value="all">全部状态</SelectItem>
              <SelectItem value="published">已发布</SelectItem>
              <SelectItem value="unpublished">草稿</SelectItem>
              <SelectItem value="withdrawn">已撤回</SelectItem>
            </SelectContent>
          </Select>
        </div>
        <p className="da-tabular m-0 flex h-[36px] items-center rounded-full border-0 bg-da-well px-3 text-[12px] text-da-ink-2">
          {(hasLoadedOnce || (!loading && !error)) && `共 ${page.total} 篇 · `}第 {cursors.length} 页
          {loading && hasLoadedOnce && <Spinner label="正在读取博客文章" className="ms-1.5" />}
        </p>
      </search>
      {error && (
        <div className="mb-3.5">
          <InlineNotice tone="error">{error}</InlineNotice>
          <Button size="sm" variant="ghost" onClick={() => setRetry(value => value + 1)}>
            重试读取文章
          </Button>
        </div>
      )}
      {!hasLoadedOnce && !error ? (
        <LoadingPlaceholder list compact label="正在读取博客文章…" />
      ) : !hasLoadedOnce ? null : visible.length ? (
        <div
          className={cn(
            'da-glass-panel mb-4 overflow-hidden rounded-da-panel transition-opacity duration-(--da-dur-overlay)',
            (loading || !currentPage) && !error && 'opacity-60',
          )}
        >
          <ul className="m-0 list-none p-0" aria-label="博客文章">
            <AnimatePresence mode="popLayout" initial={false}>
              {visible.map(post => (
                <BlogPostRowMotion key={post.id}>
                  <div className="min-w-0 flex-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <h4 className="m-0 break-words text-[14px] font-semibold text-da-fg">{post.metadata.title}</h4>
                      <Badge tone={post.status === 'published' ? 'success' : 'neutral'}>
                        {post.status === 'published' ? '已发布' : post.status === 'withdrawn' ? '已撤回' : '草稿'}
                      </Badge>
                    </div>
                    <div className="mt-1.5 flex flex-wrap items-center gap-x-3.5 gap-y-1 text-[12px] text-da-fg-muted">
                      {post.slug && (
                        <span className="inline-flex items-center gap-1 break-all font-da-mono text-[11.5px] text-da-fg-faint">
                          <Link size={12} aria-hidden="true" />
                          <span>
                            /blog/{siteKey}/{post.slug}
                          </span>
                        </span>
                      )}
                      {post.publishedAt && (
                        <span className="text-[11.5px] text-da-fg-faint">
                          发布于{' '}
                          <time dateTime={post.publishedAt}>{new Date(post.publishedAt).toLocaleString('zh-CN')}</time>
                        </span>
                      )}
                      <span className="inline-flex items-center gap-1 text-[11.5px] text-da-fg-faint">
                        {post.sourceDocumentId ? (
                          <>
                            <FileText size={12} aria-hidden="true" />
                            <span>源文档保留</span>
                          </>
                        ) : (
                          <span>来源已删除</span>
                        )}
                      </span>
                    </div>
                    {post.metadata.tags.length > 0 && (
                      <div className="mt-2 flex flex-wrap gap-1.5">
                        {post.metadata.tags.map(tag => (
                          <span
                            key={tag.slug}
                            className="rounded-full border-0 bg-da-subtle px-2.5 py-0.5 text-[11px] text-da-fg-muted"
                          >
                            {tag.name}
                          </span>
                        ))}
                      </div>
                    )}
                  </div>
                  <div className="flex shrink-0 flex-wrap items-center gap-1.5">
                    {post.status === 'published' && origin && post.slug && (
                      <a
                        className={buttonVariants({ variant: 'ghost', size: 'sm' })}
                        target="_blank"
                        rel="noopener noreferrer"
                        href={`${origin}/blog/${siteKey}/${post.slug}`}
                      >
                        打开公开页面 <ExternalLink size={13} aria-hidden="true" />
                      </a>
                    )}
                    {post.sourceDocumentId && (
                      <a
                        href={`/documents/${post.sourceDocumentId}`}
                        className={buttonVariants({ variant: 'ghost', size: 'sm' })}
                      >
                        <FileText size={13} aria-hidden="true" /> 打开源页面
                      </a>
                    )}
                    {post.status === 'published' && (
                      <Button
                        variant="danger"
                        size="sm"
                        disabled={loading || busy || unknown}
                        onClick={() => onWithdraw(post)}
                      >
                        撤回
                      </Button>
                    )}
                  </div>
                </BlogPostRowMotion>
              ))}
            </AnimatePresence>
          </ul>
        </div>
      ) : (
        <div
          className={cn(
            'da-glass-panel mb-4 rounded-da-panel p-4 transition-opacity duration-(--da-dur-overlay)',
            (loading || !currentPage) && !error && 'opacity-60',
          )}
        >
          <EmptyState icon={<FileText size={24} />}>
            {query.trim() || status !== 'all'
              ? '没有符合筛选条件的文章。'
              : '打开文章，点击右上角的“发布”；窄屏下从页面操作菜单进入。'}
          </EmptyState>
        </div>
      )}
      <aside className="flex items-start gap-2.5 rounded-da-tile border-0 bg-da-well/55 p-4 text-[12.5px] text-da-ink-2 [&_p]:mt-1 [&_p]:mb-0">
        <ShieldCheck size={18} className="mt-0.5 shrink-0 text-da-amber" aria-hidden="true" />
        <div>
          <strong className="font-semibold text-da-ink">公开版本与知识库分开保存</strong>
          <p className="leading-relaxed">
            撤回会停止公开文章与媒体访问。知识库中的来源文档会保留，继续编辑后可再次预览发布。
          </p>
        </div>
      </aside>
      <nav className="mt-4 flex justify-end gap-2" aria-label="文章管理分页">
        <Button
          variant="ghost"
          size="sm"
          disabled={loading || busy || unknown || cursors.length === 1}
          onClick={() => setCursors(value => value.slice(0, -1))}
        >
          上一页
        </Button>
        <Button
          variant="ghost"
          size="sm"
          disabled={loading || busy || unknown || !!error || !page.nextCursor}
          onClick={() => setCursors(value => [...value, page.nextCursor!])}
        >
          下一页
        </Button>
      </nav>
    </div>
  );
}

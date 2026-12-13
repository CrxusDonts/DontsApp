import { cn } from '@dontsapp/ui/kit/cn';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Skeleton } from '@dontsapp/ui/kit/skeleton';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { Check, Copy, Maximize2, SlidersHorizontal, WrapText } from 'lucide-react';
import { type ReactNode, useEffect, useMemo, useRef, useState } from 'react';
import { HtmlPreview } from '../../html/html-preview';
import { Dialog, DialogContent, DialogHeader, DialogTitle } from '../designme/dialog';

const FULL_DOCUMENT_PATTERN = /<(?:!doctype|html)\b/i;

const INLINE_WIDGET_MOBILE_MAX_HEIGHT = 450;
const INLINE_WIDGET_DESKTOP_MAX_HEIGHT = 760;

export function isLikelyTruncatedWidgetHtml(source: string): boolean {
  const stripped = source
    .replace(/<!--[\s\S]*?-->/g, '')
    .replace(/<script\b[^>]*>[\s\S]*?<\/script\s*>/gi, '')
    .replace(/<style\b[^>]*>[\s\S]*?<\/style\s*>/gi, '');
  return /<(?:script|style)\b/i.test(stripped);
}

function readInlineWidgetMaxHeight(): number {
  if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') {
    return INLINE_WIDGET_DESKTOP_MAX_HEIGHT;
  }
  return window.matchMedia('(min-width: 640px)').matches
    ? INLINE_WIDGET_DESKTOP_MAX_HEIGHT
    : INLINE_WIDGET_MOBILE_MAX_HEIGHT;
}

function useInlineWidgetMaxHeight(): number {
  const [maxHeight, setMaxHeight] = useState(readInlineWidgetMaxHeight);

  useEffect(() => {
    if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') return;
    const mediaQuery = window.matchMedia('(min-width: 640px)');
    const sync = () =>
      setMaxHeight(mediaQuery.matches ? INLINE_WIDGET_DESKTOP_MAX_HEIGHT : INLINE_WIDGET_MOBILE_MAX_HEIGHT);
    sync();
    mediaQuery.addEventListener?.('change', sync);
    return () => {
      mediaQuery.removeEventListener?.('change', sync);
    };
  }, []);

  return maxHeight;
}

const WIDGET_FONT_SANS =
  '-apple-system,"SF Pro Text","SF Pro Display","PingFang SC","Hiragino Sans GB","Noto Sans SC",system-ui,sans-serif';
const WIDGET_FONT_MONO = '"JetBrains Mono",ui-monospace,SFMono-Regular,Menlo,Monaco,Consolas,monospace';

const LIGHT_THEME_VARS = {
  bg: '#f6f6f4',
  surface: '#fbfbfa',
  border: '#dcdcd8',
  fg: '#111113',
  muted: '#6e6e73',
  accent: '#b4791f',
  accentFg: '#ffffff',
  success: '#3f7d58',
  warning: '#b4791f',
  danger: '#c2452d',
} as const;

const DARK_THEME_VARS = {
  bg: '#141a22',
  surface: '#2a323e',
  border: '#424c58',
  fg: '#eef1f4',
  muted: '#bdc6d1',
  accent: '#e9b45c',
  accentFg: '#111113',
  success: '#82cea5',
  warning: '#e9b45c',
  danger: '#ff998a',
} as const;

function buildThemeStyleTag(isDark: boolean): string {
  const palette = isDark ? DARK_THEME_VARS : LIGHT_THEME_VARS;
  const css = [
    `:root{color-scheme:${isDark ? 'dark' : 'light'};`,
    `--da-bg:${palette.bg};`,
    `--da-surface:${palette.surface};`,
    `--da-border:${palette.border};`,
    `--da-fg:${palette.fg};`,
    `--da-muted:${palette.muted};`,
    `--da-accent:${palette.accent};`,
    `--da-accent-fg:${palette.accentFg};`,
    `--da-success:${palette.success};`,
    `--da-warning:${palette.warning};`,
    `--da-danger:${palette.danger};`,
    `--da-font-sans:${WIDGET_FONT_SANS};`,
    `--da-font-mono:${WIDGET_FONT_MONO};}`,
    'html,body{margin:0;padding:0;background:transparent;color:var(--da-fg);font-family:var(--da-font-sans);font-size:14px;line-height:1.5;box-sizing:border-box}',
    '*,*::before,*::after{box-sizing:border-box}',
  ].join('');
  return `<style data-dontsapp-theme>${css}</style>`;
}

export function buildThemedWidgetHtml(rawSource: string, isDark: boolean): string {
  const theme = isDark ? 'dark' : 'light';
  const styleTag = buildThemeStyleTag(isDark);

  if (!FULL_DOCUMENT_PATTERN.test(rawSource)) {
    return [
      '<!doctype html>',
      `<html data-theme="${theme}">`,
      '<head>',
      '<meta charset="utf-8">',
      '<meta name="viewport" content="width=device-width,initial-scale=1">',
      styleTag,
      '</head>',
      '<body>',
      rawSource,
      '</body>',
      '</html>',
    ].join('\n');
  }

  let html = rawSource.replace(/<html\b([^>]*)>/i, (_match, attrs: string) => {
    if (/\bdata-theme\s*=/i.test(attrs)) {
      const updated = attrs.replace(/\bdata-theme\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/i, `data-theme="${theme}"`);
      return `<html${updated}>`;
    }
    return `<html${attrs} data-theme="${theme}">`;
  });

  if (/<head\b[^>]*>/i.test(html)) {
    html = html.replace(/<head\b[^>]*>/i, match => `${match}\n${styleTag}`);
  } else if (/<html\b[^>]*>/i.test(html)) {
    html = html.replace(/<html\b[^>]*>/i, match => `${match}\n<head>${styleTag}</head>`);
  } else {
    html = `${styleTag}\n${html}`;
  }
  return html;
}

function readDocumentDarkTheme(): boolean {
  if (typeof document === 'undefined') return false;
  const root = document.documentElement;
  if (root.dataset.theme === 'dark') return true;
  if (root.dataset.theme === 'light') return false;
  if (root.classList.contains('dark')) return true;
  if (typeof window !== 'undefined' && typeof window.matchMedia === 'function') {
    return window.matchMedia('(prefers-color-scheme: dark)').matches;
  }
  return false;
}

function useDocumentDarkTheme(): boolean {
  const [isDark, setIsDark] = useState(readDocumentDarkTheme);

  useEffect(() => {
    if (typeof document === 'undefined') return;
    const sync = () => setIsDark(readDocumentDarkTheme());
    sync();

    const observer = typeof MutationObserver !== 'undefined' ? new MutationObserver(sync) : null;
    observer?.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ['data-theme', 'class'],
    });

    const mediaQuery =
      typeof window !== 'undefined' && typeof window.matchMedia === 'function'
        ? window.matchMedia('(prefers-color-scheme: dark)')
        : null;
    mediaQuery?.addEventListener?.('change', sync);

    return () => {
      observer?.disconnect();
      mediaQuery?.removeEventListener?.('change', sync);
    };
  }, []);

  return isDark;
}

function WidgetCopyButton({ text }: { text: string }) {
  const [copied, setCopied] = useState(false);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(
    () => () => {
      if (timer.current !== null) clearTimeout(timer.current);
    },
    [],
  );

  return (
    <button
      type="button"
      aria-label="复制代码"
      data-copied={copied ? 'true' : undefined}
      onClick={() => {
        if (timer.current !== null) {
          clearTimeout(timer.current);
          timer.current = null;
        }
        void navigator.clipboard
          ?.writeText(text)
          .then(() => {
            setCopied(true);
            timer.current = setTimeout(() => {
              setCopied(false);
              timer.current = null;
            }, 2000);
          })
          .catch(() => {
            setCopied(false);
          });
      }}
      className="inline-flex cursor-pointer items-center gap-1 rounded-full border-0 bg-transparent px-2.5 py-1 text-[11.5px] text-da-ink-2 transition-colors hover:bg-da-well hover:text-da-ink focus-visible:outline-2 focus-visible:outline-da-amber data-[copied=true]:bg-da-success-tint data-[copied=true]:text-da-success [&_svg]:size-3"
    >
      {copied ? <Check aria-hidden /> : <Copy aria-hidden />}
      <span>{copied ? '已复制' : '复制'}</span>
    </button>
  );
}

export function InlineWidgetBlock({
  code,
  isStreaming = false,
  children,
}: {
  code: string;
  isStreaming?: boolean | undefined;
  children?: ReactNode;
}) {
  const hasContent = code.trim().length > 0;
  const isTruncated = !isStreaming && hasContent && isLikelyTruncatedWidgetHtml(code);
  const [view, setView] = useState<'preview' | 'source'>('preview');
  const [wrapped, setWrapped] = useState(false);
  const [expanded, setExpanded] = useState(false);
  const isDark = useDocumentDarkTheme();
  const inlineMaxHeight = useInlineWidgetMaxHeight();

  const themedHtml = useMemo(
    () => (isStreaming || !hasContent || isTruncated ? '' : buildThemedWidgetHtml(code, isDark)),
    [code, isDark, isStreaming, hasContent, isTruncated],
  );

  const canExpand = !isStreaming && hasContent && !isTruncated;

  return (
    <>
      <div
        data-block-variant="dontsapp-widget"
        className="dm-panel my-3.5 min-w-0 max-w-full overflow-hidden text-da-ink"
      >
        <div className="flex min-h-10 flex-wrap items-center justify-between gap-2 border-b-[0.5px] border-da-hairline bg-da-well/50 px-4 py-1.5 text-[11.5px] text-da-ink-2">
          <span className="inline-flex min-w-0 items-center gap-1.5">
            <SlidersHorizontal aria-hidden className="size-3.5 shrink-0 text-da-ink-2" />
            <span className="truncate font-semibold text-da-ink">交互微件</span>
            <span className="hidden rounded-full bg-da-well px-2 py-0.5 font-da-mono text-[10.5px] text-da-ink-2 sm:inline-block">
              dontsapp-widget
            </span>
          </span>
          <div className="flex shrink-0 items-center gap-1.5">
            <Segmented
              size="sm"
              aria-label="交互微件显示方式"
              value={view}
              options={[
                { value: 'preview', label: '预览' },
                { value: 'source', label: '源码' },
              ]}
              onValueChange={setView}
            />
            {view === 'source' && (
              <button
                type="button"
                aria-label="自动换行"
                aria-pressed={wrapped}
                title="超长行按代码块宽度折行，不改变内容"
                onClick={() => setWrapped(value => !value)}
                className="inline-flex cursor-pointer items-center gap-1 rounded-full border-0 bg-transparent px-2.5 py-1 text-[11.5px] text-da-ink-2 transition-colors hover:bg-da-well hover:text-da-ink focus-visible:outline-2 focus-visible:outline-da-amber aria-pressed:bg-da-well aria-pressed:text-da-ink [&_svg]:size-3"
              >
                <WrapText aria-hidden />
                <span>自动换行</span>
              </button>
            )}
            <WidgetCopyButton text={code} />
            <button
              type="button"
              aria-label="全屏查看交互微件"
              disabled={!canExpand}
              onClick={() => setExpanded(true)}
              className="inline-flex cursor-pointer items-center gap-1 rounded-full border-0 bg-transparent px-2 py-1 text-[11.5px] text-da-ink-2 transition-colors hover:bg-da-well hover:text-da-ink focus-visible:outline-2 focus-visible:outline-da-amber disabled:pointer-events-none disabled:opacity-40 [&_svg]:size-3"
            >
              <Maximize2 aria-hidden />
              <span className="sr-only">全屏查看</span>
            </button>
          </div>
        </div>

        <div
          hidden={view !== 'preview'}
          aria-hidden={view !== 'preview' || undefined}
          className={!isStreaming && hasContent && !isTruncated ? undefined : 'p-2.5'}
        >
          {isStreaming ? (
            <div
              role="status"
              aria-busy="true"
              className="flex min-h-36 flex-col items-center justify-center gap-3 rounded-da-tile bg-da-well/55 p-5 text-[13px] text-da-ink-2"
            >
              <div className="flex items-center gap-2.5" aria-hidden="true">
                <Skeleton className="h-7 w-24 rounded-full bg-da-well" />
                <Skeleton className="h-7 w-16 rounded-full bg-da-well" />
              </div>
              <span className="inline-flex items-center gap-1.5 text-xs text-da-ink-3">
                <Spinner className="size-3" />
                正在生成交互微件…
              </span>
            </div>
          ) : isTruncated ? (
            <div
              role="status"
              data-widget-status="truncated"
              className="flex min-h-32 flex-col items-center justify-center gap-2 rounded-da-tile border-[0.5px] border-da-hairline bg-da-well/55 p-5 text-center text-[13px] text-da-ink-2"
            >
              <span className="font-medium text-da-ink">交互微件内容未完整输出（可能被截断）</span>
              <span className="text-xs text-da-ink-3">
                源码中的样式或脚本标签未闭合，可切换至「源码」查看或重新生成。
              </span>
            </div>
          ) : hasContent ? (
            <div data-widget-viewport className="max-h-[450px] overflow-auto sm:max-h-[760px]">
              <HtmlPreview
                source={themedHtml}
                externalResources={false}
                title="交互微件"
                autoHeight
                height={320}
                maxHeight={inlineMaxHeight}
                frameless
                active={view === 'preview'}
              />
            </div>
          ) : (
            <div className="flex min-h-24 items-center justify-center rounded-da-tile bg-da-well/40 p-4 text-xs text-da-ink-3">
              暂无微件内容
            </div>
          )}
        </div>

        <pre
          hidden={view !== 'source'}
          aria-hidden={view !== 'source' || undefined}
          data-wrapped={wrapped ? 'true' : 'false'}
          className={cn(
            'm-0 px-4 py-3.5 font-da-mono text-[13px] leading-[1.68] text-da-fg [&_code]:font-da-mono',
            wrapped
              ? 'overflow-x-hidden whitespace-pre-wrap break-words [overflow-wrap:anywhere] [&_code]:whitespace-pre-wrap [&_code]:break-words [&_code]:[overflow-wrap:anywhere]'
              : 'overflow-x-auto whitespace-pre [&_code]:whitespace-pre',
          )}
        >
          {children ?? <code>{code}</code>}
        </pre>
      </div>

      {expanded && canExpand && (
        <Dialog open onOpenChange={setExpanded}>
          <DialogContent size="xl" aria-describedby={undefined} className="gap-3 p-5">
            <DialogHeader>
              <DialogTitle className="inline-flex items-center gap-2 text-[15px]">
                <SlidersHorizontal aria-hidden className="size-4 text-da-ink-2" />
                交互微件
              </DialogTitle>
            </DialogHeader>
            <div className="min-h-0 flex-1 overflow-hidden">
              <HtmlPreview source={themedHtml} externalResources={false} title="交互微件（全屏）" height="72vh" />
            </div>
          </DialogContent>
        </Dialog>
      )}
    </>
  );
}

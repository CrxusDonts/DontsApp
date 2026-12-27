import { buildHtmlRuntime } from '@dontsapp/editor/browser/html-runtime';
import { Button } from '@dontsapp/ui/kit/button';
import { Popover, PopoverContent, PopoverTrigger } from '@dontsapp/ui/kit/popover';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Skeleton } from '@dontsapp/ui/kit/skeleton';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { Switch } from '@dontsapp/ui/kit/switch';
import { AlertCircle, Code2, RotateCw, Settings2, ShieldCheck } from 'lucide-react';
import { type ReactNode, useEffect, useId, useMemo, useRef, useState } from 'react';
import { getPlatform } from '../../../../platform/runtime';
import { HtmlPreview } from '../../../html/html-preview';
import { buildThemedWidgetHtml, useDocumentDarkTheme } from '../../designme/html-theme';
import type { ArtifactViewMode } from '../workspace-types';
import { CodeTextPreview } from './code-text-preview';

const PREVIEW_TIMEOUT_MS = 12_000;

export function HtmlArtifactPreview({
  source,
  title,
  fileName,
  headerMeta,
  viewMode,
  onViewModeChange,
}: {
  source: string;
  title: string;
  fileName: string;
  headerMeta?: ReactNode;
  viewMode?: ArtifactViewMode | undefined;
  onViewModeChange?: ((mode: ArtifactViewMode) => void) | undefined;
}) {
  const [internalMode, setInternalMode] = useState<ArtifactViewMode>('preview');
  const [allowExternal, setAllowExternal] = useState(true);
  const [attempt, setAttempt] = useState(0);
  const [frameStatus, setFrameStatus] = useState<'loading' | 'ready' | 'error' | 'timeout'>('loading');
  const resourceSwitchId = useId();
  const hostRef = useRef<HTMLDivElement>(null);
  const isDark = useDocumentDarkTheme();

  const isControlled = viewMode !== undefined;
  const mode = isControlled ? viewMode : internalMode;
  const setMode = (next: ArtifactViewMode) => {
    if (!isControlled) setInternalMode(next);
    onViewModeChange?.(next);
  };

  const hasContent = source.trim().length > 0;
  const { externalOrigins: detectedOrigins, hasAuthorStyles } = useMemo(() => {
    try {
      const origin = typeof location !== 'undefined' ? location.origin : '';
      const { externalOrigins, hasAuthorStyles } = buildHtmlRuntime(source, {
        externalResources: false,
        instanceId: 'inspect',
        excludedOrigins: [origin, getPlatform().apiOrigin].filter(Boolean),
      });
      return { externalOrigins, hasAuthorStyles };
    } catch {
      return { externalOrigins: [], hasAuthorStyles: true };
    }
  }, [source]);
  // Styled files own their canvas, typography and media queries. Keeping the
  // source stable lets the existing frame react to a theme switch in place.
  const previewSource = useMemo(
    () => (hasAuthorStyles || !hasContent ? source : buildThemedWidgetHtml(source, isDark)),
    [hasAuthorStyles, hasContent, isDark, source],
  );

  useEffect(() => {
    if (!hasContent || mode !== 'preview') return;
    setFrameStatus('loading');
    const timeout = window.setTimeout(() => {
      setFrameStatus(current => (current === 'loading' ? 'timeout' : current));
    }, PREVIEW_TIMEOUT_MS);
    const onMessage = (event: MessageEvent) => {
      const iframe = hostRef.current?.querySelector('iframe');
      if (!iframe || event.source !== iframe.contentWindow) return;
      if (event.data?.type !== 'dontsapp-html-status') return;
      if (event.data.status === 'ready') {
        setFrameStatus('ready');
      } else if (event.data.status === 'error') {
        setFrameStatus(current => (current === 'ready' ? current : 'error'));
      }
    };
    window.addEventListener('message', onMessage);
    return () => {
      window.clearTimeout(timeout);
      window.removeEventListener('message', onMessage);
    };
  }, [allowExternal, attempt, hasContent, mode, previewSource]);

  const showTopBar = !isControlled || !!headerMeta || (mode === 'preview' && detectedOrigins.length > 0);

  return (
    <div className="flex min-h-0 min-w-0 flex-1 flex-col gap-2">
      {showTopBar && (
        <div className="flex min-w-0 flex-wrap items-center justify-between gap-x-3 gap-y-1">
          <div className="flex min-w-0 flex-1 flex-wrap items-center gap-2 text-xs text-da-fg-muted">
            {headerMeta}
            {mode === 'preview' && (
              <span className="inline-flex items-center gap-1 text-[11px] text-da-fg-faint">
                <ShieldCheck aria-hidden className="size-3" />
                隔离预览
              </span>
            )}
          </div>
          <div className="flex shrink-0 flex-wrap items-center gap-2">
            {mode === 'preview' && detectedOrigins.length > 0 && (
              <Popover>
                <PopoverTrigger asChild>
                  <Button variant="ghost" size="sm" className="pointer-coarse:min-h-11">
                    <Settings2 aria-hidden />
                    预览设置
                  </Button>
                </PopoverTrigger>
                <PopoverContent
                  align="end"
                  aria-label="预览设置"
                  className="designme-agent bg-da-glass-solid rounded-da-tile flex w-auto items-center gap-3 p-4 text-sm"
                >
                  <label htmlFor={resourceSwitchId} title={`此文件引用了 ${detectedOrigins.length} 个外部来源`}>
                    加载外部资源
                  </label>
                  <Switch id={resourceSwitchId} checked={allowExternal} onCheckedChange={setAllowExternal} />
                </PopoverContent>
              </Popover>
            )}
            {!isControlled && (
              <Segmented
                aria-label="HTML 显示方式"
                size="sm"
                value={mode}
                onValueChange={setMode}
                options={[
                  { value: 'preview', label: '预览' },
                  { value: 'source', label: '源码' },
                ]}
              />
            )}
          </div>
        </div>
      )}

      <div
        data-theme={isDark ? 'dark' : 'light'}
        className={
          mode === 'preview'
            ? 'dm-inset relative min-h-[420px] min-w-0 flex-1 overflow-hidden rounded-da-hero-panel bg-da-reading-surface-solid'
            : 'hidden'
        }
      >
        {!hasContent ? (
          <div
            role="status"
            className="flex h-full min-h-[420px] flex-col items-center justify-center gap-3 p-6 text-center"
          >
            <Code2 aria-hidden className="size-7 text-da-ink-3" />
            <div className="space-y-1">
              <p className="m-0 text-sm font-medium text-da-ink">HTML 内容为空</p>
              <p className="m-0 text-xs text-da-ink-2">当前产物暂无可渲染的界面内容，可切换至「源码」查看。</p>
            </div>
            <Button size="sm" variant="secondary" onClick={() => setMode('source')}>
              查看源码
            </Button>
          </div>
        ) : (
          <>
            <div ref={hostRef} className="absolute inset-0">
              <HtmlPreview
                key={attempt}
                source={previewSource}
                externalResources={allowExternal}
                title={title || fileName}
                height="100%"
                frameless
                active={mode === 'preview'}
              />
            </div>

            {frameStatus === 'loading' && (
              <div
                role="status"
                aria-label="正在加载 HTML 预览"
                data-html-preview-state="loading"
                className="pointer-events-none absolute inset-0 z-10 flex flex-col justify-between bg-da-reading-surface-solid/95 p-5"
              >
                <div className="space-y-3">
                  <Skeleton className="h-4 w-1/3 rounded-full bg-da-well" />
                  <Skeleton className="h-24 w-full rounded-da-tile bg-da-well/80" />
                  <div className="grid grid-cols-2 gap-3">
                    <Skeleton className="h-16 rounded-da-tile bg-da-well/75" />
                    <Skeleton className="h-16 rounded-da-tile bg-da-well/75" />
                  </div>
                </div>
                <div className="inline-flex items-center gap-2 self-center rounded-da-ribbon bg-da-well/80 px-3.5 py-1.5 text-xs text-da-ink-2">
                  <Spinner className="size-3.5" />
                  <span>正在初始化交互预览…</span>
                </div>
              </div>
            )}

            {(frameStatus === 'error' || frameStatus === 'timeout') && (
              <div
                role="alert"
                data-html-preview-state={frameStatus}
                className="absolute inset-0 z-10 flex flex-col items-center justify-center gap-3 bg-da-reading-surface-solid/95 p-6 text-center"
              >
                <AlertCircle aria-hidden className="size-7 text-da-danger" />
                <div className="space-y-1">
                  <p className="m-0 text-sm font-medium text-da-ink">
                    {frameStatus === 'timeout' ? 'HTML 预览加载超时' : 'HTML 预览渲染失败'}
                  </p>
                  <p className="m-0 text-xs text-da-ink-2">
                    {frameStatus === 'timeout'
                      ? '页面脚本长时间未响应，可重新运行或查看源码。'
                      : '脚本执行出现异常，可尝试重新运行或切换至源码查看。'}
                  </p>
                </div>
                <div className="flex flex-wrap items-center justify-center gap-2">
                  <Button
                    size="sm"
                    variant="secondary"
                    onClick={() => {
                      setFrameStatus('loading');
                      setAttempt(value => value + 1);
                    }}
                  >
                    <RotateCw aria-hidden className="size-3.5" />
                    重新运行
                  </Button>
                  <Button size="sm" variant="ghost" onClick={() => setMode('source')}>
                    查看源码
                  </Button>
                </div>
              </div>
            )}
          </>
        )}
      </div>
      {mode === 'source' && <CodeTextPreview text={source} fileName={fileName} languageHint="html" />}
    </div>
  );
}

import { cn } from '@dontsapp/ui/kit/cn';
import { ArrowLeftIcon, DownloadIcon, Maximize2Icon, Minimize2Icon, XIcon } from 'lucide-react';
import * as React from 'react';

type ArtifactProps = Omit<React.ComponentProps<'section'>, 'title'> & {
  title: React.ReactNode;
  /** Kind shown as a label, e.g. "Document", "React component", "Chart". */
  kind?: string;
  compact?: boolean;
  onClose?: () => void;
  onDownload?: () => void;
  /** Extra header actions. */
  actions?: React.ReactNode;
  /** Optional primary header navigation row (used on desktop split panes to keep two compact rows). */
  headerBar?: React.ReactNode;
};

/**
 * Something an agent made (a document, a component, a chart) shown in its own panel beside the chat, with a header
 * of actions and a full-screen toggle.
 */
function Artifact({
  title,
  kind,
  compact = false,
  onClose,
  onDownload,
  actions,
  headerBar,
  className,
  children,
  ...props
}: ArtifactProps) {
  const panelRef = React.useRef<HTMLElement | null>(null);
  const [full, setFull] = React.useState(false);
  const [error, setError] = React.useState(false);
  React.useEffect(() => {
    const changed = () => setFull(document.fullscreenElement === panelRef.current);
    document.addEventListener('fullscreenchange', changed);
    return () => document.removeEventListener('fullscreenchange', changed);
  }, []);
  async function toggleFullscreen() {
    try {
      if (full) await document.exitFullscreen();
      else await panelRef.current?.requestFullscreen();
      setError(false);
    } catch {
      setError(true);
    }
  }
  const btn =
    'grid size-7 cursor-pointer place-items-center rounded-full text-da-ink-2 outline-none transition-[background-color,color,scale] duration-(--da-dur-fast) hover:bg-da-well hover:text-da-ink focus-visible:ring-[3px] focus-visible:ring-da-ring motion-safe:active:scale-[0.97] [&_svg]:size-3.5';
  return (
    <section
      ref={panelRef}
      data-slot="artifact"
      data-fullscreen={full || undefined}
      className={cn(
        'designme-agent da-reading-sheet flex min-h-0 flex-col overflow-hidden rounded-da-panel text-da-ink',
        className,
        full && 'size-full rounded-none bg-da-canvas',
      )}
      {...props}
    >
      {!compact && headerBar ? (
        <>
          <header className="flex min-h-10 min-w-0 shrink-0 items-center justify-between gap-2 border-b-[0.5px] border-da-hairline px-3.5 py-1.5">
            <div className="min-w-0 flex-1 overflow-x-auto [-ms-overflow-style:none] [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
              {headerBar}
            </div>
            <div className="flex shrink-0 items-center gap-1">
              {onDownload && (
                <button type="button" aria-label="下载" onClick={onDownload} className={btn}>
                  <DownloadIcon />
                </button>
              )}
              {document.fullscreenEnabled && (
                <button
                  type="button"
                  aria-label={full ? '退出全屏' : '全屏预览'}
                  onClick={() => void toggleFullscreen()}
                  className={btn}
                >
                  {full ? <Minimize2Icon /> : <Maximize2Icon />}
                </button>
              )}
              {onClose && (
                <button type="button" aria-label="关闭产物预览" onClick={onClose} className={btn}>
                  <XIcon />
                </button>
              )}
            </div>
          </header>
          <div
            data-slot="artifact-toolbar"
            className="flex min-h-10 min-w-0 shrink-0 items-center justify-between gap-2 border-b-[0.5px] border-da-hairline px-3.5 py-1.5"
          >
            <div className="min-w-0 flex-1">
              {kind && <span className="dm-label block">{kind}</span>}
              <div className="min-w-0 text-sm font-medium">{title}</div>
            </div>
            {actions ? <div className="flex shrink-0 items-center gap-1">{actions}</div> : null}
          </div>
        </>
      ) : (
        <header
          className={cn(
            'flex min-w-0 shrink-0 flex-wrap items-center gap-2 border-b-[0.5px] border-da-hairline px-3.5 py-2.5',
            compact && 'flex-nowrap px-2 py-1.5',
          )}
        >
          {compact && onClose && (
            <button
              type="button"
              aria-label="返回对话"
              onClick={onClose}
              className={cn(btn, 'size-11 shrink-0 text-foreground')}
            >
              <ArrowLeftIcon aria-hidden />
            </button>
          )}
          <div className={cn('grid min-w-40 grid-cols-1 flex-1', compact && 'min-w-0')}>
            {kind && <span className="dm-label">{kind}</span>}
            <div className="min-w-0 text-sm font-medium">{title}</div>
          </div>
          {actions}
          {onDownload && (
            <button type="button" aria-label="下载" onClick={onDownload} className={btn}>
              <DownloadIcon />
            </button>
          )}
          {!compact && document.fullscreenEnabled && (
            <button
              type="button"
              aria-label={full ? '退出全屏' : '全屏预览'}
              onClick={() => void toggleFullscreen()}
              className={btn}
            >
              {full ? <Minimize2Icon /> : <Maximize2Icon />}
            </button>
          )}
          {!compact && onClose && (
            <button type="button" aria-label="关闭产物预览" onClick={onClose} className={btn}>
              <XIcon />
            </button>
          )}
        </header>
      )}
      {error && <p role="status">此窗口暂时无法切换全屏。</p>}
      <div className="flex min-h-0 min-w-0 flex-1 flex-col overflow-auto">{children}</div>
    </section>
  );
}

export type { ArtifactProps };
export { Artifact };

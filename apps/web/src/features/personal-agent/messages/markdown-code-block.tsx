import { cn } from '@dontsapp/ui/kit/cn';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Skeleton } from '@dontsapp/ui/kit/skeleton';
import {
  BarChart3,
  Check,
  Copy,
  Gauge,
  GitCommitHorizontal,
  LayoutGrid,
  Network,
  Workflow,
  WrapText,
} from 'lucide-react';
import {
  type ComponentProps,
  createContext,
  isValidElement,
  type ReactNode,
  useContext,
  useEffect,
  useRef,
  useState,
} from 'react';
import { useCopyState } from '../../../ui/copy-text';
import { downloadFile } from '../../../ui/download-file';
import { MermaidPreview } from '../../editor/node-views/mermaid-preview';
import { isDontsAppRichBlockLanguage, RichBlockView, richBlockKindLabel } from '../../rich-blocks';
import { CodeBlock } from '../designme/code-block';
import { InlineWidgetBlock } from './inline-widget-block';
import { INTERACTIVE_ANSWER_LANGUAGE } from './interactive-answer';

const DEFAULT_WRAP_LANGUAGES = new Set(['', 'markdown', 'md', 'text', 'txt', 'plaintext', 'plain', 'prompt']);

export const MarkdownStreamingContext = createContext(false);

function extractCodeText(node: ReactNode): string {
  if (typeof node === 'string' || typeof node === 'number') return String(node);
  if (Array.isArray(node)) return node.map(extractCodeText).join('');
  if (isValidElement<{ children?: ReactNode }>(node)) return extractCodeText(node.props.children);
  return '';
}

function richBlockIcon(language: string) {
  switch (language) {
    case 'dontsapp-chart':
      return BarChart3;
    case 'dontsapp-metrics':
      return Gauge;
    case 'dontsapp-timeline':
      return GitCommitHorizontal;
    case 'dontsapp-tabs':
      return LayoutGrid;
    case 'dontsapp-mindmap':
      return Network;
    default:
      return LayoutGrid;
  }
}

function CopyCodeButton({ text }: { text: string }) {
  const { copy, state } = useCopyState();
  const copied = state === 'copied';
  return (
    <button
      type="button"
      aria-label="复制代码"
      data-copied={copied ? 'true' : undefined}
      onClick={() => void copy(text)}
      className="inline-flex cursor-pointer items-center gap-1 rounded-full border-0 bg-transparent px-2.5 py-1 text-[11.5px] text-da-ink-2 transition-colors hover:bg-da-well hover:text-da-ink focus-visible:outline-2 focus-visible:outline-da-accent data-[copied=true]:bg-da-success-tint data-[copied=true]:text-da-success [&_svg]:size-3"
    >
      {copied ? <Check aria-hidden /> : <Copy aria-hidden />}
      <span>{copied ? '已复制' : state === 'error' ? '复制失败，请重试' : '复制'}</span>
    </button>
  );
}

function InteractiveVisualCodeCard({
  variant,
  title,
  badge,
  icon: Icon,
  previewLabel,
  toggleAriaLabel,
  rawCode,
  children,
  renderPreview,
}: {
  variant: string;
  title: string;
  badge?: string | undefined;
  icon: typeof Workflow;
  previewLabel: string;
  toggleAriaLabel: string;
  rawCode: string;
  children: ReactNode;
  renderPreview: (active: boolean) => ReactNode;
}) {
  const hasContent = rawCode.trim().length > 0;
  const [view, setView] = useState<'preview' | 'source'>(() => (hasContent ? 'preview' : 'source'));
  const [previewVisited, setPreviewVisited] = useState(() => view === 'preview');
  const userToggledView = useRef(false);
  const [wrapped, setWrapped] = useState(false);

  useEffect(() => {
    if (!userToggledView.current) {
      setView(hasContent ? 'preview' : 'source');
    }
  }, [hasContent]);

  useEffect(() => {
    if (view === 'preview') setPreviewVisited(true);
  }, [view]);

  const previewMounted = view === 'preview' || previewVisited;

  return (
    <div data-block-variant={variant} className="dm-panel my-3.5 min-w-0 max-w-full overflow-hidden text-da-ink">
      <div className="flex min-h-10 flex-wrap items-center justify-between gap-2 border-b-[0.5px] border-da-hairline bg-da-well/50 px-4 py-1.5 text-[11.5px] text-da-ink-2">
        <span className="inline-flex min-w-0 items-center gap-1.5">
          <Icon aria-hidden className="size-3.5 shrink-0 text-da-ink-2" />
          <span className="truncate font-semibold text-da-ink">{title}</span>
          {badge && (
            <span className="hidden rounded-da-ribbon bg-da-well px-2 py-0.5 font-da-mono text-[10.5px] text-da-ink-2 sm:inline-block">
              {badge}
            </span>
          )}
        </span>
        <div className="flex shrink-0 items-center gap-1.5">
          <Segmented
            size="sm"
            aria-label={toggleAriaLabel}
            value={view}
            options={[
              { value: 'preview', label: previewLabel },
              { value: 'source', label: '源码' },
            ]}
            onValueChange={next => {
              userToggledView.current = true;
              setView(next);
            }}
          />
          {view === 'source' && (
            <button
              type="button"
              aria-label="自动换行"
              aria-pressed={wrapped}
              title="超长行按代码块宽度折行，不改变内容"
              onClick={() => setWrapped(value => !value)}
              className="inline-flex cursor-pointer items-center gap-1 rounded-full border-0 bg-transparent px-2.5 py-1 text-[11.5px] text-da-ink-2 transition-colors hover:bg-da-well hover:text-da-ink focus-visible:outline-2 focus-visible:outline-da-accent aria-pressed:bg-da-well aria-pressed:text-da-ink [&_svg]:size-3"
            >
              <WrapText aria-hidden />
              <span>自动换行</span>
            </button>
          )}
          <CopyCodeButton text={rawCode} />
        </div>
      </div>

      {previewMounted && (
        <div hidden={view !== 'preview'} aria-hidden={view !== 'preview' || undefined} className="p-2.5">
          {renderPreview(view === 'preview')}
        </div>
      )}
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
        {children}
      </pre>
    </div>
  );
}

export function MarkdownCodeBlock({ children }: ComponentProps<'pre'>) {
  const streaming = useContext(MarkdownStreamingContext);
  const codeElement = isValidElement<{ className?: string; children?: ReactNode }>(children) ? children : null;
  const className = codeElement?.props.className ?? '';
  const language = /(?:^|\s)language-(\S+)/i.exec(className)?.[1] ?? '';
  const normalizedLanguage = language.toLowerCase();
  const isProse = DEFAULT_WRAP_LANGUAGES.has(normalizedLanguage);
  const rawCode = extractCodeText(codeElement ? codeElement.props.children : children).replace(/\n$/, '');

  if (normalizedLanguage === INTERACTIVE_ANSWER_LANGUAGE) return null;

  if (normalizedLanguage === 'mermaid') {
    return (
      <InteractiveVisualCodeCard
        variant="mermaid"
        title="mermaid"
        icon={Workflow}
        previewLabel="图表"
        toggleAriaLabel="Mermaid 显示方式"
        rawCode={rawCode}
        renderPreview={active =>
          streaming ? (
            <div
              role="status"
              aria-busy="true"
              className="flex min-h-32 flex-col items-center justify-center gap-3 rounded-da-tile bg-da-well/55 p-5 text-[13px] text-da-ink-2"
            >
              <div className="flex items-center gap-3" aria-hidden="true">
                <Skeleton className="h-8 w-20 rounded-da-ribbon bg-da-well" />
                <Skeleton className="h-0.5 w-6 rounded-full bg-da-hairline" />
                <Skeleton className="h-8 w-24 rounded-da-ribbon bg-da-well" />
              </div>
              <span className="text-xs text-da-ink-3">正在生成 Mermaid 图表…</span>
            </div>
          ) : (
            <MermaidPreview source={rawCode} active={active} />
          )
        }
      >
        {children}
      </InteractiveVisualCodeCard>
    );
  }

  if (normalizedLanguage === 'dontsapp-widget') {
    return (
      <InlineWidgetBlock code={rawCode} isStreaming={streaming}>
        {children}
      </InlineWidgetBlock>
    );
  }

  if (isDontsAppRichBlockLanguage(normalizedLanguage)) {
    const kindLabel = richBlockKindLabel(normalizedLanguage);
    return (
      <InteractiveVisualCodeCard
        variant={normalizedLanguage}
        title={kindLabel}
        badge={normalizedLanguage}
        icon={richBlockIcon(normalizedLanguage)}
        previewLabel="视图"
        toggleAriaLabel={`${kindLabel}显示方式`}
        rawCode={rawCode}
        renderPreview={() => (
          <RichBlockView
            language={normalizedLanguage}
            source={rawCode}
            streaming={streaming}
            compact={normalizedLanguage === 'dontsapp-mindmap'}
          />
        )}
      >
        {children}
      </InteractiveVisualCodeCard>
    );
  }

  return (
    <CodeBlock
      key={normalizedLanguage}
      className="my-3 max-w-full"
      data-block-variant={isProse ? 'prose' : 'code'}
      defaultWrap={isProse}
      code={rawCode}
      onDownloadText={
        !streaming && rawCode.trim()
          ? () => downloadFile(rawCode, ['markdown', 'md'].includes(normalizedLanguage) ? '回答.md' : '代码.txt')
          : undefined
      }
      language={language || '纯文本'}
      showLineNumbers={!isProse}
    />
  );
}

import { cn } from '@dontsapp/ui/kit/cn';
import { Check, CodeXml, Copy, Download, WrapText } from 'lucide-react';
import { type ComponentProps, type ReactNode, useState } from 'react';
import { useCopyState } from '../../../ui/copy-text';

type CodeBlockProps = Omit<ComponentProps<'div'>, 'children'> & {
  code: string;
  formatted?: ReactNode;
  label?: string;
  language?: string;
  filename?: string;
  showLineNumbers?: boolean;
  defaultWrap?: boolean;
  onDownloadText?: (() => void) | undefined;
};

const action =
  'grid size-7 shrink-0 cursor-pointer place-items-center rounded-full text-da-code-muted transition-colors hover:bg-da-hover hover:text-da-code-fg focus-visible:ring-2 focus-visible:ring-da-ring aria-pressed:bg-da-accent-soft aria-pressed:text-da-accent-fg [&_svg]:size-3.5';

export function CodeBlock({
  code,
  formatted,
  label,
  language,
  filename,
  showLineNumbers = true,
  defaultWrap = false,
  onDownloadText,
  className,
  ...props
}: CodeBlockProps) {
  const [wrap, setWrap] = useState(defaultWrap);
  const { copy, state } = useCopyState();
  return (
    <div
      data-slot="code-block"
      className={cn(
        'min-w-0 max-w-full overflow-hidden rounded-(--dm-r-card) border border-da-hairline bg-da-code-bg text-sm text-da-code-fg',
        className,
      )}
      {...props}
    >
      <div className="sticky top-0 flex min-w-0 items-center gap-2 border-b border-da-hairline bg-da-code-head px-4 py-2.5 text-[12.5px] text-da-code-muted">
        <CodeXml aria-hidden className="size-4 shrink-0" />
        {filename && <span className="min-w-0 truncate text-da-code-fg">{filename}</span>}
        {language && <span className="truncate">{language}</span>}
        <div className="ms-auto flex items-center gap-px rounded-full bg-da-surface p-[3px] shadow-(--dm-shadow)">
          <button
            type="button"
            aria-label="自动换行"
            aria-pressed={wrap}
            onClick={() => setWrap(!wrap)}
            className={action}
          >
            <WrapText />
          </button>
          {onDownloadText && (
            <button type="button" aria-label="下载到本地" onClick={onDownloadText} className={action}>
              <Download />
            </button>
          )}
          <button
            type="button"
            aria-label={state === 'copied' ? '已复制' : '复制代码'}
            onClick={() => void copy(code)}
            className={action}
          >
            {state === 'copied' ? <Check className="text-da-success" /> : <Copy />}
          </button>
        </div>
      </div>
      {state === 'error' && (
        <span role="status" className="px-4 text-xs text-da-danger">
          复制失败，请重试。
        </span>
      )}
      <pre
        data-wrapped={wrap}
        aria-label={label}
        tabIndex={0}
        className={cn(
          'm-0 overflow-x-auto px-4 py-3 font-mono text-xs leading-[1.8] focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-da-ring',
          wrap && 'whitespace-pre-wrap [overflow-wrap:anywhere]',
        )}
      >
        <code>
          {formatted ??
            (showLineNumbers
              ? code
                  .replace(/\n$/, '')
                  .split('\n')
                  .map((line, index) => (
                    <span key={index} className="block ps-9 -indent-9">
                      <span
                        aria-hidden
                        className="inline-block w-9 pe-3 text-right indent-0 text-da-code-muted tabular-nums select-none"
                      >
                        {index + 1}
                      </span>
                      {line || ' '}
                    </span>
                  ))
              : code)}
        </code>
      </pre>
    </div>
  );
}

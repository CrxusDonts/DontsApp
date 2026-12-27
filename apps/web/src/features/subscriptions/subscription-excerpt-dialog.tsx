import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Textarea } from '@dontsapp/ui/kit/textarea';
import { Check, Scissors } from 'lucide-react';
import { Toolbar } from 'radix-ui';
import { useCallback, useMemo, useState } from 'react';
import { InlineNotice } from '../../ui/inline-notice';
import { SubscriptionDialog } from './subscription-dialog';
import {
  leadingMarkdownExcerpt,
  selectedMarkdownExcerpt,
  splitMarkdownParagraphs,
  subscriptionExcerptLength,
  validSubscriptionExcerpt,
} from './subscription-reading-session';

const EXCERPT_LIMIT = 20_000;

export function SubscriptionExcerptDialog({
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
  const paragraphs = useMemo(() => splitMarkdownParagraphs(markdown), [markdown]);
  const [mode, setMode] = useState<'paragraphs' | 'raw'>('raw');
  const [rangeStart, setRangeStart] = useState<number | undefined>(undefined);
  const [rangeEnd, setRangeEnd] = useState<number | undefined>(undefined);
  const [rawSelection, setRawSelection] = useState('');

  const paragraphSelection = useMemo(() => {
    if (rangeStart === undefined) return '';
    const startIdx = Math.min(rangeStart, rangeEnd ?? rangeStart);
    const endIdx = Math.max(rangeStart, rangeEnd ?? rangeStart);
    const first = paragraphs[startIdx];
    const last = paragraphs[endIdx];
    if (!first || !last) return '';
    return markdown.slice(first.start, last.end);
  }, [markdown, paragraphs, rangeEnd, rangeStart]);

  const selection = mode === 'paragraphs' ? paragraphSelection : rawSelection;
  const charCount = subscriptionExcerptLength(selection);
  const overLimit = charCount > EXCERPT_LIMIT;
  const valid = validSubscriptionExcerpt(markdown, selection);

  const field = useCallback(
    (input: HTMLTextAreaElement | null) => {
      if (!input) return;
      const update = () => setRawSelection(selectedMarkdownExcerpt(markdown, input.selectionStart, input.selectionEnd));
      input.addEventListener('select', update);
      input.addEventListener('selectionchange', update);
      return () => {
        input.removeEventListener('select', update);
        input.removeEventListener('selectionchange', update);
      };
    },
    [markdown],
  );

  const toggleParagraph = (index: number) => {
    if (rangeStart === undefined) {
      setRangeStart(index);
      setRangeEnd(index);
      return;
    }
    if (rangeStart === index && (rangeEnd === undefined || rangeEnd === index)) {
      setRangeStart(undefined);
      setRangeEnd(undefined);
      return;
    }
    if (rangeEnd === undefined || rangeStart === rangeEnd) {
      setRangeEnd(index);
    } else {
      setRangeStart(index);
      setRangeEnd(index);
    }
  };

  const startIdx = rangeStart === undefined ? -1 : Math.min(rangeStart, rangeEnd ?? rangeStart);
  const endIdx = rangeStart === undefined ? -1 : Math.max(rangeStart, rangeEnd ?? rangeStart);

  const selectLeading = () => {
    const leading = leadingMarkdownExcerpt(markdown, EXCERPT_LIMIT);
    if (leading) onConfirm(leading);
  };

  return (
    <SubscriptionDialog
      title="选择摘录"
      description="正文超过收集箱单卡上限，请按段落起止点选，或直接截取开头 20,000 字符。"
      busy={busy}
      onClose={onClose}
    >
      <div className="flex flex-wrap items-center justify-between gap-2">
        {paragraphs.length > 1 && (
          <Segmented<'paragraphs' | 'raw'>
            aria-label="摘录方式"
            value={mode}
            onValueChange={setMode}
            options={[
              { value: 'paragraphs', label: '按段落选择', disabled: busy },
              { value: 'raw', label: '精细文本选择', disabled: busy },
            ]}
          />
        )}
        <Button size="sm" variant="secondary" busy={busy} onClick={selectLeading}>
          <Scissors size={14} aria-hidden="true" />
          直接存入开头摘录
        </Button>
      </div>

      {mode === 'paragraphs' ? (
        <Toolbar.Root
          orientation="vertical"
          loop={false}
          className="grid max-h-[42dvh] gap-1.5 overflow-auto rounded-da-tile border-[0.5px] border-da-hairline/70 bg-da-well/40 p-2"
          role="listbox"
          aria-label="文章段落"
          aria-multiselectable="true"
        >
          {paragraphs.map(slice => {
            const selected = startIdx >= 0 && slice.index >= startIdx && slice.index <= endIdx;
            const isBoundary = slice.index === startIdx || slice.index === endIdx;
            return (
              <Toolbar.Button
                key={slice.index}
                type="button"
                role="option"
                aria-selected={selected}
                onClick={() => toggleParagraph(slice.index)}
                className={cn(
                  'flex w-full focus-visible:ring-2 focus-visible:ring-da-ring pointer-coarse:min-h-11 cursor-pointer items-start gap-2 rounded-da-ribbon border-[0.5px] px-2.5 py-2 text-start text-xs leading-relaxed transition-colors',
                  selected
                    ? 'border-da-accent-fg/60 bg-da-accent-fg/12 text-da-ink'
                    : 'border-transparent bg-transparent text-da-ink-2 hover:bg-da-well/70 hover:text-da-ink',
                )}
              >
                <span
                  className={cn(
                    'mt-0.5 inline-grid size-4 shrink-0 place-items-center rounded-full border-[0.5px]',
                    selected
                      ? 'border-da-accent-fg bg-da-action text-da-on-action'
                      : 'border-da-hairline bg-transparent',
                  )}
                  aria-hidden="true"
                >
                  {selected && <Check size={10} />}
                </span>
                <span className="line-clamp-3 min-w-0 flex-1 wrap-anywhere">
                  {isBoundary && startIdx !== endIdx
                    ? `${slice.index === startIdx ? '【起】' : '【止】'}${slice.preview}`
                    : slice.preview}
                </span>
              </Toolbar.Button>
            );
          })}
        </Toolbar.Root>
      ) : (
        <Textarea
          ref={field}
          readOnly
          aria-label="选择摘录范围"
          value={markdown}
          className="h-56 max-h-[45dvh] [field-sizing:fixed]"
        />
      )}

      <div className="flex items-center justify-between gap-2">
        <span role="status" className={cn('da-tabular text-xs', overLimit ? 'text-da-danger' : 'text-da-ink-2')}>
          已选择 {charCount.toLocaleString('zh-CN')} / 20,000 字符{overLimit ? '（已超出上限，请缩减段落范围）' : ''}
        </span>
        <Button variant="primary" busy={busy} disabled={!valid} onClick={() => onConfirm(selection)}>
          存入摘录
        </Button>
      </div>
      {error && <InlineNotice tone="error">{error}</InlineNotice>}
    </SubscriptionDialog>
  );
}

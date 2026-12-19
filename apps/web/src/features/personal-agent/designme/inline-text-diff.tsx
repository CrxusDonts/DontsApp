import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { diffArrays } from 'diff';
import { Fragment, useMemo, useState } from 'react';

export type DiffLine = {
  type: 'add' | 'remove' | 'context';
  content: string;
  oldLine: number | null;
  newLine: number | null;
};

const graphemes = new Intl.Segmenter(undefined, { granularity: 'grapheme' });

// Group numbers after segmentation so the digits in keycap emoji stay attached.
function diffTokens(text: string) {
  const chars = Array.from(graphemes.segment(text), item => item.segment);
  const digit = (i: number) => /^\d$/.test(chars[i] ?? '');
  const tokens: string[] = [];
  for (let i = 0; i < chars.length; ) {
    const start = i;
    if (/^[+−-]$/.test(chars[i]!) && !digit(i - 1) && digit(i + 1)) i++;
    if (!digit(i)) {
      tokens.push(chars[i++]!);
      continue;
    }
    do {
      i++;
    } while (digit(i) || ((chars[i] === '.' || chars[i] === ',') && digit(i + 1)));
    tokens.push(chars.slice(start, i).join(''));
  }
  return tokens;
}

function InlineEdit({ before, after }: { before: string; after: string }) {
  // Only refine short replacements. Always retain both complete lines if character matching exceeds its budget.
  const parts = useMemo(() => {
    if (Math.min(before.length, after.length) < 5 || before.length + after.length > 2400) return;
    return diffArrays(diffTokens(before), diffTokens(after), { maxEditLength: 128 });
  }, [before, after]);
  if (!parts || parts.length > 10) {
    return (
      <>
        <del className="block bg-da-danger-tint text-da-danger">{before}</del>
        <ins className="block bg-da-success-tint text-da-success no-underline">{after}</ins>
      </>
    );
  }
  return parts.map((part, i) =>
    part.removed ? (
      <del key={i} className="rounded bg-da-danger-tint px-0.5 text-da-danger">
        {part.value.join('')}
      </del>
    ) : part.added ? (
      <Fragment key={i}>
        {parts[i - 1]?.removed && <span className="text-da-ink-2"> → </span>}
        <ins className="rounded bg-da-success-tint px-0.5 text-da-success no-underline">{part.value.join('')}</ins>
      </Fragment>
    ) : (
      part.value.join('')
    ),
  );
}

function InlineLines({ lines }: { lines: DiffLine[] }) {
  const rows = [];
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i]!;
    const next = lines[i + 1];
    const paired =
      line.type === 'remove' && lines[i - 1]?.type !== 'remove' && next?.type === 'add' && lines[i + 2]?.type !== 'add';
    rows.push(
      <div key={i} className="min-h-5 whitespace-pre-wrap [overflow-wrap:anywhere]">
        {paired ? (
          <InlineEdit before={line.content} after={next.content} />
        ) : line.type === 'add' ? (
          <ins className="bg-da-success-tint text-da-success no-underline">{line.content}</ins>
        ) : line.type === 'remove' ? (
          <del className="bg-da-danger-tint text-da-danger">{line.content}</del>
        ) : (
          line.content
        )}
      </div>,
    );
    if (paired) i++;
  }
  return rows;
}

function previewHunks(hunks: DiffLine[][], remaining: number) {
  const preview = [];
  for (const hunk of hunks) {
    if (remaining <= 0) break;
    // Keep the replacement next to its deletion at the preview boundary.
    if (hunk[remaining - 1]?.type === 'remove' && hunk[remaining]?.type === 'add') remaining++;
    preview.push(hunk.slice(0, remaining));
    remaining -= hunk.length;
  }
  return preview;
}

function NumberedLines({ lines }: { lines: DiffLine[] }) {
  return (
    <table className="w-full border-collapse font-mono text-xs leading-6">
      <thead className="sr-only">
        <tr>
          <th>原行号</th>
          <th>新行号</th>
          <th>内容</th>
        </tr>
      </thead>
      <tbody>
        {lines.map(({ type, oldLine, newLine, content }, index) => (
          <tr
            key={index}
            className={cn(type === 'add' && 'bg-da-success-tint', type === 'remove' && 'bg-da-danger-tint')}
          >
            <td className="w-9 pe-2 text-right text-da-fg-muted select-none">{oldLine}</td>
            <td className="w-9 pe-2 text-right text-da-fg-muted select-none">{newLine}</td>
            <td className="whitespace-pre pe-3">
              <span className="inline-block w-4 select-none">
                {type === 'add' ? '+' : type === 'remove' ? '−' : ''}
              </span>
              {content}
            </td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}

// Decisions always apply to the entire immutable proposal. Switching the reading mode never edits it.
export function InlineTextDiff({ hunks }: { hunks: DiffLine[][] }) {
  const [numbered, setNumbered] = useState(false);
  const [expanded, setExpanded] = useState(false);
  const lines = hunks.flat();
  const added = lines.filter(l => l.type === 'add').length;
  const removed = lines.filter(l => l.type === 'remove').length;
  const preview = previewHunks(hunks, 12);
  const truncated = preview.flat().length < lines.length;
  return (
    <section
      aria-label="提案文字差异"
      data-slot="inline-text-diff"
      className="min-w-0 overflow-hidden rounded-da-tile bg-da-surface ring-1 ring-inset ring-da-hairline"
    >
      <header className="flex flex-wrap items-center gap-2 px-3 py-2 text-xs">
        <span className="font-medium">文字差异</span>
        <span className="font-mono text-da-success">+{added}</span>
        <span className="font-mono text-da-danger">−{removed}</span>
        <Button
          size="sm"
          variant="secondary"
          className="ml-auto h-6 px-2.5 text-xs"
          onClick={() => setNumbered(!numbered)}
        >
          {numbered ? '行内对比' : '按行对照'}
        </Button>
      </header>
      <div className="overflow-x-auto border-y border-da-hairline py-2 text-sm leading-relaxed">
        {(expanded ? hunks : preview).map((visible, index) => {
          return (
            <div key={index}>
              {index > 0 && (
                <div aria-label="省略未修改的段落" className="bg-da-well text-center text-xs text-da-fg-muted">
                  ⋯
                </div>
              )}
              {numbered ? (
                <NumberedLines lines={visible} />
              ) : (
                <div className="px-3">
                  <InlineLines lines={visible} />
                </div>
              )}
            </div>
          );
        })}
      </div>
      <div className="flex flex-wrap items-center justify-between gap-2 px-3 py-2 text-xs text-da-fg-muted">
        <span>审批以整份提案为单位</span>
        {truncated && (
          <Button variant="ghost" size="sm" aria-expanded={expanded} onClick={() => setExpanded(!expanded)}>
            {expanded ? '收起差异' : '展开差异'}
          </Button>
        )}
      </div>
    </section>
  );
}

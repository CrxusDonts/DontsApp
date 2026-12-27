import { useMemo } from 'react';
import { type DiffLine, InlineTextDiff } from '../designme/inline-text-diff';
import { type ProposalDiffStats, proposalDiff } from './proposal-diff';

export function DiffStatPills({ stats }: { stats: ProposalDiffStats | null | undefined }) {
  if (!stats || (stats.added === 0 && stats.removed === 0)) return null;
  return (
    <span
      data-slot="diff-stat-pills"
      className="inline-flex shrink-0 items-center gap-1 font-mono text-[11px] font-medium tabular-nums"
    >
      {stats.added > 0 && (
        <span
          aria-label={`新增 ${stats.added} 行`}
          className="rounded-full bg-da-success-tint px-2 py-0.5 leading-none text-da-success"
        >
          +{stats.added}
        </span>
      )}
      {stats.removed > 0 && (
        <span
          aria-label={`删除 ${stats.removed} 行`}
          className="rounded-da-ribbon bg-da-danger-tint px-2 py-0.5 leading-none text-da-danger"
        >
          -{stats.removed}
        </span>
      )}
    </span>
  );
}

export function ProposalDiffView({ before, after }: { before: string; after: string }) {
  const patch = useMemo(() => proposalDiff(before, after), [before, after]);
  if (!patch)
    return (
      <p role="status" className="text-xs text-da-fg-muted">
        变更较大，请查看全文对比；差异未截断展示。
      </p>
    );
  if (!patch.hunks.length)
    return <p className="text-xs text-da-fg-muted">标题与交换文本没有差异，请核对完整正文和格式属性。</p>;
  const hunks = patch.hunks.map(hunk => {
    let old = hunk.oldStart,
      next = hunk.newStart;
    return hunk.lines
      .filter(line => line[0] !== '\\')
      .map((line): DiffLine => {
        const marker = line[0];
        return {
          type: marker === '+' ? 'add' : marker === '-' ? 'remove' : 'context',
          content: line.slice(1),
          oldLine: marker === '+' ? null : old++,
          newLine: marker === '-' ? null : next++,
        };
      });
  });
  return <InlineTextDiff hunks={hunks} />;
}

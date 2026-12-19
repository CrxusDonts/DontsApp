import type { BackendComponents } from '@dontsapp/api-client';
import { DisclosureBody } from '@dontsapp/ui/kit/disclosure-body';
import { useEffect, useId, useMemo, useRef, useState } from 'react';
import { formatLocalTimeHm } from '../../../ui/format-utils';
import { useReviewHost } from '../approval/review-host';
import { Checkpoint } from '../designme/checkpoint';
import type { PersonalAgentApi } from '../personal-agent-api';
import type { WorkRefSummary } from '../runtime/task-stream';
import { articleReceipt } from './document-receipt';
import { ProposalViewer } from './proposal-controller';

type Proposal = BackendComponents['schemas']['AgentProposal'];

const NOOP = () => {};

export type TaskProposalSegment =
  | { kind: 'single'; proposal: Proposal }
  | { kind: 'checkpoint-group'; proposals: Proposal[] };

export function isAutoAppliedEditCheckpoint(proposal: Proposal): boolean {
  return (
    proposal.kind === 'document_edit' &&
    proposal.status === 'applied' &&
    Boolean(proposal.autoApproved) &&
    proposal.baseRevision >= 1 &&
    Boolean(articleReceipt(proposal))
  );
}

/** 只合并相邻的自动编辑，保留中间需要用户处理的提案。 */
export function groupTaskProposals(proposals: readonly Proposal[]): TaskProposalSegment[] {
  const segments: TaskProposalSegment[] = [];
  let run: Proposal[] = [];

  const flush = () => {
    if (run.length === 1) {
      segments.push({ kind: 'single', proposal: run[0]! });
    } else if (run.length >= 2) {
      segments.push({ kind: 'checkpoint-group', proposals: run });
    }
    run = [];
  };

  for (const proposal of proposals) {
    if (isAutoAppliedEditCheckpoint(proposal)) {
      run.push(proposal);
    } else {
      flush();
      segments.push({ kind: 'single', proposal });
    }
  }
  flush();
  return segments;
}

/**
 * Synchronously resolve an auto-edit checkpoint's article title from snapshot.references
 * (exact revision match first, then latest matching documentId ref), avoiding eager getProposalDetail fan-out.
 */
export function resolveCheckpointArticleTitle(
  proposal: Proposal,
  references?: readonly WorkRefSummary[] | undefined,
): string | undefined {
  if (!references?.length) return undefined;
  const docId = proposal.receipt?.targetId ?? proposal.targetId;
  if (!docId) return undefined;
  const targetRevision = proposal.receipt?.revision;

  let exactMatch: WorkRefSummary | undefined;
  let latestDocMatch: WorkRefSummary | undefined;
  let latestRevision = -1;

  for (const summary of references) {
    if (summary.ref.refType !== 'document' || summary.ref.documentId !== docId) continue;
    const title = summary.title?.trim();
    if (!title) continue;
    if (targetRevision != null && summary.ref.revision === targetRevision) {
      exactMatch = summary;
      break;
    }
    if (summary.ref.revision >= latestRevision) {
      latestRevision = summary.ref.revision;
      latestDocMatch = summary;
    }
  }

  return exactMatch?.title?.trim() || latestDocMatch?.title?.trim() || undefined;
}

export interface CheckpointGroupProps {
  proposals: readonly Proposal[];
  references?: readonly WorkRefSummary[] | undefined;
  api: PersonalAgentApi;
  scope: string;
  refresh: () => void;
  beforeConfirm?: ((id: string) => Promise<boolean>) | undefined;
  workflow?: BackendComponents['schemas']['AgentTask']['workflow'];
  onAdjust?: ((text: string) => void) | undefined;
  focusedProposalId?: string | undefined;
}

export function CheckpointGroup({
  proposals,
  references,
  api,
  scope,
  refresh,
  beforeConfirm,
  workflow,
  onAdjust,
  focusedProposalId,
}: CheckpointGroupProps) {
  const reviewHost = useReviewHost();
  const [expanded, setExpanded] = useState(false);
  const [localReviewId, setLocalReviewId] = useState<string | null>(null);
  const [restoredIds, setRestoredIds] = useState<ReadonlySet<string>>(() => new Set());
  const detailsId = useId();
  const inspectLatestRef = useRef<HTMLButtonElement>(null);

  const containsFocused = Boolean(focusedProposalId && proposals.some(item => item.id === focusedProposalId));
  useEffect(() => {
    if (containsFocused) setExpanded(true);
  }, [containsFocused]);

  const resolvedTitles = useMemo(() => {
    const map = new Map<string, string | undefined>();
    for (const proposal of proposals) {
      map.set(proposal.id, resolveCheckpointArticleTitle(proposal, references));
    }
    return map;
  }, [proposals, references]);

  const { uniqueDocCount, singleDocTitle, latestProposal, timeRange, latestIndexByDoc } = useMemo(() => {
    const docIds = new Set<string>();
    const lastIndex = new Map<string, number>();
    let firstTitle: string | undefined;

    for (let i = 0; i < proposals.length; i++) {
      const p = proposals[i]!;
      const docId = p.receipt?.targetId ?? p.targetId;
      docIds.add(docId);
      lastIndex.set(docId, i);
      if (!firstTitle) {
        firstTitle = resolvedTitles.get(p.id) || p.summary;
      }
    }

    const times = proposals.map(p => formatLocalTimeHm(p.updatedAt)).filter((t): t is string => Boolean(t));
    const firstTime = times[0];
    const lastTime = times.at(-1);
    const range = firstTime && lastTime ? (firstTime === lastTime ? firstTime : `${firstTime}–${lastTime}`) : firstTime;

    return {
      uniqueDocCount: docIds.size,
      singleDocTitle: firstTitle || '文章',
      latestProposal: proposals.at(-1)!,
      timeRange: range,
      latestIndexByDoc: lastIndex,
    };
  }, [proposals, resolvedTitles]);

  const summaryLabel =
    uniqueDocCount <= 1
      ? `已自动编辑《${singleDocTitle}》· ${proposals.length} 处修订`
      : `已自动编辑 ${uniqueDocCount} 篇文章 · 共 ${proposals.length} 处修订`;

  const handleInspectProposal = (proposalId: string, trigger?: HTMLElement) => {
    if (reviewHost) {
      reviewHost.open(proposalId, trigger);
    } else {
      setLocalReviewId(proposalId);
    }
  };

  const handleRestored = (proposalId: string) => {
    setRestoredIds(prev => (prev.has(proposalId) ? prev : new Set([...prev, proposalId])));
  };

  const handleRestoreError = () => {
    setExpanded(true);
  };

  return (
    <div data-slot="checkpoint-group" className="designme-agent grid w-full min-w-0 max-w-[580px] grid-cols-1">
      <Checkpoint
        variant="group"
        label={summaryLabel}
        time={timeRange}
        expanded={expanded}
        detailsId={detailsId}
        inspectRef={inspectLatestRef}
        onInspect={() => handleInspectProposal(latestProposal.id, inspectLatestRef.current ?? undefined)}
        onToggle={() => setExpanded(value => !value)}
      />

      <DisclosureBody id={detailsId} open={expanded}>
        <div className="pt-1.5">
          <div
            role="region"
            aria-label="自动编辑明细"
            className="dm-panel min-w-0 max-w-full overflow-hidden rounded-da-tile divide-y-[0.5px] divide-da-hairline"
          >
            {proposals.map((proposal, index) => {
              const docId = proposal.receipt?.targetId ?? proposal.targetId;
              const isOlderSameDocRevision = latestIndexByDoc.get(docId) !== index;
              return (
                <ProposalViewer
                  key={proposal.id}
                  proposal={proposal}
                  presentation="inline"
                  variant="checkpoint-group-row"
                  renderPortal={false}
                  deferDetailFetch
                  resolvedTitle={resolvedTitles.get(proposal.id)}
                  isOlderSameDocRevision={isOlderSameDocRevision}
                  initialRestored={restoredIds.has(proposal.id)}
                  onRequestInspect={handleInspectProposal}
                  onRestored={handleRestored}
                  onRestoreError={handleRestoreError}
                  api={api}
                  scope={scope}
                  close={NOOP}
                  refresh={refresh}
                  beforeConfirm={beforeConfirm}
                  workflow={workflow}
                  onAdjust={onAdjust}
                />
              );
            })}
          </div>
        </div>
      </DisclosureBody>

      {/* Keep ReviewPanel portals mounted outside inert DisclosureBody so collapsed items still open immediately */}
      {proposals.map(proposal => (
        <ProposalViewer
          key={`portal:${proposal.id}`}
          proposal={proposal}
          presentation="inline"
          variant="portal-only"
          deferDetailFetch
          resolvedTitle={resolvedTitles.get(proposal.id)}
          externalOpen={localReviewId === proposal.id}
          onExternalClose={() => setLocalReviewId(null)}
          api={api}
          scope={scope}
          close={NOOP}
          refresh={refresh}
          beforeConfirm={beforeConfirm}
          workflow={workflow}
          onAdjust={onAdjust}
        />
      ))}
    </div>
  );
}

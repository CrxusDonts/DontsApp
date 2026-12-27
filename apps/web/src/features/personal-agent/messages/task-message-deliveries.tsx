import { cn } from '@dontsapp/ui/kit/cn';
import { FileText, Inbox, Layers, Paperclip } from 'lucide-react';
import { formatAssetSize } from '../../../ui/format-bytes';
import { AgentInternalLink } from '../navigation';
import type { PersonalTask, WorkRef } from '../runtime/task-stream';

export function TaskMessageAttachments({
  task,
  sourceRef,
  sourceRefLabel,
  onOpenWorkRef,
}: {
  task: PersonalTask;
  sourceRef: NonNullable<PersonalTask['sourceRef']> | null;
  sourceRefLabel: string | null;
  onOpenWorkRef?: ((ref: WorkRef) => void) | undefined;
}) {
  if (!sourceRef && (task.inputAssets?.length ?? 0) === 0) return null;

  return (
    <div aria-label="消息关联材料" className="flex max-w-[80%] flex-wrap justify-end gap-1">
      {sourceRef && sourceRefLabel && (
        <button
          type="button"
          data-slot="source-ref-badge"
          onClick={() => onOpenWorkRef?.(sourceRef.ref)}
          className="inline-flex max-w-full cursor-pointer items-center gap-1.5 rounded-da-ribbon border-0 bg-da-well px-2.5 py-0.5 text-[11.5px] font-medium text-da-ink-2 transition-colors hover:bg-da-well/80 hover:text-da-ink focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-da-ring"
        >
          <Layers aria-hidden className="size-3 shrink-0" />
          <span className="min-w-0 truncate">{sourceRefLabel}</span>
          {task.reworkOfTaskId && (
            <span className="dm-chip shrink-0 rounded-da-ribbon px-1.5 py-0.5 text-[10px] font-medium text-da-ink-2">
              返工
            </span>
          )}
        </button>
      )}
      {(task.inputAssets ?? []).map(asset => (
        <span
          key={`input:${asset.assetId}`}
          className="inline-flex max-w-full items-center gap-1 rounded-da-ribbon bg-da-well/85 px-2.5 py-0.5 text-[11.5px] text-da-ink-2"
        >
          <Paperclip aria-hidden className="size-3 shrink-0" />
          <span className="min-w-0 max-w-44 truncate">{asset.fileName}</span>
          <span className="da-tabular shrink-0 text-[11px] text-da-ink-3">{formatAssetSize(asset.size)}</span>
        </span>
      ))}
    </div>
  );
}

export function TaskMessageDeliveryLinks({
  deliveries,
  onOpenWorkRef,
}: {
  deliveries: NonNullable<PersonalTask['deliveries']>;
  onOpenWorkRef?: ((ref: WorkRef) => void) | undefined;
}) {
  if (deliveries.length === 0) return null;

  return (
    <section aria-label="已交付对象" className="flex w-full min-w-0 flex-wrap gap-1.5">
      {deliveries.map(item => {
        const ref = item.ref!;
        const isDraft = item.status === 'draft';
        const Icon = ref.refType === 'capture' ? Inbox : FileText;
        const href =
          ref.refType === 'document'
            ? `/documents/${encodeURIComponent(ref.documentId)}`
            : ref.refType === 'capture'
              ? `/captures/${encodeURIComponent(ref.captureId)}`
              : undefined;
        const pill = (
          <>
            <Icon aria-hidden className="size-3.5 shrink-0 text-da-ink-2" />
            <span className="min-w-0 truncate font-medium text-da-ink">{item.label}</span>
            <span
              className={cn(
                'shrink-0 rounded-da-ribbon px-2 py-0.5 text-[10.5px] font-medium',
                isDraft ? 'bg-da-warning-tint text-da-warning' : 'bg-da-accent-soft text-da-accent-fg',
              )}
            >
              {isDraft ? '草稿' : '已交付'}
            </span>
          </>
        );
        return onOpenWorkRef ? (
          <button
            key={item.deliveryId}
            type="button"
            data-slot="delivery-ref-card"
            onClick={() => onOpenWorkRef(ref)}
            className="dm-panel inline-flex min-w-0 max-w-full cursor-pointer items-center gap-2 px-3.5 py-2 text-xs transition-colors hover:bg-da-well/60 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-da-ring"
          >
            {pill}
          </button>
        ) : (
          <AgentInternalLink
            key={item.deliveryId}
            data-slot="delivery-ref-card"
            href={href}
            className="dm-panel inline-flex min-w-0 max-w-full items-center gap-2 px-3.5 py-2 text-xs no-underline transition-colors hover:bg-da-well/60"
          >
            {pill}
          </AgentInternalLink>
        );
      })}
    </section>
  );
}

import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { useMediaQuery } from '@dontsapp/ui/kit/motion';
import { Textarea } from '@dontsapp/ui/kit/textarea';
import { Pencil, SendHorizontal, Trash2 } from 'lucide-react';
import { useRef } from 'react';
import type { CaptureDetail } from '../capture-api';
import { formatCaptureShortTime } from '../listing/capture-copy';

export function CaptureEntryTimeline({
  detail,
  trashed,
  entryBusy,
  editingEntryId,
  editingEntryText,
  onStartEditEntry,
  onCancelEditEntry,
  onEditingEntryTextChange,
  onSaveEntryEdit,
  onDeleteEntry,
}: {
  detail: CaptureDetail;
  trashed: boolean;
  entryBusy: boolean;
  editingEntryId: string | null;
  editingEntryText: string;
  onStartEditEntry: (entryId: string, body: string) => void;
  onCancelEditEntry: () => void;
  onEditingEntryTextChange: (value: string) => void;
  onSaveEntryEdit: (entryId: string) => void;
  onDeleteEntry: (entryId: string) => void;
}) {
  const editEntryComposing = useRef(false);

  return (
    <div className="grid gap-3">
      <div className="flex items-center justify-between text-[12px] font-medium text-da-ink-2">
        <span className="da-tabular">追记时间线 ({detail.entries.length})</span>
      </div>

      {detail.entries.length > 0 ? (
        <ol className="relative m-0 grid list-none gap-3 border-l-[0.5px] border-da-hairline pl-4">
          {detail.entries.map(entry => {
            const isEditing = editingEntryId === entry.id;
            return (
              <li key={entry.id} data-capture-entry={entry.id} className="group/entry relative grid gap-1">
                <span
                  aria-hidden
                  className="absolute top-1.5 -left-[20.5px] size-2 rounded-full border border-da-reading-surface-solid bg-da-accent-fg"
                />
                <div className="flex items-center justify-between gap-2 text-[11.5px] text-da-ink-2">
                  <span className="da-tabular">{formatCaptureShortTime(entry.createdAt)}</span>
                  {!trashed && !isEditing && (
                    <div className="flex items-center gap-0.5 sm:opacity-0 sm:group-hover/entry:opacity-100 sm:group-focus-within/entry:opacity-100 pointer-coarse:opacity-100">
                      <button
                        type="button"
                        aria-label="编辑追记"
                        disabled={entryBusy}
                        onClick={() => onStartEditEntry(entry.id, entry.body)}
                        className="cursor-pointer appearance-none rounded-da-ribbon border-0 bg-transparent p-1 text-da-ink-3 hover:bg-da-well hover:text-da-ink"
                      >
                        <Pencil size={12} aria-hidden />
                      </button>
                      <button
                        type="button"
                        aria-label="删除追记"
                        disabled={entryBusy}
                        onClick={() => onDeleteEntry(entry.id)}
                        className="cursor-pointer appearance-none rounded-da-ribbon border-0 bg-transparent p-1 text-da-ink-3 hover:bg-da-danger-tint hover:text-da-danger"
                      >
                        <Trash2 size={12} aria-hidden />
                      </button>
                    </div>
                  )}
                </div>
                {isEditing ? (
                  <div className="grid gap-2">
                    <Textarea
                      aria-label="编辑追记内容"
                      rows={2}
                      value={editingEntryText}
                      onCompositionStart={() => {
                        editEntryComposing.current = true;
                      }}
                      onCompositionEnd={() => {
                        editEntryComposing.current = false;
                      }}
                      onChange={event => onEditingEntryTextChange(event.target.value)}
                      onKeyDown={event => {
                        if (
                          event.key === 'Enter' &&
                          !event.shiftKey &&
                          !editEntryComposing.current &&
                          !isImeComposing(event)
                        ) {
                          event.preventDefault();
                          onSaveEntryEdit(entry.id);
                        } else if (event.key === 'Escape' && !isImeComposing(event)) {
                          event.stopPropagation();
                          onCancelEditEntry();
                        }
                      }}
                      className="text-[13px] max-md:text-base leading-relaxed"
                    />
                    <div className="flex items-center justify-end gap-1.5">
                      <Button size="sm" variant="ghost" onClick={onCancelEditEntry}>
                        取消
                      </Button>
                      <Button
                        size="sm"
                        variant="primary"
                        disabled={entryBusy || !editingEntryText.trim()}
                        onClick={() => onSaveEntryEdit(entry.id)}
                      >
                        保存
                      </Button>
                    </div>
                  </div>
                ) : (
                  <p className="m-0 whitespace-pre-wrap text-[13px] leading-6 text-da-fg">{entry.body}</p>
                )}
              </li>
            );
          })}
        </ol>
      ) : (
        <p className="m-0 text-[12.5px] text-da-fg-muted">还没有追记，随时记下当下想法或延伸灵感。</p>
      )}
    </div>
  );
}

export function CaptureEntryComposer({
  entryInput,
  entryBusy,
  onEntryInputChange,
  onAddEntry,
  compact = false,
}: {
  entryInput: string;
  entryBusy: boolean;
  onEntryInputChange: (value: string) => void;
  onAddEntry: () => void;
  compact?: boolean;
}) {
  const entryComposing = useRef(false);
  const finePointer = useMediaQuery('(hover: hover) and (pointer: fine)', true);

  return (
    <div className="flex items-end gap-2 rounded-da-tile border-[0.5px] border-da-hairline bg-da-reading-surface-solid px-3.5 py-2.5 focus-within:ring-2 focus-within:ring-da-ring">
      <Textarea
        aria-label="添加追记"
        rows={compact ? 1 : 2}
        disabled={entryBusy}
        value={entryInput}
        placeholder={finePointer ? '写一条追记…（Enter 发送，Shift+Enter 换行）' : '写一条追记…'}
        onCompositionStart={() => {
          entryComposing.current = true;
        }}
        onCompositionEnd={() => {
          entryComposing.current = false;
        }}
        onChange={event => onEntryInputChange(event.target.value)}
        onKeyDown={event => {
          if (event.key === 'Enter' && !event.shiftKey && !entryComposing.current && !isImeComposing(event)) {
            event.preventDefault();
            onAddEntry();
          }
        }}
        className="min-h-[36px] flex-1 resize-none border-0 bg-transparent p-0 text-[13px] max-md:text-base leading-6 shadow-none focus-visible:bg-transparent focus-visible:ring-0"
      />
      <IconButton
        size="sm"
        variant="primary"
        label="发送追记"
        disabled={entryBusy || !entryInput.trim()}
        onClick={onAddEntry}
        icon={<SendHorizontal size={14} aria-hidden />}
      />
    </div>
  );
}

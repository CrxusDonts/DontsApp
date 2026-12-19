import { Badge } from '@dontsapp/ui/kit/badge';
import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { Tooltip } from '@dontsapp/ui/kit/tooltip';
import { Check } from 'lucide-react';
import { AnimatePresence, motion, useIsPresent } from 'motion/react';
import type { SaveStatus } from '../documents/editing/save-controller';

const SAVE_STATUS_LABELS: Record<SaveStatus, string> = {
  saved: '已保存',
  dirty: '保存中…',
  saving: '保存中…',
  offline: '尚未同步',
  conflict: '冲突',
  'storage-error': '保存失败',
};

function SaveStatusBadge({
  saveStatus,
  saveLabel,
  reduced,
  onSaveStatusClick,
}: {
  saveStatus: SaveStatus;
  saveLabel: string;
  reduced: boolean;
  onSaveStatusClick?: (() => void) | undefined;
}) {
  const isPresent = useIsPresent();
  return (
    <motion.span
      aria-label={isPresent ? '保存状态' : undefined}
      aria-hidden={!isPresent || undefined}
      inert={!isPresent}
      data-save-status={saveStatus}
      initial={reduced ? false : { opacity: 0, scale: 0.92 }}
      animate={{ opacity: 1, scale: 1 }}
      exit={
        reduced
          ? { opacity: 0, transition: { duration: 0 } }
          : { opacity: 0, scale: 0.92, transition: { duration: DA_DURATIONS.fast } }
      }
      transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
      className="inline-flex items-center"
    >
      {saveStatus === 'offline' || saveStatus === 'conflict' || saveStatus === 'storage-error' ? (
        <Badge tone={saveStatus === 'storage-error' ? 'danger' : 'warning'}>
          {(saveStatus === 'conflict' || saveStatus === 'offline') && onSaveStatusClick ? (
            <button
              type="button"
              className="cursor-pointer border-0 bg-transparent p-0 text-inherit hover:underline"
              onClick={onSaveStatusClick}
            >
              {saveLabel}
            </button>
          ) : (
            saveLabel
          )}
        </Badge>
      ) : (
        <span
          className={cn(
            'inline-flex items-center gap-1.5 rounded-full px-2 py-1 text-[12px] leading-none font-medium transition-colors duration-(--da-dur-fast)',
            saveStatus === 'saved' ? 'text-da-ink-2' : 'bg-da-accent-soft/75 text-da-accent-fg',
          )}
        >
          {saveStatus === 'saved' ? (
            <Check aria-hidden="true" className="size-3.5 shrink-0 text-da-success/85" />
          ) : saveStatus === 'saving' ? (
            <Spinner className="size-3.5 shrink-0 text-da-amber" />
          ) : (
            <span aria-hidden="true" className="da-now-glow size-1.5 shrink-0 rounded-full bg-da-amber" />
          )}
          <span className="max-sm:sr-only">{saveLabel}</span>
        </span>
      )}
    </motion.span>
  );
}

export function WorkspaceSaveIndicator({
  saveStatus,
  saveStatusDescription,
  onSaveStatusClick,
}: {
  saveStatus: SaveStatus;
  saveStatusDescription?: string | undefined;
  onSaveStatusClick?: (() => void) | undefined;
}) {
  const saveLabel = SAVE_STATUS_LABELS[saveStatus];
  const reduced = usePrefersReducedMotion();
  return (
    <Tooltip content={saveStatusDescription ?? (saveStatus === 'saved' ? '修改已保存到服务器' : saveLabel)}>
      <span aria-live="polite" className="inline-flex items-center gap-1.5">
        <AnimatePresence mode="popLayout" initial={false}>
          <SaveStatusBadge
            key={saveStatus}
            saveStatus={saveStatus}
            saveLabel={saveLabel}
            reduced={reduced}
            onSaveStatusClick={onSaveStatusClick}
          />
        </AnimatePresence>
        {saveStatus === 'storage-error' && onSaveStatusClick && (
          <Button size="sm" variant="ghost" onClick={onSaveStatusClick}>
            重试
          </Button>
        )}
      </span>
    </Tooltip>
  );
}

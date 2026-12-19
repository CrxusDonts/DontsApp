import { BackendApiError } from '@dontsapp/api-client';
import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogTitle,
  DialogTrigger,
} from '@dontsapp/ui/kit/dialog';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { Trash2 } from 'lucide-react';
import { useEffect, useId, useRef, useState } from 'react';
import { getErrorMessage } from '../../../ui/error-message';

const BUSY_CONVERSATION_MESSAGE = '当前对话存在执行中或待处理任务，请先停止后再删除。';

function resolveDeleteErrorMessage(caught: unknown): string {
  if (caught instanceof BackendApiError && (caught.code === 'conversation_busy' || caught.status === 409)) {
    return caught.message.trim() || BUSY_CONVERSATION_MESSAGE;
  }
  return getErrorMessage(caught, '未能删除对话，请重试。');
}

export interface AgentDeleteDialogProps {
  title?: string | undefined;
  onConfirm: () => Promise<void>;
  open?: boolean | undefined;
  onOpenChange?: ((open: boolean) => void) | undefined;
  hideTrigger?: boolean | undefined;
  tooltip?: boolean | undefined;
  triggerAriaLabel?: string | undefined;
  triggerClassName?: string | undefined;
  disabled?: boolean | undefined;
}

export function AgentDeleteDialog({
  title,
  onConfirm,
  open: controlledOpen,
  onOpenChange: controlledOnOpenChange,
  hideTrigger = false,
  tooltip = false,
  triggerAriaLabel = '删除对话',
  triggerClassName,
  disabled = false,
}: AgentDeleteDialogProps) {
  const [internalOpen, setInternalOpen] = useState(false);
  const open = controlledOpen ?? internalOpen;
  const setOpen = (next: boolean) => {
    if (controlledOnOpenChange) controlledOnOpenChange(next);
    else setInternalOpen(next);
  };
  const [deleting, setDeleting] = useState(false);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const deletingRef = useRef(false);
  const descriptionId = useId();
  const feedbackId = useId();

  useEffect(() => {
    if (open) {
      setErrorMessage(null);
    }
  }, [open]);

  async function handleConfirm() {
    if (deletingRef.current) return;
    deletingRef.current = true;
    setDeleting(true);
    setErrorMessage(null);
    try {
      await onConfirm();
      setOpen(false);
    } catch (caught) {
      setErrorMessage(resolveDeleteErrorMessage(caught));
    } finally {
      deletingRef.current = false;
      setDeleting(false);
    }
  }

  const triggerButton = (
    <IconButton
      type="button"
      size="sm"
      variant="ghost"
      label={triggerAriaLabel}
      icon={<Trash2 aria-hidden />}
      disabled={disabled || deleting}
      className={triggerClassName}
    />
  );

  return (
    <Dialog
      open={open}
      onOpenChange={next => {
        if (deletingRef.current) return;
        if (next) setErrorMessage(null);
        setOpen(next);
      }}
    >
      {!hideTrigger &&
        (tooltip ? (
          <TooltipProvider delayDuration={150} skipDelayDuration={300}>
            <Tooltip content="删除对话" side="bottom">
              <DialogTrigger asChild>{triggerButton}</DialogTrigger>
            </Tooltip>
          </TooltipProvider>
        ) : (
          <DialogTrigger asChild>{triggerButton}</DialogTrigger>
        ))}
      <DialogContent
        size="sm"
        showCloseButton={false}
        aria-describedby={descriptionId}
        onEscapeKeyDown={event => {
          if (deletingRef.current || isImeComposing(event)) event.preventDefault();
        }}
      >
        <DialogTitle>删除对话？</DialogTitle>
        <DialogDescription id={descriptionId}>
          {title
            ? `确定要删除「${title}」吗？删除后该对话的历史消息、产物与轨迹将一并移除，且无法恢复。`
            : '确定要删除当前对话吗？删除后该对话的历史消息、产物与轨迹将一并移除，且无法恢复。'}
        </DialogDescription>
        {errorMessage && (
          <p
            id={feedbackId}
            role="alert"
            className="m-0 rounded-da-tile bg-da-danger-tint px-3 py-2 text-[13px] text-da-danger"
          >
            {errorMessage}
          </p>
        )}
        <DialogFooter>
          <Button type="button" variant="ghost" disabled={deleting} onClick={() => setOpen(false)}>
            取消
          </Button>
          <Button
            type="button"
            variant="danger"
            aria-label={deleting ? '正在删除…' : '确认删除'}
            aria-describedby={errorMessage ? feedbackId : undefined}
            busy={deleting}
            disabled={deleting}
            onClick={() => void handleConfirm()}
          >
            确认删除
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

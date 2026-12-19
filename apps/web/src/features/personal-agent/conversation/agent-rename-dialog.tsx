import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { Dialog, DialogContent, DialogFooter, DialogTitle, DialogTrigger } from '@dontsapp/ui/kit/dialog';
import { Input } from '@dontsapp/ui/kit/input';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { Pencil } from 'lucide-react';
import { useEffect, useId, useRef, useState } from 'react';

export function AgentRenameDialog({
  title,
  onSave,
  open: controlledOpen,
  onOpenChange: controlledOnOpenChange,
  hideTrigger = false,
}: {
  title?: string | undefined;
  onSave: (title: string) => Promise<void>;
  open?: boolean | undefined;
  onOpenChange?: ((open: boolean) => void) | undefined;
  hideTrigger?: boolean | undefined;
}) {
  const safeTitle = title ?? '';
  const [internalOpen, setInternalOpen] = useState(false);
  const open = controlledOpen ?? internalOpen;
  const setOpen = (next: boolean) => {
    if (controlledOnOpenChange) controlledOnOpenChange(next);
    else setInternalOpen(next);
  };
  const [draft, setDraft] = useState(safeTitle);
  const [saving, setSaving] = useState(false);
  const [failed, setFailed] = useState(false);
  const savingRef = useRef(false);
  const inputId = useId();
  const feedbackId = useId();
  const nextTitle = draft.trim();
  const tooLong = [...nextTitle].length > 80;
  const canSave = !!nextTitle && !tooLong && (nextTitle !== safeTitle || failed);

  useEffect(() => {
    if (open) {
      setDraft(safeTitle);
      setFailed(false);
    }
  }, [open, safeTitle]);

  async function save() {
    if (!canSave || savingRef.current) return;
    savingRef.current = true;
    setSaving(true);
    setFailed(false);
    try {
      await onSave(nextTitle);
      setOpen(false);
    } catch {
      setFailed(true);
    } finally {
      savingRef.current = false;
      setSaving(false);
    }
  }

  return (
    <Dialog
      open={open}
      onOpenChange={next => {
        if (savingRef.current) return;
        if (next) {
          setDraft(safeTitle);
          setFailed(false);
        }
        setOpen(next);
      }}
    >
      {!hideTrigger && (
        <TooltipProvider delayDuration={150} skipDelayDuration={300}>
          <Tooltip content="重命名对话" side="bottom">
            <DialogTrigger asChild>
              <IconButton size="sm" variant="ghost" label="重命名对话" icon={<Pencil aria-hidden />} />
            </DialogTrigger>
          </Tooltip>
        </TooltipProvider>
      )}
      <DialogContent
        size="sm"
        showCloseButton={false}
        aria-describedby={undefined}
        onEscapeKeyDown={event => {
          if (savingRef.current || isImeComposing(event)) event.preventDefault();
        }}
      >
        <DialogTitle>重命名对话</DialogTitle>
        <form
          className="grid gap-4"
          onSubmit={event => {
            event.preventDefault();
            void save();
          }}
        >
          <div className="grid gap-2">
            <label htmlFor={inputId}>对话标题</label>
            <Input
              id={inputId}
              value={draft}
              readOnly={saving}
              aria-invalid={tooLong || undefined}
              aria-describedby={tooLong || failed ? feedbackId : undefined}
              onChange={event => {
                setDraft(event.target.value);
                setFailed(false);
              }}
              onKeyDown={event => {
                if (event.key === 'Enter' && isImeComposing(event)) event.preventDefault();
              }}
            />
            {(tooLong || failed) && (
              <p id={feedbackId} role="alert" className="text-da-danger">
                {tooLong ? '对话标题最多 80 个字符。' : '未能保存对话标题，请重试。'}
              </p>
            )}
          </div>
          <DialogFooter>
            <Button type="button" variant="ghost" disabled={saving} onClick={() => setOpen(false)}>
              取消
            </Button>
            <Button
              type="submit"
              variant="primary"
              aria-label={saving ? '正在保存…' : '保存'}
              busy={saving}
              disabled={!canSave}
            >
              保存
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}

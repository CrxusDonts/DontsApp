import { Button } from '@dontsapp/ui/kit/button';
import { Dialog, DialogContent, DialogTitle } from '@dontsapp/ui/kit/dialog';
import { Textarea } from '@dontsapp/ui/kit/textarea';
import { useEffect, useRef, useState } from 'react';
import type { ActionOutcome } from '../runtime/operation-outcome';
import type { SteerDelegatedTask } from '../runtime/use-agent-task-actions';

export function InstructionEditor({
  initialGoal,
  childTitle,
  pending,
  busy,
  save,
  close,
  inline = false,
  active = true,
  returnFocus,
}: {
  initialGoal: string;
  childTitle?: string;
  pending: string | null;
  busy: boolean;
  save: (goal: string) => Promise<ActionOutcome>;
  close: () => void;
  inline?: boolean;
  active?: boolean;
  returnFocus?: () => void;
}) {
  const child = childTitle !== undefined;
  const limit = child ? 4096 : 18000;
  const input = useRef<HTMLTextAreaElement>(null);
  useEffect(() => {
    if (active) input.current?.focus({ preventScroll: true });
  }, [active]);
  const [goal, setGoal] = useState(pending ?? initialGoal);
  const [state, setState] = useState<ActionOutcome | 'sending' | null>(pending === null ? null : 'unknown');
  const sending = state === 'sending';
  const frozen = sending || state === 'unknown';
  const valid = goal.trim().length > 0 && goal.length <= limit;
  useEffect(() => {
    if (pending !== null) {
      setGoal(pending);
      setState('unknown');
    }
  }, [pending]);
  async function commit() {
    if (sending || busy || !valid) return;
    setState('sending');
    const result = await save(goal).catch(() => 'unknown' as const);
    setState(result);
    if (result === 'acknowledged') close();
  }
  const content = (
    <div className="dm-panel w-full space-y-2.5 p-4">
      {child && <p className="line-clamp-3 text-sm text-da-ink-2 [overflow-wrap:anywhere]">{childTitle}</p>}
      <Textarea
        ref={input}
        aria-label={child ? '仅补充给这个只读子任务' : '新的排队目标'}
        placeholder={child ? '仅补充给这个只读子任务' : undefined}
        value={goal}
        maxLength={limit}
        readOnly={frozen}
        onChange={event => {
          if (!frozen) {
            setState(null);
            setGoal(event.target.value);
          }
        }}
      />
      {child && state === 'rejected' && (
        <p role="alert" className="text-xs text-da-danger">
          未能追加指令。请检查子任务是否仍在运行。
        </p>
      )}
      {state === 'unknown' && (
        <p role="status" className="text-xs text-da-fg-muted">
          {child
            ? '指令尚未确认。重试将沿用同一条指令和操作标识。'
            : '上次编辑尚未确认，输入已冻结。核实完成前不能替换目标。'}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <Button size="sm" variant="primary" busy={sending} disabled={busy || !valid} onClick={() => void commit()}>
          {child ? (state === 'unknown' ? '核实并重试' : '发送指令') : frozen ? '核实上次编辑' : '保存排队目标'}
        </Button>
        <Button size="sm" variant="ghost" disabled={sending} onClick={close}>
          关闭编辑
        </Button>
      </div>
    </div>
  );
  return inline ? (
    content
  ) : (
    <Dialog
      open
      onOpenChange={open => {
        if (!open && !sending) close();
      }}
    >
      <DialogContent
        aria-describedby={undefined}
        className="designme-agent"
        onCloseAutoFocus={event => {
          if (!returnFocus) return;
          event.preventDefault();
          returnFocus();
        }}
      >
        <DialogTitle>{child ? '追加指令' : '编辑排队目标'}</DialogTitle>
        {content}
      </DialogContent>
    </Dialog>
  );
}

export function DelegatedInstructionButton({
  taskId,
  childId,
  title,
  disabled,
  send,
}: {
  taskId: string;
  childId: string;
  title: string;
  disabled: boolean;
  send: SteerDelegatedTask;
}) {
  const trigger = useRef<HTMLButtonElement>(null);
  const [operationId, setOperationId] = useState<string | null>(null);
  return (
    <>
      <Button
        ref={trigger}
        size="sm"
        variant="ghost"
        disabled={disabled}
        aria-label={`追加指令：${title}`}
        onClick={event => {
          event.stopPropagation();
          setOperationId(crypto.randomUUID());
        }}
        className="h-6 shrink-0 rounded-da-control bg-da-well/80 px-2.5 text-[11.5px] text-da-ink-2 hover:bg-da-well hover:text-da-ink pointer-coarse:min-h-11"
      >
        追加指令
      </Button>
      {operationId && (
        <InstructionEditor
          initialGoal=""
          childTitle={title}
          pending={null}
          busy={disabled}
          close={() => setOperationId(null)}
          returnFocus={() => trigger.current?.focus({ preventScroll: true })}
          save={async text => {
            const result = await send(taskId, childId, { operationId, content: text.trim() });
            // A lost response freezes the exact original instruction and ID for retry.
            if (result === 'rejected') setOperationId(crypto.randomUUID());
            return result;
          }}
        />
      )}
    </>
  );
}

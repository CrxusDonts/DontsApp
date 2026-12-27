import type { BackendComponents } from '@dontsapp/api-client';
import { Button } from '@dontsapp/ui/kit/button';
import { Dialog, DialogContent, DialogTitle, DialogTrigger } from '@dontsapp/ui/kit/dialog';
import { Clock3 } from 'lucide-react';
import { useRef, useState } from 'react';
import { AgentInternalLink } from '../navigation';
import type { PersonalTask } from '../runtime/task-stream';
import { formatLocalScheduleDate } from './schedule-time';

export const scheduleRunStatus = {
  queued: '等待执行',
  running: '运行中',
  stopping: '正在停止',
  waiting_confirmation: '等待确认',
  completed: '已完成',
  blocked: '受阻',
  cancelled: '已取消',
} satisfies Record<BackendComponents['schemas']['AgentScheduleRun']['status'], string>;

export function ScheduleRunEvent({
  task,
  trigger,
}: {
  task: PersonalTask;
  trigger: NonNullable<PersonalTask['scheduleTrigger']>;
}) {
  const [open, setOpen] = useState(false);
  const navigating = useRef(false);
  return (
    <section
      aria-label="定时任务已触发"
      className="my-2 rounded-da-tile border-s-2 border-da-accent-fg bg-da-well/55 px-3.5 py-2.5"
    >
      <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-da-ink-2">
        <Clock3 aria-hidden className="size-3.5 text-da-accent-fg" />
        <span className="font-semibold text-da-ink">定时任务已触发</span>
        <time dateTime={trigger.scheduledFor} className="da-tabular">
          原定 {formatLocalScheduleDate(trigger.scheduledFor)}
        </time>
      </div>
      <div className="mt-1 flex flex-wrap items-baseline gap-x-3">
        <p className="m-0 min-w-0 break-words text-sm">{trigger.instruction}</p>
        <Dialog
          open={open}
          onOpenChange={next => {
            if (next) navigating.current = false;
            setOpen(next);
          }}
        >
          <DialogTrigger asChild>
            <Button
              variant="ghost"
              size="sm"
              className="h-auto px-0 py-1 text-xs text-da-accent-fg underline-offset-4 hover:bg-transparent hover:underline"
            >
              查看本次运行
            </Button>
          </DialogTrigger>
          <DialogContent
            size="sm"
            aria-describedby={undefined}
            className="designme-agent"
            onCloseAutoFocus={event => {
              if (navigating.current) event.preventDefault();
            }}
          >
            <DialogTitle>本次定时运行</DialogTitle>
            <p className="m-0 break-words font-medium">{trigger.instruction}</p>
            <dl className="grid grid-cols-[auto_1fr] items-baseline gap-x-3 gap-y-2 text-sm">
              <dt className="text-muted-foreground">状态</dt>
              <dd>{scheduleRunStatus[task.status]}</dd>
              <dt className="text-muted-foreground">计划时间</dt>
              <dd>{formatLocalScheduleDate(trigger.scheduledFor)}</dd>
              <dt className="text-muted-foreground">创建时间</dt>
              <dd>{formatLocalScheduleDate(task.createdAt)}</dd>
            </dl>
            <div className="flex flex-wrap gap-4 text-sm">
              <AgentInternalLink
                className="text-da-accent-fg hover:underline"
                href={'/agent?' + new URLSearchParams({ c: task.conversationId, task: trigger.createdByTaskId })}
                onClick={() => {
                  navigating.current = true;
                  setOpen(false);
                }}
              >
                查看原会话计划
              </AgentInternalLink>
              <AgentInternalLink
                className="text-da-accent-fg hover:underline"
                href={'/agent?' + new URLSearchParams({ view: 'runs', schedule: trigger.scheduleId })}
                onClick={() => {
                  navigating.current = true;
                  setOpen(false);
                }}
              >
                计划运行记录
              </AgentInternalLink>
            </div>
          </DialogContent>
        </Dialog>
      </div>
      {task.goal !== trigger.instruction && (
        <p className="mt-1 text-xs text-muted-foreground">当前任务目标 · {task.goal}</p>
      )}
    </section>
  );
}

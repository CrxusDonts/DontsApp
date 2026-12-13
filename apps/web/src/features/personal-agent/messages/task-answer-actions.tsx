import type { BackendComponents } from '@dontsapp/api-client';
import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import {
  ArrowDownToLine,
  Check,
  Copy,
  CornerDownLeft,
  FilePlus2,
  Gauge,
  GitCommitHorizontal,
  Network,
  Replace,
  SlidersHorizontal,
  Sparkles,
  Workflow,
} from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import type { AgentInsertMode } from '../../editor/selection/ask-agent-context';
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from '../designme/dropdown-menu';
import { MessageAction } from '../designme/message';
import { useCopy } from '../designme/use-copy';
import { visualFollowUpPrompt } from './interactive-answer';

export function CopyButton({
  text,
  label,
  compact = false,
}: {
  text: string;
  label: string;
  compact?: boolean | undefined;
}) {
  const { state, copy } = useCopy();
  return (
    <>
      <MessageAction label={label} className={compact ? 'size-6' : undefined} onClick={() => void copy(text)}>
        {state === 'copied' ? (
          <Check aria-hidden className="text-da-success motion-safe:animate-[da-check-pop_180ms_var(--da-ease-out)]" />
        ) : (
          <Copy aria-hidden />
        )}
      </MessageAction>
      <span
        role="status"
        className={cn(
          'text-xs',
          state === 'copied'
            ? 'text-da-success motion-safe:animate-[da-content-enter_140ms_var(--da-ease-out)]'
            : 'text-da-danger',
        )}
      >
        {state === 'copied' ? '已复制' : state === 'error' ? '复制失败，请重试' : ''}
      </span>
    </>
  );
}
type ReflowFeedback = 'cursor' | 'append' | 'replace' | 'create_page';

export function AnswerReflowActions({
  markdown,
  canReplaceSelection,
  onInsertToDocument,
  onCreatePageFromAnswer,
}: {
  markdown: string;
  canReplaceSelection: boolean;
  onInsertToDocument?: ((markdown: string, mode: AgentInsertMode) => void | Promise<void>) | undefined;
  onCreatePageFromAnswer?: ((markdown: string) => void | Promise<void>) | undefined;
}) {
  const [feedback, setFeedback] = useState<ReflowFeedback | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [pendingAction, setPendingAction] = useState<ReflowFeedback | null>(null);
  const inFlight = useRef(false);
  const mounted = useRef(true);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(
    () => () => {
      mounted.current = false;
      if (timer.current !== null) clearTimeout(timer.current);
    },
    [],
  );

  const clearTimer = () => {
    if (timer.current !== null) {
      clearTimeout(timer.current);
      timer.current = null;
    }
  };

  const showFeedback = (kind: ReflowFeedback) => {
    if (!mounted.current) return;
    clearTimer();
    setError(null);
    setFeedback(kind);
    timer.current = setTimeout(() => {
      if (mounted.current) setFeedback(null);
      timer.current = null;
    }, 2000);
  };

  const showError = (err: unknown) => {
    if (!mounted.current) return;
    clearTimer();
    setFeedback(null);
    setError(err instanceof Error && err.message.trim() ? err.message : '操作未能完成，请重试。');
  };

  const runAction = (kind: ReflowFeedback, fn: () => void | Promise<void>) => {
    if (inFlight.current) return;
    setError(null);
    try {
      const result = fn();
      if (result && typeof (result as Promise<unknown>).then === 'function') {
        inFlight.current = true;
        setPendingAction(kind);
        void (result as Promise<unknown>)
          .then(
            () => showFeedback(kind),
            err => showError(err),
          )
          .finally(() => {
            inFlight.current = false;
            if (mounted.current) setPendingAction(null);
          });
      } else {
        showFeedback(kind);
      }
    } catch (err) {
      showError(err);
    }
  };

  const statusText = feedback === null ? '' : feedback === 'create_page' ? '已存为新页' : '已插入';
  const actionsDisabled = pendingAction !== null;

  return (
    <>
      {onInsertToDocument && (
        <>
          <Button
            size="sm"
            variant="ghost"
            aria-label="插入光标"
            disabled={actionsDisabled}
            busy={pendingAction === 'cursor'}
            onClick={() => runAction('cursor', () => onInsertToDocument(markdown, 'cursor'))}
          >
            {feedback === 'cursor' ? <Check aria-hidden className="text-da-primary" /> : <CornerDownLeft aria-hidden />}
            插入光标
          </Button>
          <Button
            size="sm"
            variant="ghost"
            aria-label="追加文末"
            disabled={actionsDisabled}
            busy={pendingAction === 'append'}
            onClick={() => runAction('append', () => onInsertToDocument(markdown, 'append'))}
          >
            {feedback === 'append' ? (
              <Check aria-hidden className="text-da-primary" />
            ) : (
              <ArrowDownToLine aria-hidden />
            )}
            追加文末
          </Button>
          {canReplaceSelection && (
            <Button
              size="sm"
              variant="ghost"
              aria-label="替换选区"
              disabled={actionsDisabled}
              busy={pendingAction === 'replace'}
              className="text-da-accent-fg hover:bg-da-accent-soft hover:text-da-accent-fg"
              onClick={() => runAction('replace', () => onInsertToDocument(markdown, 'replace'))}
            >
              {feedback === 'replace' ? <Check aria-hidden className="text-da-success" /> : <Replace aria-hidden />}
              替换选区
            </Button>
          )}
        </>
      )}
      {onCreatePageFromAnswer && (
        <Button
          size="sm"
          variant="ghost"
          aria-label="存为新页"
          disabled={actionsDisabled}
          busy={pendingAction === 'create_page'}
          onClick={() => runAction('create_page', () => onCreatePageFromAnswer(markdown))}
        >
          {feedback === 'create_page' ? <Check aria-hidden className="text-da-primary" /> : <FilePlus2 aria-hidden />}
          存为新页
        </Button>
      )}
      <span role="status" className="text-xs text-da-fg-muted">
        {statusText}
      </span>
      {error && (
        <span role="alert" className="text-xs text-da-danger">
          {error}
        </span>
      )}
    </>
  );
}

export const QUICK_VISUAL_FOLLOW_UP_OPTIONS = [
  {
    id: 'mindmap',
    label: '思维导图',
    icon: Network,
    prompt: '请把所选回答整理成思维导图（dontsapp-mindmap），保留核心结构与要点',
  },
  {
    id: 'timeline',
    label: '时间线',
    icon: GitCommitHorizontal,
    prompt: '请把所选回答整理成时间线（dontsapp-timeline），突出关键阶段与进展',
  },
  {
    id: 'metrics',
    label: '指标卡',
    icon: Gauge,
    prompt: '请把所选回答的核心结论提炼成指标卡（dontsapp-metrics）总览',
  },
  {
    id: 'mermaid',
    label: '流程图',
    icon: Workflow,
    prompt: '请把所选回答的核心流程或架构画成 Mermaid 图',
  },
  {
    id: 'widget',
    label: '交互演示',
    icon: SlidersHorizontal,
    prompt: '请把所选回答做成交互演示，让我切换条件、比较结果和原因。',
  },
] as const;

type UsedSource = BackendComponents['schemas']['AgentUsedSource'];

export type QuickVisualFollowUp = (prompt: string, sources?: readonly UsedSource[]) => void | Promise<unknown>;

export function QuickVisualFollowUpMenu({
  onQuickVisualFollowUp,
  markdown,
  sources,
  disabled = false,
}: {
  onQuickVisualFollowUp: QuickVisualFollowUp;
  markdown: string;
  sources?: readonly UsedSource[] | undefined;
  disabled?: boolean | undefined;
}) {
  const [pending, setPending] = useState(false);
  const inFlight = useRef(false);
  const mounted = useRef(true);

  useEffect(
    () => () => {
      mounted.current = false;
    },
    [],
  );

  function trigger(prompt: string) {
    if (disabled || inFlight.current) return;
    try {
      const result = onQuickVisualFollowUp(visualFollowUpPrompt(prompt, markdown), sources);
      if (result && typeof (result as Promise<unknown>).then === 'function') {
        inFlight.current = true;
        setPending(true);
        void (result as Promise<unknown>)
          .catch(() => {})
          .finally(() => {
            inFlight.current = false;
            if (mounted.current) setPending(false);
          });
      }
    } catch {
      /* Follow-up errors are surfaced by the conversation submission flow. */
    }
  }

  return (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>
        <Button
          size="sm"
          variant="ghost"
          aria-label="转为图解"
          disabled={disabled || pending}
          busy={pending}
          className="h-7 gap-1 px-2 text-xs text-da-ink-2 hover:bg-da-well hover:text-da-ink"
        >
          <Sparkles aria-hidden className="size-3.5" />
          转为图解
        </Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="start">
        {QUICK_VISUAL_FOLLOW_UP_OPTIONS.map(option => {
          const Icon = option.icon;
          return (
            <DropdownMenuItem key={option.id} disabled={disabled || pending} onSelect={() => trigger(option.prompt)}>
              <Icon aria-hidden />
              {option.label}
            </DropdownMenuItem>
          );
        })}
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

import type { BackendComponents } from '@dontsapp/api-client';
import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { QueryClientContext } from '@tanstack/react-query';
import {
  ArrowDownToLine,
  BookmarkPlus,
  Check,
  ChevronDown,
  Copy,
  CornerDownLeft,
  ExternalLink,
  FilePlus2,
  Gauge,
  GitCommitHorizontal,
  Inbox,
  Network,
  Replace,
  SlidersHorizontal,
  Sparkles,
  Workflow,
} from 'lucide-react';
import { motion } from 'motion/react';
import { useContext, useEffect, useRef, useState } from 'react';
import { useBackendClient } from '../../../app/providers';
import { queryKeys } from '../../../app/query-keys';
import { useCopyState } from '../../../ui/copy-text';
import { createCaptureApi } from '../../captures/capture-api';
import type { DocumentTreeItem } from '../../documents/document-contract';
import { createDocumentApi } from '../../documents/use-document';
import type { AgentInsertMode } from '../../editor/selection/ask-agent-context';
import { MessageAction } from '../designme/message';
import { useAgentNavigate } from '../navigation';
import { visualFollowUpPrompt } from './interactive-answer';

const ACTION_TRIGGER_CLASS =
  'h-7 gap-1 rounded-da-ribbon px-2 text-xs font-medium text-da-fg-muted transition-colors duration-(--da-dur-fast) hover:bg-da-hover hover:text-da-fg pointer-coarse:min-h-10 [&_svg]:size-3.5';

export function extractCapturePayload(markdown: string): { title?: string; rawText: string } {
  const trimmed = markdown.trim();
  const lines = trimmed.split(/\r?\n/);
  if (lines.length > 0) {
    const match = /^\s*#{1,6}\s+(.+)$/.exec(lines[0]!);
    if (match) {
      const heading = match[1]!.replace(/[`*_~[\]]/g, '').trim();
      const rest = lines.slice(1).join('\n').trim();
      if (heading.length > 0) {
        const safeTitle = Array.from(heading).slice(0, 120).join('');
        const body = rest.length > 0 ? rest : trimmed;
        return {
          title: safeTitle,
          rawText: Array.from(body).slice(0, 20000).join(''),
        };
      }
    }
  }
  return {
    rawText: Array.from(trimmed).slice(0, 20000).join(''),
  };
}

function derivePageTitle(markdown: string): string {
  const heading = markdown.match(/^\s*#{1,6}\s+(.+)$/m)?.[1];
  const firstLine =
    heading ??
    markdown
      .split(/\r?\n/)
      .map(line => line.trim())
      .find(Boolean) ??
    '';
  const cleaned = firstLine
    .replace(/^[-*+>\s]+/, '')
    .replace(/[`*_~[\]]/g, '')
    .trim();
  return cleaned ? Array.from(cleaned).slice(0, 48).join('') : 'AI 生成页面';
}

export function CopyButton({
  text,
  label,
  compact = false,
}: {
  text: string;
  label: string;
  compact?: boolean | undefined;
}) {
  const { state, copy } = useCopyState();
  const reduced = usePrefersReducedMotion();
  return (
    <>
      <MessageAction label={label} className={compact ? 'size-6' : undefined} onClick={() => void copy(text)}>
        {state === 'copied' ? (
          <motion.span
            initial={reduced ? false : { opacity: 0, scale: 0.65 }}
            animate={{ opacity: 1, scale: 1 }}
            transition={reduced ? { duration: 0 } : DA_SPRINGS.bouncy}
            className="inline-flex"
          >
            <Check aria-hidden className="size-3.5 text-da-success" />
          </motion.span>
        ) : (
          <Copy aria-hidden className="size-3.5" />
        )}
      </MessageAction>
      <motion.span
        key={state}
        role="status"
        initial={state === 'copied' && !reduced ? { opacity: 0 } : false}
        animate={{ opacity: 1 }}
        transition={{ duration: DA_DURATIONS.overlay, ease: 'easeOut' }}
        className={cn(
          'text-xs',
          state === 'idle' && 'sr-only',
          state === 'copied' ? 'text-da-success' : 'text-da-danger',
        )}
      >
        {state === 'copied' ? '已复制' : state === 'error' ? '复制失败，请重试' : ''}
      </motion.span>
    </>
  );
}

type SaveMenuFeedback = 'cursor' | 'append' | 'replace' | 'create_page' | 'save_capture';

export type SaveAnswerCapturePayload = {
  title?: string;
  rawText: string;
  clientOperationId: string;
};

export function SaveAnswerMenu({
  markdown,
  canReplaceSelection,
  onInsertToDocument,
  onCreatePageFromAnswer,
  onSaveCapture,
  onOpenCapture,
  onOpenDocument,
}: {
  markdown: string;
  canReplaceSelection: boolean;
  onInsertToDocument?: ((markdown: string, mode: AgentInsertMode) => void | Promise<void>) | undefined;
  onCreatePageFromAnswer?: ((markdown: string) => string | void | Promise<string | void>) | undefined;
  onSaveCapture?: ((payload: SaveAnswerCapturePayload) => Promise<{ id: string }>) | undefined;
  onOpenCapture?: ((captureId: string) => void) | undefined;
  onOpenDocument?: ((documentId: string) => void) | undefined;
}) {
  const backend = useBackendClient();
  const navigateInternal = useAgentNavigate();
  const queryClient = useContext(QueryClientContext);

  const [feedback, setFeedback] = useState<SaveMenuFeedback | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [pendingAction, setPendingAction] = useState<SaveMenuFeedback | null>(null);
  const [savedCaptureId, setSavedCaptureId] = useState<string | null>(null);
  const [createdPageId, setCreatedPageId] = useState<string | null>(null);
  const [createdViaExternal, setCreatedViaExternal] = useState(false);

  const inFlight = useRef(false);
  const mounted = useRef(true);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const pendingCaptureOpIdRef = useRef<string | null>(null);
  const pendingPageOpIdRef = useRef<string | null>(null);

  useEffect(() => {
    setSavedCaptureId(null);
    setCreatedPageId(null);
    setCreatedViaExternal(false);
    pendingCaptureOpIdRef.current = null;
    pendingPageOpIdRef.current = null;
  }, [markdown]);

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

  const showFeedback = (kind: SaveMenuFeedback) => {
    if (!mounted.current) return;
    clearTimer();
    setError(null);
    setFeedback(kind);
    timer.current = setTimeout(() => {
      if (mounted.current) setFeedback(null);
      timer.current = null;
    }, 2500);
  };

  const showError = (err: unknown, fallback = '操作未能完成，请重试。') => {
    if (!mounted.current) return;
    clearTimer();
    setFeedback(null);
    setError(err instanceof Error && err.message.trim() ? err.message : fallback);
  };

  const runAction = (kind: SaveMenuFeedback, fn: () => unknown | Promise<unknown>, fallbackError?: string) => {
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
            err => showError(err, fallbackError),
          )
          .finally(() => {
            inFlight.current = false;
            if (mounted.current) setPendingAction(null);
          });
      } else {
        showFeedback(kind);
      }
    } catch (err) {
      showError(err, fallbackError);
    }
  };

  const handleCaptureItem = () => {
    if (savedCaptureId) {
      if (onOpenCapture) {
        onOpenCapture(savedCaptureId);
      } else {
        navigateInternal(`/captures/${encodeURIComponent(savedCaptureId)}`);
      }
      return;
    }
    runAction(
      'save_capture',
      async () => {
        const opId = pendingCaptureOpIdRef.current ?? (pendingCaptureOpIdRef.current = crypto.randomUUID());
        const extracted = extractCapturePayload(markdown);
        const payload: SaveAnswerCapturePayload = {
          clientOperationId: opId,
          rawText: extracted.rawText,
          ...(extracted.title ? { title: extracted.title } : {}),
        };
        if (onSaveCapture) {
          const created = await onSaveCapture(payload);
          if (!mounted.current) return;
          pendingCaptureOpIdRef.current = null;
          setSavedCaptureId(created.id);
          return;
        }
        const created = await createCaptureApi(backend).create(payload);
        if (!mounted.current) return;
        pendingCaptureOpIdRef.current = null;
        setSavedCaptureId(created.id);
        window.dispatchEvent(new CustomEvent('dontsapp:capture-created', { detail: created.capture }));
      },
      '保存收集卡片失败，请重试。',
    );
  };

  const handlePageItem = () => {
    if (createdPageId) {
      if (onOpenDocument) {
        onOpenDocument(createdPageId);
      } else {
        navigateInternal(`/documents/${encodeURIComponent(createdPageId)}`);
      }
      return;
    }
    if (createdViaExternal) return;
    runAction(
      'create_page',
      async () => {
        if (onCreatePageFromAnswer) {
          const result = await onCreatePageFromAnswer(markdown);
          if (!mounted.current) return;
          if (typeof result === 'string' && result.length > 0) {
            setCreatedPageId(result);
          } else {
            setCreatedViaExternal(true);
          }
          return;
        }
        const trimmed = markdown.trim();
        if (!trimmed) return;
        const opId = pendingPageOpIdRef.current ?? (pendingPageOpIdRef.current = crypto.randomUUID());
        const { fromMarkdown, repairMissingBlockIds } = await import('@dontsapp/editor');
        const content = repairMissingBlockIds(fromMarkdown(trimmed).content);
        const doc = await createDocumentApi(backend).createDocument({
          operationId: opId,
          title: derivePageTitle(trimmed),
          content,
          parentId: null,
        });
        if (!mounted.current) return;
        pendingPageOpIdRef.current = null;
        setCreatedPageId(doc.id);
        if (queryClient) {
          queryClient.setQueryData(queryKeys.documents.detail(doc.id), doc);
          queryClient.setQueryData<readonly DocumentTreeItem[] | undefined>(queryKeys.documents.tree, current => {
            if (!Array.isArray(current) || current.some(item => item.id === doc.id)) return current;
            const nextPos =
              current.reduce((max, item) => Math.max(max, typeof item.position === 'number' ? item.position : 0), -1) +
              1;
            return [
              ...current,
              {
                id: doc.id,
                ...(doc.ownerId === undefined ? {} : { ownerId: doc.ownerId }),
                title: doc.title,
                parentId: null,
                position: nextPos,
                sortOrder: String(nextPos).padStart(8, '0'),
                manualSortOrder: true,
                revision: doc.revision,
              },
            ];
          });
          void queryClient.invalidateQueries({ queryKey: queryKeys.documents.tree });
        }
        if (onOpenDocument) {
          onOpenDocument(doc.id);
        } else {
          navigateInternal(`/documents/${encodeURIComponent(doc.id)}`);
        }
      },
      '无法从回答创建页面，请重试。',
    );
  };

  const statusText =
    feedback === null
      ? ''
      : feedback === 'save_capture'
        ? '已存为收集卡片'
        : feedback === 'create_page'
          ? '已存为新页'
          : '已插入';
  const actionsDisabled = pendingAction !== null;

  return (
    <>
      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <Button
            type="button"
            size="sm"
            variant="ghost"
            aria-label="保存到"
            disabled={actionsDisabled}
            busy={actionsDisabled}
            className={ACTION_TRIGGER_CLASS}
          >
            <BookmarkPlus aria-hidden className="size-3.5" />
            保存到
            <ChevronDown aria-hidden className="size-3!" />
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="start">
          <DropdownMenuItem disabled={actionsDisabled} onSelect={handleCaptureItem}>
            {savedCaptureId ? <ExternalLink aria-hidden /> : <Inbox aria-hidden />}
            {pendingAction === 'save_capture' ? '保存中…' : savedCaptureId ? '查看卡片' : '存为收集卡片'}
          </DropdownMenuItem>
          <DropdownMenuItem disabled={actionsDisabled || createdViaExternal} onSelect={handlePageItem}>
            {createdPageId ? (
              <ExternalLink aria-hidden />
            ) : createdViaExternal ? (
              <Check aria-hidden />
            ) : (
              <FilePlus2 aria-hidden />
            )}
            {createdPageId ? '打开新页' : createdViaExternal ? '已存为新页' : '存为新页'}
          </DropdownMenuItem>
          {onInsertToDocument && (
            <>
              <DropdownMenuSeparator />
              <DropdownMenuItem
                disabled={actionsDisabled}
                onSelect={() => runAction('cursor', () => onInsertToDocument(markdown, 'cursor'))}
              >
                <CornerDownLeft aria-hidden />
                插入光标
              </DropdownMenuItem>
              <DropdownMenuItem
                disabled={actionsDisabled}
                onSelect={() => runAction('append', () => onInsertToDocument(markdown, 'append'))}
              >
                <ArrowDownToLine aria-hidden />
                追加文末
              </DropdownMenuItem>
              {canReplaceSelection && (
                <DropdownMenuItem
                  disabled={actionsDisabled}
                  onSelect={() => runAction('replace', () => onInsertToDocument(markdown, 'replace'))}
                >
                  <Replace aria-hidden />
                  替换选区
                </DropdownMenuItem>
              )}
            </>
          )}
        </DropdownMenuContent>
      </DropdownMenu>
      <span role="status" className={cn('text-xs text-da-fg-muted', !statusText && 'sr-only')}>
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
          className={ACTION_TRIGGER_CLASS}
        >
          <Sparkles aria-hidden className="size-3.5" />
          转为图解
          <ChevronDown aria-hidden className="size-3!" />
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

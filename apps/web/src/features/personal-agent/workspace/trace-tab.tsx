import { Button } from '@dontsapp/ui/kit/button';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { Activity, ChevronsUpDown } from 'lucide-react';
import { useEffect, useMemo, useRef, useState } from 'react';
import { InlineNotice } from '../../../ui/inline-notice';
import { TraceView } from '../designme/trace-view';
import { type AgentDelegatedTaskDetail, computeAfterStep, mergeDelegatedSteps } from '../messages/delegated-task-meta';
import type { ExecutionApi, ExecutionItem } from '../messages/execution-item';
import { formatRawJson } from '../messages/execution-semantics';
import { formatCompactDuration } from '../overview/overview-summary';
import type { PersonalAgentApi } from '../personal-agent-api';
import type { PersonalTask } from '../runtime/task-stream';
import { type AgentTraceSpan, buildTaskTraceSpans } from './trace-builder';
import { type LoadedExecutionItemDetail, TaskInspectorMetadata, TraceExecutionItemCard } from './trace-inspector-cards';

interface CachedExecutionPage {
  items: ExecutionItem[];
  nextCursor?: string | undefined;
  loaded: boolean;
}

export interface TraceTabProps {
  task: PersonalTask | null;
  active: boolean;
  scope?: string | undefined;
  executionApi?: ExecutionApi | undefined;
  readDelegatedTaskDetail?: PersonalAgentApi['delegatedTaskDetail'] | undefined;
  onSelectSubagent?: ((taskId: string, childId: string) => void) | undefined;
  onOpenWorkspaceFile?: ((taskId: string, filePath: string) => void) | undefined;
  onOpenMaterial?: ((taskId: string, materialId: string) => void) | undefined;
}

export function TraceTab({
  task,
  active,
  scope,
  executionApi,
  readDelegatedTaskDetail,
  onSelectSubagent,
  onOpenWorkspaceFile,
  onOpenMaterial,
}: TraceTabProps) {
  const cacheKey = task ? `${scope ?? ''}:${task.id}:${task.goalRevision}` : '';
  const [cacheByKey, setCacheByKey] = useState<Record<string, CachedExecutionPage>>({});
  const [loading, setLoading] = useState(false);
  const [loadingMore, setLoadingMore] = useState(false);
  const [fetchError, setFetchError] = useState(false);
  const [reloadSeq, setReloadSeq] = useState(0);

  const { delegatedDetails, loadingChildIds, toggleChild } = useTraceChildren(
    cacheKey,
    task,
    active,
    readDelegatedTaskDetail,
  );

  const trace = useRef<HTMLDivElement>(null);
  const [selectedItemId, setSelectedItemId] = useState<string | null>(null);
  const [itemDetails, setItemDetails] = useState<Record<string, LoadedExecutionItemDetail>>({});

  // Reset per-task selection when switching task
  useEffect(() => {
    setSelectedItemId(null);
    setFetchError(false);
  }, [cacheKey]);

  const cachedPage = cacheKey ? cacheByKey[cacheKey] : undefined;
  const isRunningTask = task?.status === 'running' || task?.status === 'stopping';
  const taskToolSignature = `${task?.status ?? ''}:${task?.toolCalls ?? 0}:${task?.executionUsage?.toolAttempts ?? 0}:${task?.delegatedTasks?.length ?? 0}`;

  // Lazy-fetch execution-items ONLY when active; preserve previous items during refresh (zero skeleton flash)
  useEffect(() => {
    if (!active || !task || !cacheKey || !executionApi?.executionItems) return;
    const controller = new AbortController();
    setLoading(true);
    setFetchError(false);

    void executionApi
      .executionItems(task.id, undefined, controller.signal)
      .then(page => {
        if (controller.signal.aborted) return;
        setCacheByKey(prev => {
          const existing = prev[cacheKey];
          if (existing && page.nextCursor && page.items.length > 0) {
            const boundary = page.items.at(-1)!;
            const idx = existing.items.findIndex(item => item.id === boundary.id);
            if (idx >= 0) {
              return {
                ...prev,
                [cacheKey]: {
                  items: [...page.items, ...existing.items.slice(idx + 1)],
                  nextCursor: existing.nextCursor,
                  loaded: true,
                },
              };
            }
          }
          return {
            ...prev,
            [cacheKey]: {
              items: page.items,
              nextCursor: page.nextCursor,
              loaded: true,
            },
          };
        });
      })
      .catch(() => {
        if (!controller.signal.aborted) setFetchError(true);
      })
      .finally(() => {
        if (!controller.signal.aborted) setLoading(false);
      });

    return () => controller.abort();
  }, [active, task?.id, cacheKey, executionApi, reloadSeq, isRunningTask, taskToolSignature]);

  const loadEarlier = async () => {
    if (!task || !cacheKey || !executionApi?.executionItems || !cachedPage?.nextCursor || loadingMore) return;
    setLoadingMore(true);
    try {
      const page = await executionApi.executionItems(task.id, cachedPage.nextCursor);
      setCacheByKey(prev => {
        const existing = prev[cacheKey];
        if (!existing) return prev;
        return {
          ...prev,
          [cacheKey]: {
            items: [...existing.items, ...page.items],
            nextCursor: page.nextCursor,
            loaded: true,
          },
        };
      });
    } catch {
      setFetchError(true);
    } finally {
      setLoadingMore(false);
    }
  };

  // Merge fetched execution-items with live SSE activity events
  const mergedItems = useMemo(() => {
    if (!task) return [];
    const live = (task.activityEvents ?? []).flatMap(event =>
      event.payload.executionItem ? [event.payload.executionItem] : [],
    );
    const byId = new Map<string, ExecutionItem>();
    for (const item of [...[...(cachedPage?.items ?? [])].reverse(), ...live]) {
      const existing = byId.get(item.id);
      if (!existing || item.revision >= existing.revision) byId.set(item.id, item);
    }
    return [...byId.values()].sort((a, b) => Date.parse(a.startedAt) - Date.parse(b.startedAt));
  }, [task, cachedPage?.items]);

  const built = useMemo(() => {
    if (!task) return null;
    return buildTaskTraceSpans({
      task,
      executionItems: mergedItems,
      delegatedDetails,
      loadingChildIds,
    });
  }, [task, mergedItems, delegatedDetails, loadingChildIds]);

  const handleSelectSpan = (span: AgentTraceSpan) => {
    const meta = span.meta;
    if (!meta) return;
    if (meta.kind === 'subagent' || meta.kind === 'subagent_step') {
      onSelectSubagent?.(meta.taskId, meta.childId);
      return;
    }
    if (meta.kind === 'execution_item') {
      setSelectedItemId(prev => (prev === meta.itemId ? null : meta.itemId));
    }
  };

  const selectedItem = selectedItemId ? (mergedItems.find(item => item.id === selectedItemId) ?? null) : null;
  function detailKey(item: ExecutionItem) {
    return JSON.stringify([cacheKey, item.id, item.revision]);
  }
  const selectedItemDetail = selectedItem ? itemDetails[detailKey(selectedItem)] : undefined;

  const handleLoadItemDetail = (item: ExecutionItem) => {
    const key = detailKey(item);
    if (!executionApi?.executionItem || itemDetails[key]?.loading) return;
    setItemDetails(prev => ({ ...prev, [key]: { loading: true, error: false } }));
    void executionApi
      .executionItem(item.taskId, item.id)
      .then(detail => {
        setItemDetails(prev => ({
          ...prev,
          [key]: {
            loading: false,
            error: false,
            input: detail.input ? formatRawJson(detail.input) : undefined,
            output: detail.output ? formatRawJson(detail.output) : undefined,
            inputTruncated: detail.inputTruncated,
            outputTruncated: detail.outputTruncated,
          },
        }));
      })
      .catch(() => {
        setItemDetails(prev => ({ ...prev, [key]: { loading: false, error: true } }));
      });
  };

  if (!task || !built) {
    return (
      <div className="flex flex-1 items-center justify-center bg-transparent p-6">
        <div className="dm-panel max-w-72 p-6 text-center">
          <Activity aria-hidden className="mx-auto mb-2.5 size-6 text-da-ink-3" />
          <h3 className="m-0 text-[13.5px] font-semibold text-da-ink">暂无执行过程</h3>
          <p className="m-0 mt-1.5 text-xs leading-5 text-da-ink-2">
            发起任务后，可在此查看每步耗时分布、参数结果、用量与关联材料。
          </p>
        </div>
      </div>
    );
  }

  const subagentCount = task.delegatedTasks?.length ?? 0;
  const durationLabel = formatCompactDuration(task.activeMillis ?? 0);
  const summaryStats = [
    subagentCount > 0 ? `${subagentCount} 子智能体` : null,
    `模型 ${built.modelAttempts} 次`,
    `工具 ${built.toolAttempts} 次`,
  ]
    .filter(Boolean)
    .join(' · ');

  function closeDetail() {
    setSelectedItemId(null);
    trace.current?.querySelector<HTMLElement>('[role=treeitem][aria-selected=true]')?.focus({ preventScroll: true });
  }

  return (
    <div className="flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden bg-transparent">
      <div className="flex min-h-0 min-w-0 flex-1 flex-col gap-3 overflow-x-hidden overflow-y-auto px-4 py-3.5">
        {(loading || cachedPage?.nextCursor || !built.spans.length) && (
          <div className="flex min-w-0 shrink-0 flex-wrap items-center gap-2 text-xs text-da-fg-muted">
            {!built.spans.length && (
              <span>
                {[
                  task.modelName,
                  summaryStats,
                  durationLabel,
                  built.totalTokens ? `${built.totalTokens.toLocaleString('zh-CN')} tok` : null,
                ]
                  .filter(Boolean)
                  .join(' · ')}
              </span>
            )}
            {loading && (
              <span role="status" className="inline-flex items-center gap-1 text-[11.5px] text-da-ink-2">
                <Spinner size="sm" className="text-da-accent-fg" />
                同步中
              </span>
            )}
            {cachedPage?.nextCursor && (
              <Button
                size="sm"
                variant="ghost"
                busy={loadingMore}
                className="h-6 gap-1 rounded-da-ribbon border-[0.5px] border-da-hairline bg-da-well/50 px-2.5 text-[11.5px] text-da-ink-2 hover:bg-da-well hover:text-da-ink"
                onClick={() => void loadEarlier()}
              >
                <ChevronsUpDown aria-hidden className="size-3" />
                加载更早步骤
              </Button>
            )}
          </div>
        )}

        {fetchError && built.spans.length === 0 && (
          <InlineNotice
            tone="error"
            action={
              <Button size="sm" variant="ghost" onClick={() => setReloadSeq(value => value + 1)}>
                重试
              </Button>
            }
          >
            无法读取执行过程，请稍后重试。
          </InlineNotice>
        )}

        <TraceView
          key={cacheKey}
          ref={trace}
          titleText={task.modelName?.trim() || '执行过程'}
          statusText={summaryStats}
          elapsed={durationLabel || undefined}
          startedAt={built.t0Ms}
          spans={built.spans}
          active={active}
          emptyLabel="暂无执行步骤"
          selectedSpanId={selectedItem ? `item:${selectedItem.id}` : null}
          onSelectSpan={handleSelectSpan}
          onToggleSpan={(span, open) => {
            if (span.meta?.kind === 'subagent') toggleChild(span.meta.childId, open);
          }}
          onCloseDetail={closeDetail}
          className="max-h-[min(64vh,640px)]"
        />

        {selectedItem && (
          <div
            className="grid min-w-0 shrink-0 grid-cols-1"
            onKeyDown={event => {
              if (event.key !== 'Escape') return;
              event.preventDefault();
              event.stopPropagation();
              closeDetail();
            }}
          >
            <TraceExecutionItemCard
              taskId={task.id}
              item={selectedItem}
              detail={selectedItemDetail}
              executionApi={executionApi}
              onClose={closeDetail}
              onOpenWorkspaceFile={onOpenWorkspaceFile}
              onLoadDetail={handleLoadItemDetail}
            />
          </div>
        )}

        <TaskInspectorMetadata task={task} onOpenMaterial={onOpenMaterial} />
      </div>
    </div>
  );
}

// A child can keep the same id while a running step changes to a finished step.
// Follow only branches the user opened, and resume before the first running step.
function useTraceChildren(
  cacheKey: string,
  task: PersonalTask | null,
  active: boolean,
  read: TraceTabProps['readDelegatedTaskDetail'],
) {
  const [delegatedDetails, setDetails] = useState<Record<string, AgentDelegatedTaskDetail>>({});
  const [loadingChildIds, setLoading] = useState<ReadonlySet<string>>(new Set());
  const [branches, setBranches] = useState({ key: cacheKey, ids: new Set<string>() });
  const requests = useRef(new Map<string, { controller: AbortController; version: number; status: string }>());

  useEffect(() => {
    setDetails({});
    setLoading(new Set());
    setBranches({ key: cacheKey, ids: new Set() });
    return () => {
      for (const { controller } of requests.current.values()) controller.abort();
      requests.current.clear();
    };
  }, [cacheKey]);

  function toggleChild(id: string, open: boolean) {
    setBranches(prev => {
      const ids = new Set(prev.ids);
      if (open) ids.add(id);
      else ids.delete(id);
      return { key: cacheKey, ids };
    });
  }

  useEffect(() => {
    if (!active || !task || !read || branches.key !== cacheKey) return;
    for (const child of task.delegatedTasks ?? []) {
      const { id, status, traceVersion: version = 0 } = child;
      if (!branches.ids.has(id) || loadingChildIds.has(id)) continue;
      const last = requests.current.get(id);
      if (last && last.version >= version && last.status === status) continue;
      const controller = new AbortController();
      requests.current.set(id, { controller, version, status });
      const steps = delegatedDetails[id]?.steps ?? [];
      setLoading(prev => new Set(prev).add(id));
      void read(task.id, id, computeAfterStep(steps) || undefined, controller.signal)
        .then(detail => {
          if (controller.signal.aborted) return;
          const merged = { ...detail, steps: mergeDelegatedSteps(steps, detail.steps) };
          setDetails(prev => ({ ...prev, [id]: merged }));
        })
        .catch(() => {
          if (controller.signal.aborted) return;
          requests.current.delete(id);
          toggleChild(id, false);
          setDetails(prev => {
            const next = { ...prev };
            delete next[id];
            return next;
          });
        })
        .finally(() => {
          if (controller.signal.aborted) return;
          setLoading(prev => {
            const next = new Set(prev);
            next.delete(id);
            return next;
          });
        });
    }
  }, [active, task, cacheKey, branches, delegatedDetails, loadingChildIds, read]);

  // Collapsed branches can still cache a running step. Keep it out of the live clock.
  const visibleDetails = useMemo(
    () =>
      branches.key === cacheKey
        ? Object.fromEntries(Object.entries(delegatedDetails).filter(([id]) => branches.ids.has(id)))
        : {},
    [branches, cacheKey, delegatedDetails],
  );
  return { delegatedDetails: visibleDetails, loadingChildIds, toggleChild };
}

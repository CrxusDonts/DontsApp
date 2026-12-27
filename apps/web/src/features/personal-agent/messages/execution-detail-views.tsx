import type { BackendComponents } from '@dontsapp/api-client';
import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Skeleton } from '@dontsapp/ui/kit/skeleton';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { ArrowUpRight, ChevronDown, FileCode2, Globe, Minimize2, Search } from 'lucide-react';
import { formatLocalDateTime24 } from '../../../ui/format-utils';
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from '../designme/collapsible';
import { TerminalStream } from '../designme/terminal';
import { type ExecutionApi, type ExecutionItem, executionStatusLabels } from './execution-grouping';
import { cleanPreview, type DiagnosticEntry, type ParsedExecutionDetail, safeHttpUrl } from './execution-semantics';
import { InterimMarkdown } from './message-history';

function extractCompactionSummary(output?: string, fallbackPreview?: string): string {
  const raw = output?.trim() ?? '';
  if (raw) {
    if (raw.startsWith('{')) {
      try {
        const parsed = JSON.parse(raw) as Record<string, unknown>;
        for (const key of ['summary', 'content', 'text']) {
          if (typeof parsed[key] === 'string' && parsed[key].trim()) {
            return parsed[key].trim();
          }
        }
      } catch {
        // Fall through to plain Markdown text.
      }
    }
    return raw;
  }
  return fallbackPreview?.trim() ?? '';
}

function DiagnosticsBlock({ entries }: { entries: DiagnosticEntry[] }) {
  if (!entries.length) return null;
  return (
    <div
      data-slot="execution-diagnostics"
      className="min-w-0 space-y-1 rounded-da-ribbon bg-da-warning-tint/75 px-3.5 py-2.5 text-xs [overflow-wrap:anywhere]"
    >
      {entries.map((entry, idx) => (
        <div key={`${entry.path ?? ''}:${idx}`} className="flex flex-wrap items-baseline gap-x-2 gap-y-0.5 leading-5">
          {entry.path && <code className="font-mono text-[11px] font-medium text-da-warning">{entry.path}</code>}
          <span className="text-da-fg">{entry.message}</span>
          {entry.expected && <span className="text-da-fg-muted">（期望：{entry.expected}）</span>}
        </div>
      ))}
    </div>
  );
}

export function SemanticDetailBody({
  parsed,
  item,
  failed,
  onOpenWorkspaceFile,
}: {
  parsed: ParsedExecutionDetail;
  item: ExecutionItem;
  failed: boolean;
  onOpenWorkspaceFile?: ((filePath: string) => void) | undefined;
}) {
  if (parsed.kind === 'terminal') {
    const exitLabel =
      parsed.exitCode !== null
        ? `exit ${parsed.exitCode}`
        : item.status === 'running'
          ? '运行中'
          : failed
            ? executionStatusLabels[item.status] || '失败'
            : item.status === 'completed'
              ? '已完成'
              : executionStatusLabels[item.status] || '待核实';
    return (
      <div className="min-w-0 space-y-2">
        <TerminalStream
          data-detail-view="terminal"
          commands={[
            {
              id: item.id,
              command: parsed.command ?? '',
              label: exitLabel,
              status:
                failed || (parsed.exitCode !== null && parsed.exitCode !== 0)
                  ? 'failed'
                  : item.status === 'running'
                    ? 'running'
                    : item.status === 'completed'
                      ? 'success'
                      : 'unknown',
              stdout: parsed.stdout ?? '',
              stderr: parsed.stderr ?? '',
            },
          ]}
        />
        <DiagnosticsBlock entries={parsed.diagnostics} />
      </div>
    );
  }

  if (parsed.kind === 'file') {
    const hasEditDiff = parsed.mode === 'edit' && (parsed.oldCode !== undefined || parsed.newCode !== undefined);
    const hasCode = parsed.code !== undefined;
    return (
      <div className="min-w-0 space-y-2">
        <div data-detail-view="file" className="dm-panel min-w-0 overflow-hidden">
          <div className="flex min-w-0 items-center justify-between gap-2 border-b-[0.5px] border-da-hairline bg-da-well/50 px-3.5 py-2 text-[11.5px]">
            <span className="flex min-w-0 items-center gap-1.5">
              <FileCode2 aria-hidden className="size-3! shrink-0 text-da-ink-2" />
              <code className="min-w-0 truncate font-mono text-da-ink">{parsed.filePath || '工作区文件'}</code>
              {parsed.rangeLabel && <span className="da-tabular shrink-0 text-da-ink-3">{parsed.rangeLabel}</span>}
            </span>
            {onOpenWorkspaceFile && parsed.filePath && (
              <button
                type="button"
                onClick={() => onOpenWorkspaceFile(parsed.filePath)}
                className="inline-flex shrink-0 cursor-pointer items-center gap-1 rounded-da-ribbon border-0 bg-transparent px-2 py-0.5 text-[11px] font-medium text-da-accent-fg transition-colors hover:bg-da-accent-soft focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-da-ring"
              >
                <span>查看文件</span>
                <ArrowUpRight aria-hidden className="size-3!" />
              </button>
            )}
          </div>
          {hasEditDiff ? (
            <div className="divide-y-[0.5px] divide-da-hairline font-mono text-[11.5px] leading-5">
              {parsed.oldCode !== undefined && (
                <div className="bg-da-danger-tint/40 px-3.5 py-2.5">
                  <p className="m-0 mb-1 font-da-ui text-[11px] font-medium text-da-danger">替换前</p>
                  <pre className="m-0 max-h-40 overflow-auto whitespace-pre-wrap break-words [overflow-wrap:anywhere] text-da-ink">
                    {parsed.oldCode || '(空)'}
                  </pre>
                </div>
              )}
              {parsed.newCode !== undefined && (
                <div className="bg-da-success-tint/40 px-3.5 py-2.5">
                  <p className="m-0 mb-1 font-da-ui text-[11px] font-medium text-da-success">替换后</p>
                  <pre className="m-0 max-h-48 overflow-auto whitespace-pre-wrap break-words [overflow-wrap:anywhere] text-da-ink">
                    {parsed.newCode || '(空)'}
                  </pre>
                </div>
              )}
            </div>
          ) : hasCode ? (
            <pre className="m-0 max-h-60 overflow-auto whitespace-pre-wrap break-words [overflow-wrap:anywhere] px-3.5 py-2.5 font-mono text-[11.5px] leading-5 text-da-ink">
              {parsed.code || '(空文件)'}
            </pre>
          ) : (
            <p className="m-0 break-words [overflow-wrap:anywhere] px-3.5 py-2.5 text-xs text-da-ink-2">
              {parsed.note || (item.status === 'running' ? '正在处理文件内容…' : '已记录文件操作。')}
            </p>
          )}
          {parsed.note && (hasEditDiff || hasCode) && (
            <p className="m-0 break-words [overflow-wrap:anywhere] border-t-[0.5px] border-da-hairline px-3.5 py-2 text-[11.5px] text-da-ink-2">
              {parsed.note}
            </p>
          )}
        </div>
        <DiagnosticsBlock entries={parsed.diagnostics} />
      </div>
    );
  }

  if (parsed.kind === 'search') {
    return (
      <div className="min-w-0 space-y-2">
        <div
          data-detail-view="search"
          className="min-w-0 space-y-2 overflow-hidden rounded-da-ribbon bg-da-well/55 p-3 text-xs"
        >
          {(parsed.query || parsed.urls.length > 0) && (
            <div className="flex min-w-0 flex-wrap items-center gap-1.5 border-b-[0.5px] border-da-hairline pb-2">
              {parsed.query && (
                <span className="dm-chip inline-flex max-w-full items-center gap-1.5 rounded-da-ribbon px-2.5 py-0.5 text-da-ink">
                  <Search aria-hidden className="size-3! shrink-0 text-da-ink-3" />
                  <span className="min-w-0 truncate">{parsed.query}</span>
                </span>
              )}
              {parsed.urls.map(rawUrl => {
                const safe = safeHttpUrl(rawUrl);
                return safe ? (
                  <a
                    key={rawUrl}
                    href={safe}
                    target="_blank"
                    rel="noopener noreferrer"
                    referrerPolicy="no-referrer"
                    className="dm-chip inline-flex max-w-full items-center gap-1 rounded-da-ribbon px-2.5 py-0.5 font-mono text-[11px] text-da-accent-fg hover:underline"
                  >
                    <Globe aria-hidden className="size-3! shrink-0" />
                    <span className="min-w-0 truncate">{rawUrl}</span>
                  </a>
                ) : (
                  <span
                    key={rawUrl}
                    className="dm-chip inline-flex max-w-full items-center gap-1 rounded-da-ribbon px-2.5 py-0.5 font-mono text-[11px] text-da-ink-2"
                  >
                    <Globe aria-hidden className="size-3! shrink-0" />
                    <span className="min-w-0 truncate">{rawUrl}</span>
                  </span>
                );
              })}
            </div>
          )}
          {parsed.items.length > 0 && (
            <ul className="m-0 list-none space-y-1.5 p-0">
              {parsed.items.map((entry, idx) => (
                <li
                  key={`${entry.url ?? entry.title}:${idx}`}
                  className="min-w-0 rounded-da-ribbon bg-da-reading-surface px-3.5 py-2.5"
                >
                  <div className="flex min-w-0 items-baseline justify-between gap-2">
                    {entry.url ? (
                      <a
                        href={entry.url}
                        target="_blank"
                        rel="noopener noreferrer"
                        referrerPolicy="no-referrer"
                        className="min-w-0 truncate font-medium text-da-ink hover:text-da-accent-fg hover:underline"
                      >
                        {entry.title}
                      </a>
                    ) : (
                      <span className="min-w-0 truncate font-medium text-da-ink">{entry.title}</span>
                    )}
                    {entry.domain && <span className="shrink-0 text-[11px] text-da-ink-3">{entry.domain}</span>}
                  </div>
                  {entry.snippet && (
                    <p className="m-0 mt-0.5 line-clamp-2 break-words [overflow-wrap:anywhere] leading-5 text-da-ink-2">
                      {entry.snippet}
                    </p>
                  )}
                </li>
              ))}
            </ul>
          )}
          {parsed.excerpt && (
            <p className="m-0 max-h-48 overflow-auto whitespace-pre-wrap break-words [overflow-wrap:anywhere] leading-5 text-da-fg-muted">
              {parsed.excerpt}
            </p>
          )}
          {parsed.items.length === 0 && !parsed.excerpt && parsed.diagnostics.length === 0 && (
            <p className="m-0 text-da-fg-faint">
              {item.status === 'running' ? '正在检索结果…' : '暂无可读摘要，可展开下方原始返回查看。'}
            </p>
          )}
        </div>
        <DiagnosticsBlock entries={parsed.diagnostics} />
      </div>
    );
  }

  return <DiagnosticsBlock entries={parsed.diagnostics} />;
}

export function ExecutionCompactionItem({
  item,
  api,
  detail,
  error,
  open,
  setOpen,
  retryDetail,
  showHistoryMetadata,
  inTimelineRail,
}: {
  item: ExecutionItem;
  api?: ExecutionApi | undefined;
  detail?: BackendComponents['schemas']['AgentExecutionItemDetail'] | undefined;
  error: boolean;
  open: boolean;
  setOpen: (open: boolean) => void;
  retryDetail: () => void;
  showHistoryMetadata: boolean;
  inTimelineRail: boolean;
}) {
  const metricPreview = cleanPreview(item.preview);
  const isRunning = item.status === 'running';
  const summaryText = detail ? extractCompactionSummary(detail.output, item.outputPreview) : '';
  const startedAt = new Date(item.startedAt);
  return (
    <Collapsible
      open={open}
      onOpenChange={setOpen}
      data-slot="execution-compaction"
      data-status={item.status}
      className="group/compaction min-w-0 text-xs text-muted-foreground"
    >
      <CollapsibleTrigger
        type="button"
        data-slot="execution-compaction-trigger"
        className="flex min-h-7 w-full min-w-0 cursor-pointer items-center gap-2 rounded-da-ribbon border-0 bg-transparent px-2 py-0.5 text-left text-[13px] text-muted-foreground outline-none transition-colors hover:bg-da-well/70 hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring/60"
      >
        {isRunning && !inTimelineRail ? (
          <Spinner size="sm" className="shrink-0 text-da-accent-fg" label="正在压缩上下文" />
        ) : (
          <Minimize2
            aria-hidden
            className={cn('size-3.5! shrink-0', isRunning ? 'text-da-accent-fg' : 'text-muted-foreground/80')}
          />
        )}
        <span className="shrink-0 font-medium text-foreground/85">
          {isRunning ? '正在自动压缩较早上下文' : '已自动压缩较早上下文'}
        </span>
        {metricPreview && <span className="min-w-0 truncate text-xs text-muted-foreground">· {metricPreview}</span>}
        <ChevronDown
          aria-hidden
          className="ms-auto size-3.5! shrink-0 text-muted-foreground/75 motion-safe:transition-transform motion-safe:duration-(--da-spring-snappy-dur) motion-safe:ease-(--da-spring-snappy) group-data-[state=open]/compaction:rotate-180"
        />
      </CollapsibleTrigger>
      <CollapsibleContent className="min-w-0">
        <div className="mt-1 ms-1 min-w-0 space-y-2 border-s-[0.5px] border-dashed border-da-hairline ps-3 py-1.5">
          {error ? (
            <div role="alert" className="flex items-center gap-2 text-xs text-muted-foreground">
              摘要暂时无法加载。
              <Button size="sm" variant="ghost" onClick={retryDetail}>
                重试
              </Button>
            </div>
          ) : !detail ? (
            api?.executionItem ? (
              <div role="status" className="space-y-1.5 text-xs text-muted-foreground">
                <Skeleton className="h-3 w-44" />
                <p className="m-0 flex items-center gap-1.5">
                  <Spinner />
                  正在读取压缩摘要…
                </p>
              </div>
            ) : item.outputPreview.trim() ? (
              <InterimMarkdown text={item.outputPreview} />
            ) : (
              <p className="m-0 text-xs text-muted-foreground">详情暂不可用</p>
            )
          ) : summaryText ? (
            <InterimMarkdown text={summaryText} />
          ) : (
            <p className="m-0 text-xs text-muted-foreground">未记录压缩摘要。</p>
          )}
          {detail?.outputTruncated && <p className="m-0 text-[11px] text-muted-foreground">摘要较长，显示部分内容。</p>}
          {showHistoryMetadata && Number.isFinite(startedAt.getTime()) && (
            <time dateTime={item.startedAt} className="block text-[11px] text-muted-foreground">
              {formatLocalDateTime24(startedAt, 'zh-CN')}
            </time>
          )}
        </div>
      </CollapsibleContent>
    </Collapsible>
  );
}

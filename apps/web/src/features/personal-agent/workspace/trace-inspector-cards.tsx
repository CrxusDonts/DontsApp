import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { ArrowUpRight, ChevronRight, FileCode2, FileText, X } from 'lucide-react';
import { RawPayloadSections } from '../designme/tool';
import {
  type ExecutionApi,
  type ExecutionItem,
  executionStatusLabels,
  formatExecutionDuration,
  isExecutionFailure,
} from '../messages/execution-item';
import {
  cleanPreview,
  extractWorkspaceFilePreview,
  formatHumanExecutionPreview,
} from '../messages/execution-semantics';
import { toolDisplayLabel } from '../messages/task-progress';
import type { PersonalTask } from '../runtime/task-stream';

const SANDBOX_STATUS_LABELS: Record<string, string> = {
  not_started: '尚未使用执行环境',
  creating: '正在创建隔离环境',
  running: '正在隔离环境中运行',
  idle: '执行环境热保持中',
  closing: '正在释放执行环境',
  closed: '执行环境已释放',
  failed: '执行环境启动失败',
  unknown: '执行结果尚未核实',
};

export interface LoadedExecutionItemDetail {
  loading: boolean;
  error: boolean;
  input?: string | undefined;
  output?: string | undefined;
  inputTruncated?: boolean;
  outputTruncated?: boolean;
}

export function TraceExecutionItemCard({
  taskId,
  item,
  detail,
  executionApi,
  onClose,
  onOpenWorkspaceFile,
  onLoadDetail,
}: {
  taskId: string;
  item: ExecutionItem;
  detail: LoadedExecutionItemDetail | undefined;
  executionApi?: ExecutionApi | undefined;
  onClose: () => void;
  onOpenWorkspaceFile?: ((taskId: string, filePath: string) => void) | undefined;
  onLoadDetail: (item: ExecutionItem) => void;
}) {
  const filePreview = extractWorkspaceFilePreview(item.name, item.preview, item.workspacePath);
  const filePath = item.workspacePath || filePreview?.filePath || null;
  const stepLabel = toolDisplayLabel(item.name, item.displayLabel);

  return (
    <section
      aria-label="步骤详情"
      className="dm-panel grid min-w-0 max-w-full shrink-0 grid-cols-1 gap-2 p-3.5 text-xs"
    >
      <div className="flex min-w-0 items-center justify-between gap-2">
        <div className="flex min-w-0 flex-wrap items-center gap-1.5">
          <span
            className={cn(
              'min-w-0 truncate font-semibold',
              isExecutionFailure(item.status) ? 'text-da-danger' : 'text-da-ink',
            )}
          >
            {stepLabel}
          </span>
          {stepLabel !== item.name && (
            <code className="max-w-full truncate rounded-da-ribbon bg-da-well px-2 py-0.5 font-mono text-[10.5px] text-da-ink-2">
              {item.name}
            </code>
          )}
          {executionStatusLabels[item.status] && (
            <span className="shrink-0 rounded-da-ribbon bg-da-well px-2 py-0.5 text-[11px] text-da-ink-2">
              {executionStatusLabels[item.status]}
            </span>
          )}
          {formatExecutionDuration(item.durationMillis) && (
            <span className="da-tabular shrink-0 text-[11px] text-da-ink-2">
              {formatExecutionDuration(item.durationMillis)}
            </span>
          )}
        </div>
        <button
          type="button"
          aria-label="关闭步骤详情"
          onClick={onClose}
          className="inline-flex size-6 shrink-0 cursor-pointer items-center justify-center rounded-da-ribbon border-0 bg-transparent text-da-ink-2 hover:bg-da-well hover:text-da-ink"
        >
          <X aria-hidden className="size-3.5" />
        </button>
      </div>

      {formatHumanExecutionPreview(item.name, item.preview) && (
        <p className="m-0 min-w-0 break-words [overflow-wrap:anywhere] text-da-ink-2">
          输入摘要：{formatHumanExecutionPreview(item.name, item.preview)}
        </p>
      )}
      {cleanPreview(item.outputPreview) && (
        <p
          className={cn(
            'm-0 min-w-0 break-words [overflow-wrap:anywhere]',
            isExecutionFailure(item.status) ? 'text-da-danger' : 'text-da-ink-2',
          )}
        >
          返回摘要：{cleanPreview(item.outputPreview)}
        </p>
      )}

      <div className="flex min-w-0 flex-wrap items-center gap-2 pt-0.5">
        {filePath && onOpenWorkspaceFile && (
          <Button
            size="sm"
            variant="ghost"
            className="h-7 gap-1 rounded-da-ribbon bg-da-surface px-2.5 text-xs ring-1 ring-inset ring-da-hairline hover:bg-da-well"
            onClick={() => onOpenWorkspaceFile(taskId, filePath)}
          >
            <FileCode2 aria-hidden className="size-3.5" />
            在文件中查看
            <ArrowUpRight aria-hidden className="size-3" />
          </Button>
        )}
        {executionApi?.executionItem && (!detail || detail.loading || detail.error) && (
          <Button
            size="sm"
            variant="ghost"
            busy={Boolean(detail?.loading)}
            className="h-7 px-2 text-xs text-da-ink-2 hover:text-da-ink"
            onClick={() => onLoadDetail(item)}
          >
            查看完整参数与返回
          </Button>
        )}
      </div>

      {detail?.error && (
        <p role="alert" className="m-0 text-xs text-da-danger">
          详情暂时无法加载。
        </p>
      )}

      {detail &&
        !detail.loading &&
        !detail.error &&
        (detail.input || detail.output ? (
          <div className="dm-inset grid min-w-0 grid-cols-1 gap-2 p-3">
            <RawPayloadSections input={detail.input} output={detail.output} failed={isExecutionFailure(item.status)} />
            {detail.inputTruncated && <p className="m-0 text-da-warning">输入较长，显示部分内容。</p>}
            {detail.outputTruncated && <p className="m-0 text-da-warning">返回较长，显示部分内容。</p>}
          </div>
        ) : (
          <p className="m-0 text-da-ink-2">{item.status === 'running' ? '尚未返回结果…' : '未记录参数或文本返回。'}</p>
        ))}
    </section>
  );
}

export function TaskInspectorMetadata({
  task,
  onOpenMaterial,
}: {
  task: PersonalTask;
  onOpenMaterial?: ((taskId: string, materialId: string) => void) | undefined;
}) {
  const receipts = (task.proposals ?? []).filter(p => p.receipt && p.kind !== 'user_input' && p.kind !== 'mcp_access');
  const materials = task.materials ?? [];

  return (
    <section
      aria-label="任务信息与材料"
      className="dm-panel grid min-w-0 max-w-full shrink-0 grid-cols-1 gap-3 p-3.5 text-xs"
    >
      {materials.length > 0 && (
        <div className="grid min-w-0 grid-cols-1 gap-1.5">
          <h4 className="dm-label m-0">关联材料</h4>
          <ul className="m-0 list-none space-y-0.5 p-0">
            {materials.map(item => (
              <li key={item.id}>
                {onOpenMaterial ? (
                  <button
                    type="button"
                    className="flex w-full cursor-pointer items-center gap-2 rounded-lg border-0 bg-transparent px-2 py-1.5 text-left text-da-ink transition-colors hover:bg-da-well/70"
                    onClick={() => onOpenMaterial(task.id, item.id)}
                  >
                    <FileText aria-hidden className="size-3.5 shrink-0 text-da-ink-2" />
                    <span className="min-w-0 flex-1 truncate">{item.title}</span>
                    <span className="shrink-0 text-[11px] text-da-ink-3">第 {item.revision} 版</span>
                  </button>
                ) : (
                  <div className="flex items-center gap-2 px-2 py-1 text-da-ink">
                    <FileText aria-hidden className="size-3.5 shrink-0 text-da-ink-2" />
                    <span className="min-w-0 flex-1 truncate">{item.title}</span>
                    <span className="shrink-0 text-[11px] text-da-ink-3">第 {item.revision} 版</span>
                  </div>
                )}
              </li>
            ))}
          </ul>
        </div>
      )}

      {receipts.length > 0 && (
        <div className="grid min-w-0 grid-cols-1 gap-1 border-t-[0.5px] border-da-hairline pt-2.5 first:border-t-0 first:pt-0">
          <h4 className="dm-label m-0">写入回执</h4>
          {receipts.map(p => (
            <p key={p.id} className="m-0 text-xs text-da-ink-2">
              {p.kind === 'mcp_action'
                ? '服务已返回成功回执'
                : p.kind === 'document_create'
                  ? `已新建文章 · 第 ${p.receipt?.revision ?? 1} 版`
                  : `已写入文章 · 第 ${p.receipt?.revision ?? 1} 版`}
            </p>
          ))}
        </div>
      )}

      <details
        className={cn(
          'group/meta min-w-0',
          (materials.length > 0 || receipts.length > 0) && 'border-t-[0.5px] border-da-hairline pt-2.5',
        )}
      >
        <summary className="flex cursor-pointer list-none items-center gap-1.5 text-xs font-medium text-da-ink-2 outline-none hover:text-da-ink [&::-webkit-details-marker]:hidden">
          <ChevronRight
            aria-hidden
            className="size-3.5 shrink-0 motion-safe:transition-transform motion-safe:duration-(--da-spring-snappy-dur) motion-safe:ease-(--da-spring-snappy) group-open/meta:rotate-90"
          />
          用量与任务信息
        </summary>
        <div className="mt-2.5 grid min-w-0 grid-cols-1 gap-3">
          <dl aria-label={task.executionUsage ? '本次处理请求次数' : '任务用量'} className="m-0 grid grid-cols-2 gap-2">
            {[
              ['模型请求', `${task.executionUsage?.modelAttempts ?? task.modelRequests} 次`],
              ['工具调用', `${task.executionUsage?.toolAttempts ?? task.toolCalls} 次`],
            ].map(([label, value]) => (
              <div key={label} className="rounded-da-ribbon bg-da-well/70 px-3 py-2">
                <dt className="text-[11px] text-da-ink-2">{label}</dt>
                <dd className="da-tabular m-0 mt-0.5 text-sm font-semibold text-da-ink">{value}</dd>
              </div>
            ))}
          </dl>

          {task.executionUsage && typeof task.executionUsage.outputTokensReserved === 'number' && (
            <dl aria-label="输出用量" className="m-0 divide-y-[0.5px] divide-da-hairline text-xs">
              {[
                ['保留额度', `${task.executionUsage.outputTokensReserved.toLocaleString('zh-CN')} tokens`],
                task.executionUsage.outputUsageUnknownAttempts > 0
                  ? ['用量未知', `${task.executionUsage.outputUsageUnknownAttempts} 次请求`]
                  : ['已核对输出', `${task.executionUsage.outputTokensUsed.toLocaleString('zh-CN')} tokens`],
              ].map(([label, value]) => (
                <div key={label} className="flex justify-between gap-4 py-1.5">
                  <dt className="text-da-ink-2">{label}</dt>
                  <dd className="da-tabular m-0 text-da-ink">{value}</dd>
                </div>
              ))}
            </dl>
          )}

          {task.sandbox != null && (
            <div className="grid min-w-0 grid-cols-1 gap-1">
              <h5 className="dm-label m-0">执行环境</h5>
              <p className="m-0 text-xs text-da-ink-2">
                {SANDBOX_STATUS_LABELS[task.sandbox.status] ?? '执行状态暂不可用'} ·{' '}
                {task.sandbox.resumable ? '工作区检查点可恢复' : '没有可恢复的工作区检查点'}
              </p>
            </div>
          )}

          <dl className="m-0 divide-y-[0.5px] divide-da-hairline rounded-da-ribbon border-[0.5px] border-da-hairline bg-da-well/40">
            {[
              ['累计用时', `${Math.ceil(task.activeMillis / 1000)} 秒`],
              ['目标版本', `第 ${task.goalRevision} 版`],
              ...(task.sourceRef
                ? [
                    [
                      '来源版本',
                      `《${task.sourceRef.title}》${task.sourceRef.versionLabel ? ` ${task.sourceRef.versionLabel}` : ''}`,
                    ],
                  ]
                : []),
              ...(task.deliveries?.length
                ? [
                    [
                      '交付进度',
                      `${task.deliveries.filter(d => d.status === 'delivered').length}/${task.deliveries.length} 项已交付`,
                    ],
                  ]
                : []),
              [
                '对话上下文',
                `${task.historyTurns} 轮${task.historyOmitted ? `，省略了 ${task.historyOmitted} 轮较早内容` : ''}`,
              ],
            ].map(([label, value]) => (
              <div key={label} className="flex items-baseline justify-between gap-4 px-3 py-2">
                <dt className="text-da-ink-2">{label}</dt>
                <dd className="da-tabular m-0 text-right text-da-ink">{value}</dd>
              </div>
            ))}
          </dl>

          {task.executionPolicy && (
            <div className="grid min-w-0 grid-cols-1 gap-1">
              <h5 className="dm-label m-0">执行上限</h5>
              <dl className="m-0 divide-y-[0.5px] divide-da-hairline text-xs">
                {[
                  ['模型请求', `${task.executionPolicy.limits.modelRequests} 次`],
                  ['工具调用', `${task.executionPolicy.limits.toolCalls} 次`],
                  ['主动执行时间', `${task.executionPolicy.limits.activeMillis / 60000} 分钟`],
                  ['输出 tokens', task.executionPolicy.limits.outputTokens.toLocaleString('zh-CN')],
                ].map(([label, value]) => (
                  <div key={label} className="flex justify-between gap-4 py-1.5">
                    <dt className="text-da-ink-2">{label}</dt>
                    <dd className="da-tabular m-0 text-da-ink">{value}</dd>
                  </div>
                ))}
              </dl>
            </div>
          )}
        </div>
      </details>
    </section>
  );
}

import { type BackendComponents, type BackendOperations, backendData } from '@dontsapp/api-client';
import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { RollingNumber } from '@dontsapp/ui/kit/rolling-number';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Skeleton } from '@dontsapp/ui/kit/skeleton';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { keepPreviousData, useQuery } from '@tanstack/react-query';
import { motion } from 'motion/react';
import { useState } from 'react';
import { useBackendClient } from '../../app/providers';
import { queryKeys } from '../../app/query-keys';
import { getPlatform } from '../../platform/runtime';
import { authSession } from '../auth/auth-client';
import { isActivityCount, WorkspaceActivityChart } from './workspace-activity-chart';
import type { ActivityClock } from './workspace-activity-date';

type ActivityRange = BackendOperations['getWorkspaceActivity']['parameters']['query']['range'];
type ActivitySummary = BackendComponents['schemas']['WorkspaceActivitySummary'];

const rangeOptions: ReadonlyArray<{ value: ActivityRange; label: string }> = [
  { value: '7d', label: '7 天' },
  { value: '30d', label: '30 天' },
  { value: 'all', label: '全部' },
];
const countFormat = new Intl.NumberFormat('zh-CN');
const tokenNumberFormat: Intl.NumberFormatOptions = { notation: 'compact', maximumFractionDigits: 2 };

type Metric = readonly [label: string, value: number | null, compact?: boolean];

function ActivityMetrics({
  title,
  metrics,
  agent = false,
  model,
}: {
  title: string;
  metrics: readonly Metric[];
  agent?: boolean;
  model?: string | null;
}) {
  const available = metrics.filter((entry): entry is readonly [string, number, boolean?] => isActivityCount(entry[1]));
  if (!available.length && !model) return null;
  return (
    <div className={cn('min-w-0', agent && 'lg:not-first:border-l-[0.5px] lg:border-da-hairline lg:not-first:pl-6')}>
      <h3
        className="m-0 mb-2 text-[13px] font-semibold text-da-ink-2"
        title={agent ? '模型请求包括云端任务已预留的请求和服务端已受理的本机请求。' : undefined}
      >
        {title}
      </h3>
      {available.length > 0 && (
        <dl className="m-0 grid auto-cols-fr grid-flow-col gap-3">
          {available.map(([label, value, compact], index) => {
            const align =
              available.length >= 3 && index === available.length - 1
                ? 'text-right lg:text-left'
                : available.length >= 3 && index > 0
                  ? 'text-center lg:text-left'
                  : 'text-left';
            return (
              <div key={label} className={cn('min-w-0', align)}>
                <dt className="truncate text-[12px] font-normal text-da-ink-2 sm:text-[13px]">{label}</dt>
                <dd
                  title={countFormat.format(value)}
                  className="da-tabular m-0 mt-0.5 whitespace-nowrap text-[17px] leading-tight font-semibold text-da-ink sm:text-[20px]"
                >
                  {compact ? (
                    <RollingNumber value={value} locales="en" format={tokenNumberFormat} />
                  ) : (
                    <RollingNumber value={value} locales="zh-CN" />
                  )}
                </dd>
              </div>
            );
          })}
        </dl>
      )}
      {model && <p className="m-0 mt-2 text-[12px] text-da-ink-2 [overflow-wrap:anywhere]">常用模型 {model}</p>}
    </div>
  );
}

export function WorkspaceActivity({
  accountId,
  clock: { today, timeZone },
}: {
  accountId: string;
  clock: ActivityClock;
}) {
  const client = useBackendClient();
  const reduced = usePrefersReducedMotion();
  const [range, setRange] = useState<ActivityRange>('30d');
  const query = useQuery({
    queryKey: queryKeys.workspaceActivity.summary(getPlatform().apiOrigin, accountId, timeZone, today, range),
    queryFn: async ({ signal }): Promise<{ range: ActivityRange; summary: ActivitySummary }> => {
      const isCurrent = authSession.createSessionGuard();
      const result = backendData(
        await client.GET('/api/v1/workspace/activity', {
          params: { query: { range, timeZone } },
          signal,
        }),
      );
      if (!isCurrent()) throw new Error('账号会话已改变。');
      return { range, summary: result };
    },
    placeholderData: keepPreviousData,
    retry: false,
    staleTime: 0,
  });
  const summary = query.data?.summary;
  const summaryRange = query.data?.range ?? range;
  return (
    <motion.section
      aria-labelledby="workspace-activity-heading"
      initial={reduced ? false : { opacity: 0, y: 8 }}
      animate={{ opacity: 1, y: 0 }}
      transition={
        reduced
          ? { duration: 0 }
          : {
              ...DA_SPRINGS.fluid,
              opacity: { duration: DA_DURATIONS.overlay, ease: 'easeOut' },
            }
      }
      className="da-glass-clear grid min-w-0 gap-4 rounded-da-hero-panel p-5 sm:p-6"
    >
      <div className="flex flex-wrap items-center justify-between gap-2.5">
        <div className="flex min-w-0 items-center gap-2">
          <h2 id="workspace-activity-heading" className="m-0 text-[15px] font-semibold text-da-ink sm:text-[17px]">
            工作区活动
          </h2>
          {query.isFetching && summary && (
            <Spinner size="sm" label="正在加载工作区活动" aria-busy="true" className="size-3.5 text-da-ink-2" />
          )}
        </div>
        <Segmented<ActivityRange>
          aria-label="活动范围"
          size="sm"
          value={range}
          onValueChange={setRange}
          options={rangeOptions}
        />
      </div>
      {query.isPending && !summary && (
        <div
          role="status"
          aria-label="正在加载工作区活动"
          aria-busy="true"
          className="grid min-h-[268px] gap-3.5 border-t-[0.5px] border-da-hairline pt-3.5"
        >
          <Skeleton className="h-9 rounded-full" />
          <Skeleton className="h-[116px] rounded-da-tile" />
          <div className="grid gap-4 border-t-[0.5px] border-da-hairline pt-4 lg:grid-cols-2 lg:gap-6">
            <Skeleton className="h-[68px] rounded-da-tile" />
            <Skeleton className="h-[68px] rounded-da-tile" />
          </div>
        </div>
      )}
      {query.isError && (
        <div
          role="alert"
          className="grid justify-items-start gap-2 border-t-[0.5px] border-da-hairline pt-3 text-[13px] text-da-danger"
        >
          <p className="m-0">{summary ? '工作区活动刷新失败。' : '工作区活动暂时无法加载。'}</p>
          <Button size="sm" variant="secondary" onClick={() => void query.refetch()}>
            重试加载活动
          </Button>
        </div>
      )}
      {summary && (
        <>
          {Array.isArray(summary.days) && (
            <WorkspaceActivityChart
              key={`${summaryRange}:${timeZone}:${today}`}
              summary={summary}
              summaryRange={summaryRange}
              accountId={accountId}
              timeZone={timeZone}
            />
          )}
          <div
            role="group"
            aria-label="所选范围合计"
            className="grid gap-4 empty:hidden border-t-[0.5px] border-da-hairline pt-4 lg:auto-cols-fr lg:grid-flow-col lg:gap-6"
          >
            <ActivityMetrics
              title="写作与收集"
              metrics={[
                ['编辑页面', summary.editedPages],
                ['新增收集', summary.newCaptures],
                ['活跃天数', summary.activeDays],
              ]}
            />
            <ActivityMetrics
              agent
              title="Agent 用量"
              model={summary.topModel?.trim() || null}
              metrics={[
                ['云端活跃会话', summary.activeConversations],
                ['模型请求', summary.modelRequests],
                ['已记录 Token', summary.knownTokens, true],
              ]}
            />
          </div>
        </>
      )}
    </motion.section>
  );
}

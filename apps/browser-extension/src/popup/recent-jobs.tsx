import { Button } from '@dontsapp/ui/kit/button';
import type { CaptureJob } from '../capture-queue';

export function jobLabel(job: CaptureJob) {
  if (job.state === 'succeeded') return '已收藏';
  if (job.errorCode === 'LOGIN_REQUIRED') return '重新连接后继续保存';
  if (job.state === 'failed') return '保存未完成，内容已保留';
  if (job.state === 'unknown') return '结果待确认，内容已保留';
  return '正在保存…';
}

function jobTitle(item: CaptureJob) {
  return (
    item.input?.title ||
    item.input?.clientSnapshot?.title ||
    item.input?.rawText?.slice(0, 80) ||
    item.input?.sourceUrl ||
    '链接'
  );
}

export function openCard(job: CaptureJob) {
  if (job.receipt)
    void chrome.tabs.create({
      url: new URL(`/captures/${encodeURIComponent(job.receipt.id)}`, job.server).href,
    });
}

export function openInbox(serverUrl: string) {
  void chrome.tabs.create({
    url: new URL('/captures', serverUrl).href,
  });
}

interface RecentJobsListProps {
  jobs: CaptureJob[];
  server: string | null | undefined;
  available: boolean;
  busy: boolean;
  onRetry: (job: CaptureJob) => void;
}

export function RecentJobsList({ jobs, server, available, busy, onRetry }: RecentJobsListProps) {
  if (jobs.length === 0) return null;

  return (
    <section className="ext-recent" aria-label="最近收集">
      <div className="ext-recent-head">
        <h2 className="ext-recent-heading">最近收集</h2>
        {server && (
          <button type="button" className="ext-link-accent" onClick={() => openInbox(server)}>
            查看全部 →
          </button>
        )}
      </div>
      <ul className="ext-recent-list">
        {jobs.map(item => (
          <li key={item.id} className="ext-recent-row">
            <div className="ext-recent-main">
              <span className="ext-recent-title" title={jobTitle(item)}>
                {jobTitle(item)}
              </span>
              {item.state !== 'succeeded' && (
                <span
                  className={`ext-recent-sub${
                    item.state === 'failed'
                      ? ' ext-recent-sub--danger'
                      : item.state === 'unknown' || item.errorCode === 'LOGIN_REQUIRED'
                        ? ' ext-recent-sub--warning'
                        : ''
                  }`}
                >
                  {jobLabel(item)}
                </span>
              )}
            </div>
            <div className="ext-recent-actions">
              {item.state === 'succeeded' ? (
                <>
                  <span className="ext-chip ext-chip--moss">{jobLabel(item)}</span>
                  <button
                    type="button"
                    className="ext-link-accent"
                    aria-label="打开卡片"
                    onClick={() => openCard(item)}
                  >
                    打开 →
                  </button>
                </>
              ) : (
                <Button
                  className="ext-row-retry-btn"
                  variant="secondary"
                  type="button"
                  disabled={busy || !available || item.state === 'sending'}
                  onClick={() => onRetry(item)}
                >
                  重试
                </Button>
              )}
            </div>
          </li>
        ))}
      </ul>
    </section>
  );
}

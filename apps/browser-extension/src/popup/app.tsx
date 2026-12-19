import type { CaptureInput } from '@dontsapp/sdk';
import { Button } from '@dontsapp/ui/kit/button';
import { DisclosureBody } from '@dontsapp/ui/kit/disclosure-body';
import { Input } from '@dontsapp/ui/kit/input';
import { ContentArrival, MotionRoot } from '@dontsapp/ui/kit/motion';
import { Textarea } from '@dontsapp/ui/kit/textarea';
import { type KeyboardEvent, useEffect, useRef, useState } from 'react';
import type { CaptureJob } from '../capture-queue';
import type { CaptureBinding, ExtensionMessage, Reply } from '../messages';
import { type PageMetadata, parseTagsText, readTabMetadata, toCaptureInput } from '../page-metadata';
import { normalizeServer, serverPermission } from '../server';
import { ConnectionCard, PopupHeader, type PopupStatus, SettingsDisclosure } from './connection-views';
import { jobLabel, openCard, RecentJobsList } from './recent-jobs';

export async function request<T>(message: ExtensionMessage): Promise<T> {
  const reply = (await chrome.runtime.sendMessage(message)) as Reply<T>;
  if (!reply?.ok) throw new Error(reply?.errorCode ?? 'REQUEST_FAILED');
  return reply.data;
}

function saveErrorMessage(code: string): string {
  switch (code) {
    case 'CAPTURE_BINDING_MISMATCH':
      return '连接已更改，请切回原服务器和账号后重试。';
    case 'INVALID_TAG':
      return '标签格式无效：每个标签最多 50 个字符，且不能包含空白或控制字符。';
    case 'TOO_MANY_TAGS':
      return '标签数量过多：单条收集最多支持 20 个标签。';
    case 'QUEUE_FULL':
      return '本地待保存队列已满，请先等待或重试已有待保存内容。';
    case 'ENTRY_TOO_LONG':
      return '追记过长，请精简到 10000 字以内后重试。';
    case 'SELECTION_TOO_LONG':
      return '选区过长，请收集少于 20000 字的内容。';
    case 'PAGE_UNAVAILABLE':
      return '这个页面暂时无法收集。请打开普通网页后再试。';
    default:
      return '保存结果尚未确认，请重试。重试会使用同一条内容。';
  }
}

function formatSourceDisplay(rawUrl: string) {
  try {
    const parsed = new URL(rawUrl);
    const path = parsed.pathname === '/' ? '' : parsed.pathname.replace(/\/$/, '');
    return `${parsed.hostname}${path}`;
  } catch {
    return rawUrl;
  }
}

export function App() {
  const [status, setStatus] = useState<PopupStatus | null>(null);
  const [server, setServer] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [page, setPage] = useState<PageMetadata | null>(null);
  const [pageError, setPageError] = useState('');
  const [entry, setEntry] = useState('');
  const [tags, setTags] = useState<string[]>([]);
  const [tagDraft, setTagDraft] = useState('');
  const [saving, setSaving] = useState(false);
  const [job, setJob] = useState<CaptureJob | null>(null);
  const [jobs, setJobs] = useState<CaptureJob[]>([]);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const frozen = useRef<CaptureInput | null>(null);
  const frozenOwner = useRef<CaptureBinding | null>(null);
  const jobId = useRef<string | null>(null);
  const entryRef = useRef<HTMLTextAreaElement>(null);
  const tagInputRef = useRef<HTMLInputElement>(null);
  const openRef = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    let alive = true;
    let updating = false;
    const update = async () => {
      if (updating) return;
      updating = true;
      try {
        const next = await request<PopupStatus>({ type: 'GET_STATUS' });
        const recent = await request<CaptureJob[]>({ type: 'LIST_JOBS' });
        if (alive) {
          setStatus(next);
          setServer(value => value || next.server || '');
          setJobs(recent);
          if (jobId.current) setJob(recent.find(item => item.id === jobId.current) ?? null);
        }
      } catch {
        if (alive) setError('暂时无法连接扩展后台，请重新打开。');
      } finally {
        updating = false;
      }
    };
    void update();
    // Opening the action popup is the explicit gesture granting activeTab.
    void chrome.tabs
      .query({ active: true, currentWindow: true })
      .then(async tabs => {
        const id = tabs[0]?.id;
        if (id === undefined) throw new Error('PAGE_UNAVAILABLE');
        const metadata = await readTabMetadata(id);
        toCaptureInput({ ...metadata, selection: null }, '', crypto.randomUUID());
        if (alive) setPage({ ...metadata, selection: null });
      })
      .catch(() => {
        if (alive) setPageError('这个页面暂时无法收集。请打开普通网页后再试。');
      });
    const timer = setInterval(() => void update(), 800);
    return () => {
      alive = false;
      clearInterval(timer);
    };
  }, []);

  useEffect(() => {
    if (page && status?.state === 'active') entryRef.current?.focus();
  }, [page, status?.state]);

  useEffect(() => {
    if (job?.state === 'succeeded' && job.id === jobId.current) openRef.current?.focus();
  }, [job?.state, job?.id]);

  async function login() {
    setBusy(true);
    setError('');
    try {
      const normalized = normalizeServer(server);
      const granted = await chrome.permissions.request(serverPermission(normalized));
      if (!granted) {
        setError('需要允许访问这台服务器，才能连接收集箱。');
        return;
      }
      setStatus(await request<PopupStatus>({ type: 'START_LOGIN', server: normalized }));
    } catch {
      setError('连接失败。请使用服务器的 HTTPS 首页地址后重试。');
    } finally {
      setBusy(false);
    }
  }

  async function restorePermission() {
    if (!status?.server) return;
    setBusy(true);
    setError('');
    try {
      const granted = await chrome.permissions.request(serverPermission(status.server));
      if (!granted) {
        setError('尚未允许访问，已保存的内容会继续保留。');
        return;
      }
      setStatus(await request<PopupStatus>({ type: 'GET_STATUS' }));
    } catch {
      setError('暂时无法恢复访问，请重试。');
    } finally {
      setBusy(false);
    }
  }

  async function logout() {
    setBusy(true);
    try {
      setStatus(await request<PopupStatus>({ type: 'LOGOUT' }));
      setJob(null);
      setJobs([]);
      setSettingsOpen(false);
    } catch {
      setError('退出尚未确认，请重试。');
    } finally {
      setBusy(false);
    }
  }

  function commitTagDraft() {
    if (saving || !!frozen.current) return;
    const raw = tagDraft.trim();
    if (!raw) return;
    try {
      const parsed = parseTagsText(raw);
      if (!parsed.length) {
        setTagDraft('');
        return;
      }
      const seen = new Set(tags.map(item => item.toLowerCase()));
      const next = [...tags];
      for (const item of parsed) {
        if (!seen.has(item.toLowerCase())) {
          seen.add(item.toLowerCase());
          next.push(item);
        }
      }
      if (next.length > 20) throw new Error('TOO_MANY_TAGS');
      setTags(next);
      setTagDraft('');
      setError('');
    } catch (err) {
      const code = err instanceof Error ? err.message : '';
      setError(saveErrorMessage(code));
    }
  }

  function removeTag(target: string) {
    if (saving || !!frozen.current) return;
    setTags(items => items.filter(item => item !== target));
    setError('');
    tagInputRef.current?.focus();
  }

  function onEntryKeyDown(event: KeyboardEvent<HTMLTextAreaElement>) {
    if ((event.metaKey || event.ctrlKey) && event.key === 'Enter' && !event.nativeEvent.isComposing) {
      event.preventDefault();
      void save();
    }
  }

  function onTagKeyDown(event: KeyboardEvent<HTMLInputElement>) {
    if ((event.metaKey || event.ctrlKey) && event.key === 'Enter' && !event.nativeEvent.isComposing) {
      event.preventDefault();
      void save();
      return;
    }
    if (event.key === 'Enter' && !event.nativeEvent.isComposing) {
      if (tagDraft.trim()) {
        event.preventDefault();
        commitTagDraft();
      }
      return;
    }
    if (event.key === 'Backspace' && !tagDraft && tags.length > 0 && !saving && !frozen.current) {
      event.preventDefault();
      setTags(items => items.slice(0, -1));
    }
  }

  async function save() {
    if (!page || saving || job) return;
    setSaving(true);
    setError('');
    const alreadyFrozen = frozen.current !== null;
    try {
      if (!status?.server || !status.identity) throw new Error('CAPTURE_BINDING_MISMATCH');
      const owner = { server: status.server, identity: status.identity };
      if (frozenOwner.current && JSON.stringify(frozenOwner.current) !== JSON.stringify(owner))
        throw new Error('CAPTURE_BINDING_MISMATCH');
      const draftTokens = tagDraft.trim() ? tagDraft.split(/[\s,，]+/).filter(part => part.trim().length > 0) : [];
      const input =
        frozen.current ?? toCaptureInput(page, { entry, tags: [...tags, ...draftTokens] }, crypto.randomUUID());
      frozenOwner.current ??= structuredClone(owner);
      frozen.current ??= input;
      const next = await request<CaptureJob>({
        type: 'CAPTURE_CURRENT_PAGE',
        input: frozen.current,
        expected: frozenOwner.current,
      });
      setTags(frozen.current.tags ?? []);
      setTagDraft('');
      jobId.current = next.id;
      setJob(next);
    } catch (err) {
      const code = err instanceof Error ? err.message : '';
      if (
        !alreadyFrozen &&
        [
          'INVALID_TAG',
          'TOO_MANY_TAGS',
          'ENTRY_TOO_LONG',
          'SELECTION_TOO_LONG',
          'PAGE_UNAVAILABLE',
          'INVALID_MESSAGE',
        ].includes(code)
      ) {
        frozen.current = null;
        frozenOwner.current = null;
      }
      setError(saveErrorMessage(code));
    } finally {
      setSaving(false);
    }
  }

  async function retry(target: CaptureJob) {
    setBusy(true);
    setError('');
    try {
      if (!status?.server || !status.identity) throw new Error('CAPTURE_BINDING_MISMATCH');
      const next = await request<CaptureJob>({
        type: 'RETRY_JOB',
        id: target.id,
        expected: { server: status.server, identity: status.identity },
      });
      if (target.id === jobId.current) setJob(next);
      setJobs(items => items.map(item => (item.id === next.id ? next : item)));
    } catch {
      setError('暂时无法重试。请确认服务器连接和原账号，内容已保留。');
    } finally {
      setBusy(false);
    }
  }

  const available = status?.state === 'active';
  const recentJobs = jobs.filter(item => item.id !== job?.id);
  const inputsLocked = saving || !!frozen.current;

  return (
    <MotionRoot>
      <main className="ext-popup">
        <PopupHeader
          status={status}
          available={available}
          settingsOpen={settingsOpen}
          onToggleSettings={() => setSettingsOpen(open => !open)}
        />

        <div className="ext-body">
          <ContentArrival identity={available ? 'capture' : (status?.state ?? 'disconnected')}>
            {available ? (
              <section className="ext-section" aria-label="收藏当前页">
                <div className="ext-snapshot">
                  <div className="ext-snapshot-top">
                    <span className="ext-snapshot-source" title={page?.url}>
                      {page
                        ? [page.siteName || formatSourceDisplay(page.url), page.author].filter(Boolean).join(' · ')
                        : '当前页面'}
                    </span>
                    {page?.readableMarkdown ? (
                      <span className="ext-chip ext-chip--moss">已提取网页正文快照</span>
                    ) : page ? (
                      <span className="ext-chip ext-chip--neutral">仅链接快照</span>
                    ) : null}
                  </div>
                  <h2 className="ext-snapshot-title">
                    {page?.title || (page ? new URL(page.url).hostname : '准备收集…')}
                  </h2>
                  {page?.description ? (
                    <>
                      <p className="ext-snapshot-desc">{page.description}</p>
                      <p className="ext-snapshot-url" title={page.url}>
                        {page.url}
                      </p>
                    </>
                  ) : (
                    page?.url && (
                      <p className="ext-snapshot-desc" title={page.url}>
                        {page.url}
                      </p>
                    )
                  )}
                  {pageError && (
                    <p className="ext-snapshot-error" role="status">
                      {pageError}
                    </p>
                  )}
                </div>

                <div className="ext-field">
                  <label htmlFor="entry" className="ext-field-label">
                    追记（可选）
                  </label>
                  <Textarea
                    id="entry"
                    className="ext-textarea text-base"
                    ref={entryRef}
                    value={entry}
                    rows={3}
                    maxLength={10000}
                    onChange={event => setEntry(event.target.value)}
                    onKeyDown={onEntryKeyDown}
                    disabled={inputsLocked}
                    placeholder="为什么想留下它？"
                  />
                </div>

                <div className="ext-field">
                  <label htmlFor="tags" className="ext-field-label">
                    标签（可选）
                  </label>
                  <div
                    className={`ext-tags-box${inputsLocked ? ' is-disabled' : ''}`}
                    onMouseDown={event => {
                      if (event.target === event.currentTarget) {
                        event.preventDefault();
                        tagInputRef.current?.focus();
                      }
                    }}
                  >
                    {tags.map(tag => (
                      <span key={tag} className="ext-chip">
                        <span className="ext-chip-label">#{tag}</span>
                        <button
                          type="button"
                          className="ext-chip-remove"
                          disabled={inputsLocked}
                          onClick={() => removeTag(tag)}
                          aria-label={`移除标签 ${tag}`}
                          data-tip="移除标签"
                        >
                          <svg className="ext-ico-xs" viewBox="0 0 24 24" aria-hidden="true">
                            <path d="M18 6 6 18" />
                            <path d="m6 6 12 12" />
                          </svg>
                        </button>
                      </span>
                    ))}
                    <Input
                      id="tags"
                      ref={tagInputRef}
                      className="ext-tags-input"
                      type="text"
                      value={tagDraft}
                      onChange={event => setTagDraft(event.target.value)}
                      onKeyDown={onTagKeyDown}
                      disabled={inputsLocked}
                      placeholder={tags.length > 0 ? '继续添加标签…' : '添加标签后回车，可用逗号分隔…'}
                    />
                  </div>
                </div>

                <Button
                  variant="primary"
                  className="ext-primary-btn"
                  type="button"
                  disabled={!page || saving || !!job}
                  onClick={() => void save()}
                >
                  <span>{saving ? '正在保存…' : job ? jobLabel(job) : frozen.current ? '重试收藏' : '收藏'}</span>
                  {!saving && !job && (
                    <kbd className="ext-btn-kbd" aria-hidden="true">
                      ⌘↵
                    </kbd>
                  )}
                </Button>

                <span className="sr-only" role="status" aria-live="polite">
                  {job ? jobLabel(job) : saving ? '正在保存…' : ''}
                </span>
                <DisclosureBody open={Boolean(job || saving)}>
                  <div className="ext-save-status">
                    {job?.state === 'succeeded' && (
                      <Button
                        className="ext-secondary-btn"
                        ref={openRef}
                        variant="secondary"
                        type="button"
                        onClick={() => openCard(job)}
                      >
                        打开卡片
                      </Button>
                    )}
                    {job && ['unknown', 'failed'].includes(job.state) && (
                      <Button
                        className="ext-secondary-btn"
                        variant="secondary"
                        type="button"
                        disabled={busy}
                        onClick={() => void retry(job)}
                      >
                        重试保存
                      </Button>
                    )}
                    {job?.state === 'queued' && (
                      <p className="ext-hint-text">内容已加入队列，关闭弹窗后仍会继续保存。</p>
                    )}
                  </div>
                </DisclosureBody>
              </section>
            ) : (
              <ConnectionCard
                status={status}
                server={server}
                busy={busy}
                onServerChange={setServer}
                onLogin={() => void login()}
                onRestorePermission={() => void restorePermission()}
              />
            )}
          </ContentArrival>

          <p className={error ? 'ext-error-banner' : 'sr-only'} role="status" aria-live="polite">
            {error}
          </p>

          <RecentJobsList
            jobs={recentJobs}
            server={status?.server}
            available={available}
            busy={busy}
            onRetry={item => void retry(item)}
          />

          {available && (
            <SettingsDisclosure
              open={settingsOpen}
              server={status?.server}
              email={status?.identity?.email}
              busy={busy}
              onLogout={() => void logout()}
            />
          )}
        </div>
      </main>
    </MotionRoot>
  );
}

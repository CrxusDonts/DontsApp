import { extractPlainText } from '@dontsapp/editor';
import { useBlocker } from '@tanstack/react-router';
import { useEffect, useMemo, useRef, useState } from 'react';
import { useBackendClient } from '../../app/providers';
import { confirmAction } from '../../ui/confirm-action';
import { useCopyState } from '../../ui/copy-text';
import { getErrorMessage } from '../../ui/error-message';
import { createAssetApi } from '../assets/asset-api';
import { BlogApiError, type BlogPostRecord, type BlogPreview, type BlogSiteDraft, createBlogApi } from './blog-api';
import type { BlogSiteStep } from './blog-settings-chrome';
import { publicationStorage } from './publication-storage';
import { PublishFlow } from './publish-flow';

export type BlogManagementTab = 'site' | 'posts' | 'tags' | 'shares';

const emptyDraft: BlogSiteDraft = {
  siteKey: '',
  name: '',
  tagline: '',
  role: '',
  introduction: '',
  about: { type: 'doc', content: [{ type: 'paragraph', attrs: { blockId: 'about-empty' }, content: [] }] },
  avatarAssetId: null,
  links: [],
};

export function useBlogSettingsController({
  initialTab,
  viewKey,
}: {
  initialTab?: BlogManagementTab | undefined;
  viewKey?: string | undefined;
}) {
  const viewStorageKey = viewKey ? `dontsapp:blog-view:v1:${viewKey}` : null;
  const restored = useMemo(() => {
    if (!viewStorageKey) return null;
    try {
      const value = JSON.parse(sessionStorage.getItem(viewStorageKey) ?? 'null');
      return value && typeof value === 'object' ? value : null;
    } catch {
      return null;
    }
  }, [viewStorageKey]);

  const client = useBackendClient();
  const api = useMemo(() => createBlogApi(client), [client]);
  const assets = useMemo(() => createAssetApi(client), [client]);
  const [tab, setTab] = useState<BlogManagementTab>(
    initialTab ?? (['site', 'posts', 'tags', 'shares'].includes(restored?.tab) ? restored.tab : 'site'),
  );
  const [step, setStep] = useState<BlogSiteStep>(restored?.step === 'about' ? 'about' : 'basic');

  useEffect(() => {
    if (!viewStorageKey) return;
    try {
      sessionStorage.setItem(viewStorageKey, JSON.stringify({ tab, step: step === 'about' ? 'about' : 'basic' }));
    } catch {
      /* optional view state */
    }
  }, [viewStorageKey, tab, step]);

  const [resultUrl, setResultUrl] = useState<string | null>(null);
  const resultButton = useRef<HTMLButtonElement>(null);
  const stepHeading = useRef<HTMLHeadingElement>(null);
  const focusStep = useRef(false);
  const nameInput = useRef<HTMLInputElement>(null);
  const { copied: copiedUrl, copy: copyUrlValue } = useCopyState(1800);
  const [noticeTone, setNoticeTone] = useState<'error' | 'success' | 'info'>('info');
  const [busyLabel, setBusyLabel] = useState('正在处理…');
  const [draft, setDraft] = useState<BlogSiteDraft>(emptyDraft);
  const [revision, setRevision] = useState(0);
  const [origin, setOrigin] = useState<string | null>(null);
  const [postChanges, setPostChanges] = useState({ revision: 0, receipts: new Map<string, BlogPostRecord>() });
  const recordPostChanges = (changed: BlogPostRecord[]) => {
    setPostChanges(previous => {
      const receipts = new Map(previous.receipts);
      for (const post of changed) {
        if ((receipts.get(post.id)?.revision ?? -1) <= post.revision) receipts.set(post.id, post);
      }
      return { revision: previous.revision + 1, receipts };
    });
  };

  const [about, setAbout] = useState('');
  const [loading, setLoading] = useState(true);
  const [loaded, setLoaded] = useState(false);
  const [previewReady, setPreviewReady] = useState(false);
  const [preview, setPreview] = useState<BlogPreview | null>(null);
  const [notice, setNotice] = useState('');
  const [busy, setBusy] = useState(false);
  const [tagBusy, setTagBusy] = useState(false);
  const [dirty, setDirty] = useState(false);
  const [unknown, setUnknown] = useState(false);
  const [departureOpen, setDepartureOpen] = useState(false);
  const [departureSaving, setDepartureSaving] = useState(false);
  const departure = useRef<((blocked: boolean) => void) | null>(null);
  const finishDeparture = (blocked: boolean) => {
    const resolve = departure.current;
    departure.current = null;
    setDepartureOpen(false);
    resolve?.(blocked);
  };
  const state = useRef({ draft, revision });
  state.current = { draft, revision };
  const active = useRef(false);
  const withdrawal = useRef<{ id: string; baseRevision: number; operationId: string; post: BlogPostRecord } | null>(
    null,
  );
  const flow = useMemo(
    () => new PublishFlow(async value => api.prepareSite(value), api.publish, publicationStorage('site')),
    [api],
  );

  useEffect(() => {
    if (flow.pending) {
      setUnknown(true);
      setTab('site');
      setStep('preview');
      setNoticeTone('error');
      setNotice('上次站点发布结果尚未确认，请重试。');
    }
  }, [flow]);

  useBlocker({
    disabled: !dirty && !unknown && !tagBusy,
    enableBeforeUnload: dirty || unknown || tagBusy,
    shouldBlockFn: () => {
      if (tagBusy || unknown || busy || departure.current) return true;
      if (!dirty) return false;
      return new Promise<boolean>(resolve => {
        departure.current = resolve;
        setDepartureOpen(true);
      });
    },
  });

  useEffect(() => {
    if (step === 'complete') resultButton.current?.focus();
    else if (focusStep.current) {
      stepHeading.current?.focus();
      focusStep.current = false;
    }
  }, [step]);

  const moveTo = (value: BlogSiteStep) => {
    setNotice('');
    focusStep.current = true;
    setStep(value);
  };

  const load = async () => {
    setLoading(true);
    try {
      const config = await api.site();
      setOrigin(config.origin);
      const value = config.site?.draft ?? emptyDraft;
      setDraft(value);
      setRevision(config.site?.revision ?? 0);
      setAbout(extractPlainText(value.about));
      setDirty(false);
      setLoaded(true);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    let mounted = true;
    void load().catch(() => {
      if (mounted) {
        setNoticeTone('error');
        setNotice('无法读取博客配置，请重试。');
      }
    });
    return () => {
      mounted = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps -- initial load tracks api identity only
  }, [api]);

  const change = (value: BlogSiteDraft) => {
    if (unknown) return;
    flow.invalidate();
    setPreview(null);
    setDraft(value);
    setNotice('');
    setDirty(true);
  };

  const run = async (action: () => Promise<void>, label = '正在处理…') => {
    if (active.current) return;
    active.current = true;
    setBusy(true);
    setBusyLabel(label);
    setNotice('');
    try {
      await action();
    } catch (error) {
      if (error instanceof BlogApiError && [400, 401, 404, 409, 422].includes(error.status)) {
        const wasPublication = Boolean(flow.pending);
        flow.rejected();
        if (wasPublication) moveTo('about');
        withdrawal.current = null;
        setUnknown(false);
        setPreview(null);
      }
      setUnknown(Boolean(flow.pending || withdrawal.current));
      setNoticeTone('error');
      setNotice(getErrorMessage(error, '操作失败，请重试。'));
    } finally {
      active.current = false;
      setBusy(false);
    }
  };

  const save = async () => {
    const result = await api.saveSite(state.current.revision, {
      ...state.current.draft,
      links: state.current.draft.links.map(link => ({ label: link.label.trim(), url: link.url.trim() })),
    });
    setRevision(result.revision);
    setDirty(false);
    return result.revision;
  };

  const next = () => {
    if (!loaded || busy || unknown) return;
    if (!draft.name.trim()) {
      setNoticeTone('error');
      setNotice('请填写站点名称。');
      nameInput.current?.focus();
      return;
    }
    moveTo('about');
  };

  const prepare = () => {
    if (!loaded || busy || unknown) return;
    if (!origin) {
      setNoticeTone('error');
      setNotice('博客地址尚未配置，请重新读取后重试。');
      return;
    }
    if (!draft.name.trim()) {
      moveTo('basic');
      setNoticeTone('error');
      setNotice('请填写站点名称。');
      return;
    }
    setPreviewReady(false);
    void run(async () => {
      const result = await flow.prepare(save);
      setPreview(result);
      moveTo('preview');
    }, '正在保存草稿并生成预览…');
  };

  const confirm = () =>
    void run(async () => {
      setUnknown(true);
      const result = await flow.confirm();
      setUnknown(false);
      setRevision(result.revision);
      setPreview(null);
      setResultUrl(result.url ?? origin);
      setDirty(false);
      moveTo('complete');
    }, '正在确认站点发布…');

  const withdraw = (post: BlogPostRecord) =>
    void run(async () => {
      if (
        !withdrawal.current &&
        !(await confirmAction(`撤回「${post.metadata.title}」后，读者将无法访问文章和其中的媒体。`, {
          title: '撤回文章？',
          confirmLabel: '撤回文章',
          cancelLabel: '保留文章',
        }))
      )
        return;
      withdrawal.current ??= { id: post.id, baseRevision: post.revision, operationId: crypto.randomUUID(), post };
      setUnknown(true);
      const request = withdrawal.current;
      const receipt = await api.withdraw(request.id, {
        baseRevision: request.baseRevision,
        operationId: request.operationId,
      });
      withdrawal.current = null;
      setUnknown(false);
      recordPostChanges([{ ...request.post, revision: receipt.revision, status: receipt.status }]);
      setNoticeTone('success');
      setNotice('文章已撤回。');
    }, '正在撤回文章…');

  const reload = () =>
    void run(async () => {
      if (
        dirty &&
        !(await confirmAction('重新读取会丢弃尚未保存的站点资料。', {
          title: '重新读取资料？',
          confirmLabel: '重新读取',
          cancelLabel: '继续编辑',
        }))
      )
        return;
      await load();
      moveTo('basic');
    }, '正在重新读取…');

  const publicBlogUrl = loaded && origin && draft.siteKey.trim() ? `${origin}/blog/${draft.siteKey.trim()}` : null;
  const statusLabel = loading
    ? '正在读取'
    : !loaded
      ? '无法读取资料'
      : dirty
        ? '有未保存的更改'
        : revision > 0
          ? '草稿已保存'
          : '尚未保存资料';

  const copyBlogUrl = async () => {
    if (!publicBlogUrl) return;
    await copyUrlValue(publicBlogUrl);
  };

  return {
    api,
    assets,
    state,
    tab,
    setTab,
    step,
    moveTo,
    resultUrl,
    resultButton,
    stepHeading,
    nameInput,
    copiedUrl,
    copyBlogUrl,
    notice,
    setNotice,
    noticeTone,
    setNoticeTone,
    busy,
    busyLabel,
    tagBusy,
    setTagBusy,
    draft,
    revision,
    origin,
    about,
    setAbout,
    loading,
    loaded,
    previewReady,
    setPreviewReady,
    preview,
    dirty,
    unknown,
    postChanges,
    recordPostChanges,
    departureOpen,
    departureSaving,
    setDepartureSaving,
    finishDeparture,
    flow,
    withdrawal,
    publicBlogUrl,
    statusLabel,
    run,
    save,
    change,
    next,
    prepare,
    confirm,
    withdraw,
    reload,
  };
}

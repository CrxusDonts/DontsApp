import { QueryClientContext } from '@tanstack/react-query';
import { useCallback, useContext, useEffect, useMemo, useState } from 'react';
import { useBackendClient } from '../../app/providers';
import { useCopyState } from '../../ui/copy-text';
import { getErrorMessage } from '../../ui/error-message';
import { notify } from '../../ui/notifications';
import {
  createShareApi,
  type DocumentShareView,
  documentShareQueryKey,
  documentSharesQueryKey,
  isShareLive,
  resolveShareUrl,
  type ShareApi,
  ShareApiError,
} from './share-api';

export type ExpiryPreset = 'never' | '7d' | '30d';

const DAY_MS = 24 * 60 * 60 * 1000;

function inferPreset(share: DocumentShareView | null | undefined): ExpiryPreset {
  if (!share?.expiresAt) return 'never';
  const remainingMs = Date.parse(share.expiresAt) - Date.now();
  if (Number.isNaN(remainingMs)) return 'never';
  return remainingMs <= 14 * DAY_MS ? '7d' : '30d';
}

function buildExpiryRequest(preset: ExpiryPreset) {
  if (preset === 'never') {
    return { expirationPolicy: 'never' as const };
  }
  const days = preset === '7d' ? 7 : 30;
  return {
    expirationPolicy: 'until' as const,
    expiresAt: new Date(Date.now() + days * DAY_MS).toISOString(),
  };
}

export function statusMeta(share: DocumentShareView | null): {
  label: string;
  tone: 'success' | 'warning' | 'neutral';
} {
  if (!share) return { label: '未分享', tone: 'neutral' };
  if (share.expired) return { label: '已过期', tone: 'warning' };
  if (share.enabled) return { label: '分享中', tone: 'success' };
  return { label: '已关闭', tone: 'neutral' };
}

export function useDocumentShareController({
  open,
  documentId,
  beforeShare,
  disabledReason,
  apiOverride,
  onShareChange,
}: {
  open: boolean;
  documentId: string;
  beforeShare?: (() => Promise<number>) | undefined;
  disabledReason?: string | undefined;
  apiOverride?: ShareApi | undefined;
  onShareChange?: ((share: DocumentShareView | null) => void) | undefined;
}) {
  const client = useBackendClient();
  const queryClient = useContext(QueryClientContext);
  const api = useMemo(() => apiOverride ?? createShareApi(client), [apiOverride, client]);
  const [share, setShare] = useState<DocumentShareView | null>(
    () => queryClient?.getQueryData<DocumentShareView | null>(documentShareQueryKey(documentId)) ?? null,
  );
  const [loading, setLoading] = useState(false);
  const [loadError, setLoadError] = useState('');
  const [reloadNonce, setReloadNonce] = useState(0);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [conflict, setConflict] = useState(false);
  const [confirmAction, setConfirmAction] = useState<'rotate' | 'delete' | null>(null);
  const { copied, copy, reset: resetCopy } = useCopyState(2000);

  const refetchShare = useCallback(() => setReloadNonce(n => n + 1), []);

  useEffect(() => {
    if (!open) return;
    const controller = new AbortController();
    setLoading(true);
    setLoadError('');
    void api
      .get(documentId, controller.signal)
      .then(value => {
        if (controller.signal.aborted) return;
        setShare(value);
        queryClient?.setQueryData(documentShareQueryKey(documentId), value);
      })
      .catch(err => {
        if (!controller.signal.aborted) {
          setLoadError(getErrorMessage(err, '无法读取分享状态'));
        }
      })
      .finally(() => {
        if (!controller.signal.aborted) setLoading(false);
      });
    return () => controller.abort();
  }, [api, documentId, open, queryClient, reloadNonce]);

  useEffect(() => {
    if (!open) {
      setError('');
      setConflict(false);
      resetCopy();
      setConfirmAction(null);
    }
  }, [open, resetCopy]);

  const syncShare = (next: DocumentShareView | null) => {
    setShare(next);
    queryClient?.setQueryData(documentShareQueryKey(documentId), next);
    void queryClient?.invalidateQueries({ queryKey: documentSharesQueryKey });
    onShareChange?.(next);
  };

  const runMutation = async (fn: () => Promise<void>) => {
    if (busy) return;
    setBusy(true);
    setError('');
    setConflict(false);
    setConfirmAction(null);
    try {
      await fn();
    } catch (err) {
      if (err instanceof ShareApiError && err.status === 409) {
        setConflict(true);
        setError('分享配置已在其他窗口更新，请重新读取后重试。');
      } else {
        setError(getErrorMessage(err, '操作失败，请稍后重试。'));
      }
    } finally {
      setBusy(false);
    }
  };

  const handleToggle = (nextEnabled: boolean) => {
    if (nextEnabled && disabledReason) {
      setError(disabledReason);
      return;
    }
    void runMutation(async () => {
      if (nextEnabled && beforeShare) await beforeShare();
      const policyBody = !share
        ? { expirationPolicy: 'never' as const }
        : nextEnabled && share.expired
          ? { expirationPolicy: 'never' as const }
          : { expirationPolicy: 'keep' as const };
      const saved = await api.upsert(documentId, {
        enabled: nextEnabled,
        ...policyBody,
        baseRevision: share?.revision ?? 0,
      });
      syncShare(saved);
      notify({
        topic: 'document-share',
        tone: 'success',
        message: nextEnabled ? '已开启分享链接' : '已关闭分享链接',
      });
    });
  };

  const handleExpiryChange = (preset: ExpiryPreset) => {
    if (!share) return;
    if (disabledReason && (share.enabled || share.expired)) {
      setError(disabledReason);
      return;
    }
    void runMutation(async () => {
      const shouldEnable = share.enabled || share.expired;
      if (shouldEnable && beforeShare) await beforeShare();
      const saved = await api.upsert(documentId, {
        enabled: shouldEnable,
        ...buildExpiryRequest(preset),
        baseRevision: share.revision,
      });
      syncShare(saved);
      notify({
        topic: 'document-share',
        tone: 'success',
        message: preset === 'never' ? '已设为永久有效' : `已设为 ${preset === '7d' ? '7 天' : '30 天'}内有效`,
      });
    });
  };

  const handleRotate = () => {
    if (!share) return;
    void runMutation(async () => {
      const rotated = await api.rotate(documentId, share.revision);
      syncShare(rotated);
      notify({ topic: 'document-share', tone: 'success', message: '已重置分享链接，旧链接立即失效' });
    });
  };

  const handleDelete = () => {
    if (!share) return;
    void runMutation(async () => {
      await api.remove(documentId);
      syncShare(null);
      notify({ topic: 'document-share', tone: 'success', message: '已删除分享链接' });
    });
  };

  const shareUrl = share ? resolveShareUrl(share) : '';
  const handleCopy = async () => {
    if (!shareUrl) return;
    if (await copy(shareUrl)) {
      notify({ topic: 'document-share-copy', tone: 'success', message: '分享链接已复制' });
    } else {
      setError('无法访问剪贴板，请手动选中上方链接复制。');
    }
  };

  return {
    share,
    live: isShareLive(share),
    status: statusMeta(share),
    shareUrl,
    activePreset: inferPreset(share),
    loading,
    loadError,
    busy,
    error,
    setError,
    conflict,
    setConflict,
    copied,
    confirmAction,
    setConfirmAction,
    refetchShare,
    handleToggle,
    handleExpiryChange,
    handleRotate,
    handleDelete,
    handleCopy,
  };
}

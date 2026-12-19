import { backendData } from '@dontsapp/api-client';
import { useQuery } from '@tanstack/react-query';
import { useEffect, useMemo, useRef, useState } from 'react';
import { useAuthSession } from '../../../app/auth-providers';
import { useBackendClient } from '../../../app/providers';
import { queryKeys } from '../../../app/query-keys';
import { platformStorageName } from '../../../platform/storage-scope';
import { createAssetApi } from '../../assets/asset-api';
import { createCaptureApi, createCaptureWriterApi } from '../capture-api';
import { CaptureComposer, type CaptureComposerProps } from './capture-composer';
import { CaptureStore } from './capture-store';
import { QuickCaptureBar, type QuickCaptureHandle } from './quick-capture-bar';

/** One account-owned draft shared by the inline input and the complete composer. */
export function CaptureComposerHost({
  quick = false,
  disabled = false,
  pendingText,
  composeSignal,
  onComposeHandled,
}: {
  quick?: boolean;
  disabled?: boolean;
  pendingText?: CaptureComposerProps['pendingText'];
  composeSignal?: number | undefined;
  onComposeHandled?: (() => void) | undefined;
}) {
  const [open, setOpen] = useState(false);
  const pending = useRef(new Set<Promise<unknown>>());
  const trackCheckpoint = (promise: Promise<unknown>) => {
    pending.current.add(promise);
    void promise.finally(() => pending.current.delete(promise)).catch(() => undefined);
  };
  const quickInput = useRef<QuickCaptureHandle>(null);
  const [store, setStore] = useState<CaptureStore | null>(null);
  const [error, setError] = useState('');
  const client = useBackendClient();
  const session = useAuthSession();
  const api = useMemo(() => createCaptureWriterApi(client), [client]);
  const assetApi = useMemo(() => createAssetApi(client), [client]);
  const readApi = useMemo(() => createCaptureApi(client), [client]);
  const tagSuggestions = useQuery({
    queryKey: queryKeys.captures.tags,
    queryFn: ({ signal }) => readApi.listTags!(signal),
    enabled: Boolean(store && (quick || open)),
    refetchOnWindowFocus: false,
    staleTime: 30_000,
  });
  const existingTags = Array.isArray(tagSuggestions.data) ? tagSuggestions.data.map(item => item.name) : undefined;

  useEffect(() => {
    const controller = new AbortController();
    const isCurrent = session.createSessionGuard();
    let owned: CaptureStore | null = null;
    const unsubscribe = session.subscribe(event => {
      if (event !== 'signed-out') return;
      controller.abort();
      setStore(null);
      setOpen(false);
    });
    void client
      .GET('/api/v1/auth/me', { signal: controller.signal })
      .then(result => {
        if (controller.signal.aborted || !isCurrent()) return;
        const user = backendData(result);
        if (!user?.id) throw new Error('无法确认草稿所属账号');
        owned = new CaptureStore(platformStorageName('dontsapp-backend-capture-drafts-v1'), { userId: user.id });
        setStore(owned);
      })
      .catch(() => {
        if (!controller.signal.aborted) setError('无法确认草稿所属账号，请刷新后重试。');
      });
    return () => {
      controller.abort();
      unsubscribe();
      // Child cleanup may still checkpoint the last local edit.
      if (owned)
        void Promise.resolve()
          .then(() => Promise.allSettled([...pending.current]))
          .then(() => owned?.close());
    };
  }, [client, session]);

  const handledComposeSignal = useRef(0);
  const onComposeHandledRef = useRef(onComposeHandled);
  onComposeHandledRef.current = onComposeHandled;

  useEffect(() => {
    if (!composeSignal || composeSignal === handledComposeSignal.current || disabled) return;
    handledComposeSignal.current = composeSignal;
    if (quickInput.current) void quickInput.current.expand();
    else setOpen(true);
    onComposeHandledRef.current?.();
  }, [composeSignal, disabled]);

  useEffect(() => {
    if (!disabled && pendingText?.text) setOpen(true);
  }, [disabled, pendingText?.text]);

  return (
    <>
      {quick && store ? (
        <QuickCaptureBar
          onCheckpoint={trackCheckpoint}
          ref={quickInput}
          store={store}
          api={api}
          assetApi={assetApi}
          existingTags={existingTags}
          suspended={open}
          disabled={disabled}
          onExpand={() => setOpen(true)}
        />
      ) : null}
      {quick && !store && !error && (
        <div
          role="status"
          aria-label="正在准备收集框"
          className="da-glass-panel flex h-[54px] items-center justify-between rounded-da-panel px-5"
        >
          <div className="h-3.5 w-48 max-w-full rounded-full bg-da-well da-skeleton" />
          <div className="h-7 w-20 rounded-full bg-da-well da-skeleton" />
        </div>
      )}
      {quick && error ? (
        <p role="alert" className="m-0 text-xs text-da-danger">
          {error}
        </p>
      ) : null}
      {store ? (
        <CaptureComposer
          onCheckpoint={trackCheckpoint}
          open={open}
          store={store}
          api={api}
          assetApi={assetApi}
          existingTags={existingTags}
          pendingText={pendingText}
          onClose={() => setOpen(false)}
        />
      ) : null}
    </>
  );
}

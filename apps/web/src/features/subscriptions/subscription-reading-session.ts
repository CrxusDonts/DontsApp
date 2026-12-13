import { BackendApiError } from '@dontsapp/api-client';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useEffect, useRef, useState } from 'react';
import type {
  SubscriptionApi,
  SubscriptionDetail,
  SubscriptionEntry,
  SubscriptionSaveRequest,
  SubscriptionStateRequest,
} from './subscription-api';
import { useSubscriptionStateQueue } from './subscription-state-queue';
import { detailKey, mergeEntryFields, type SubscriptionEntryField } from './subscription-timeline';

const EXCERPT_LIMIT = 20_000;

export function safeSubscriptionLink(
  value?: string | null,
  appOrigin = globalThis.location?.origin,
): string | undefined {
  if (!value || !/^https?:\/\//i.test(value)) return undefined;
  try {
    const url = new URL(value);
    if (url.username || url.password || url.origin === appOrigin) return undefined;
    return url.href;
  } catch {
    return undefined;
  }
}

export function subscriptionError(error: unknown, fallback: string): string {
  if (error instanceof BackendApiError && error.status < 500 && error.desc) return error.desc;
  return fallback;
}

export function needsSubscriptionExcerpt(
  markdown: string,
  source: SubscriptionSaveRequest['contentSource'],
  detail: SubscriptionDetail,
) {
  const longBodyLimit = detail.entry.url && (source === 'extracted' || detail.contentKind === 'body');
  return longBodyLimit ? markdown.length > 120_000 : subscriptionExcerptLength(markdown) > EXCERPT_LIMIT;
}

export function subscriptionExcerptLength(excerpt: string): number {
  return Array.from(excerpt).length;
}

/** A textarea turns CRLF into one line break, but the server checks the original Markdown. */
export function selectedMarkdownExcerpt(markdown: string, from: number, to: number): string {
  const originalOffset = (position: number) => {
    let extra = 0;
    for (const match of markdown.matchAll(/\r\n/g)) {
      if (match.index - extra >= position) break;
      extra++;
    }
    return position + extra;
  };
  return markdown.slice(originalOffset(from), originalOffset(to));
}

export function validSubscriptionExcerpt(markdown: string, excerpt: string): boolean {
  return excerpt.trim().length > 0 && subscriptionExcerptLength(excerpt) <= EXCERPT_LIMIT && markdown.includes(excerpt);
}

export function useSubscriptionReadingSession({
  api,
  id,
  explicit,
  onEntry,
  onSaved,
}: {
  api: SubscriptionApi;
  id: string;
  explicit: boolean;
  onEntry: (entry: SubscriptionEntry, fields: readonly SubscriptionEntryField[]) => Promise<void>;
  onSaved: (captureId: string, trashed: boolean, excerpt: boolean) => void;
}) {
  const queryClient = useQueryClient();
  const query = useQuery({
    queryKey: detailKey(id),
    queryFn: ({ signal }) => api.detail(id, signal),
    staleTime: 0,
    refetchOnWindowFocus: 'always',
    retry: false,
  });
  const [source, setSource] = useState<SubscriptionSaveRequest['contentSource']>('feed');
  const readAttempted = useRef(false);
  const writes = useSubscriptionStateQueue();
  const [stateError, setStateError] = useState<{ message: string; patch: SubscriptionStateRequest }>();
  const [readingBusy, setReadingBusy] = useState(false);
  const [starBusy, setStarBusy] = useState(false);
  const [extractBusy, setExtractBusy] = useState(false);
  const [extractError, setExtractError] = useState<string>();
  const [saveStage, setSaveStage] = useState<'saving' | 'checking'>();
  const [saveError, setSaveError] = useState<string>();
  const [selectionRequired, setSelectionRequired] = useState(false);
  const [excerptOpen, setExcerptOpen] = useState(false);
  const detail = query.data;
  const contentSource = source === 'extracted' && detail?.extractedMarkdown ? 'extracted' : 'feed';
  const markdown = (contentSource === 'extracted' ? detail?.extractedMarkdown : detail?.markdown) ?? '';

  const patchEntry = (patch: SubscriptionStateRequest, automatic = false) => {
    const setBusy = patch.read === undefined ? setStarBusy : setReadingBusy;
    if (patch.read !== undefined) readAttempted.current = true;
    setBusy(true);
    setStateError(undefined);
    void writes(async () => {
      try {
        if (automatic && queryClient.getQueryData<SubscriptionDetail>(detailKey(id))?.entry.read) return;
        const entry = await api.state(id, patch);
        await queryClient.cancelQueries({ queryKey: detailKey(id) });
        await onEntry(entry, [patch.read === undefined ? 'starred' : 'read']);
      } catch (error) {
        setStateError({ message: subscriptionError(error, '未能同步阅读状态。'), patch });
      } finally {
        setBusy(false);
      }
    });
  };
  useEffect(() => {
    if (!explicit) {
      readAttempted.current = false;
      return;
    }
    if (!detail || query.isFetching || query.isError || readAttempted.current) return;
    readAttempted.current = true;
    if (!detail.entry.read) patchEntry({ read: true }, true);
  });

  const extract = async () => {
    setExtractBusy(true);
    setExtractError(undefined);
    try {
      const before = queryClient.getQueryData<SubscriptionDetail>(detailKey(id))?.entry;
      const extracted = await api.extract(id);
      await queryClient.cancelQueries({ queryKey: detailKey(id) });
      queryClient.setQueryData<SubscriptionDetail>(detailKey(id), current => ({
        ...extracted,
        entry:
          current && current.entry !== before
            ? mergeEntryFields(extracted.entry, current.entry, ['read', 'starred', 'captureId', 'captureTrashed'])
            : extracted.entry,
      }));
      setSource('extracted');
      setSelectionRequired(false);
      setSaveError(undefined);
    } catch (error) {
      setExtractError(subscriptionError(error, '暂未提取到正文。'));
    } finally {
      setExtractBusy(false);
    }
  };
  const setContentSource = (next: SubscriptionSaveRequest['contentSource']) => {
    setSource(next);
    setSelectionRequired(false);
    setSaveError(undefined);
  };
  const completeSave = async (entry: SubscriptionEntry, excerpt: boolean) => {
    await queryClient.cancelQueries({ queryKey: detailKey(id) });
    await onEntry(entry, ['captureId', 'captureTrashed']);
    await queryClient.invalidateQueries({ queryKey: ['captures'] });
    setExcerptOpen(false);
    if (entry.captureId) onSaved(entry.captureId, entry.captureTrashed, excerpt);
  };
  const save = async (excerpt?: string) => {
    if (!detail || saveStage) return;
    if (excerpt === undefined && (selectionRequired || needsSubscriptionExcerpt(markdown, contentSource, detail))) {
      setExcerptOpen(true);
      return;
    }
    if (excerpt !== undefined && !validSubscriptionExcerpt(markdown, excerpt)) return;
    const savedExcerpt = excerpt !== undefined || (contentSource === 'feed' && detail.contentKind === 'summary');
    setSaveStage('saving');
    setSaveError(undefined);
    try {
      const saved = await api.save(id, {
        version: detail.version,
        contentSource,
        ...(excerpt === undefined ? {} : { excerpt }),
      });
      await completeSave({ ...detail.entry, captureId: saved.captureId, captureTrashed: saved.trashed }, savedExcerpt);
    } catch (error) {
      if (error instanceof BackendApiError && error.status === 409) {
        setExcerptOpen(false);
        setSelectionRequired(false);
        await query.refetch();
        setSaveError('内容已更新，请查看当前内容后重新存入。');
      } else if (error instanceof BackendApiError && error.code === 'subscription_excerpt_required') {
        setSelectionRequired(true);
        setExcerptOpen(true);
      } else if (error instanceof BackendApiError && error.status >= 400 && error.status < 500) {
        setSaveError(subscriptionError(error, '暂时无法存入收集箱。'));
      } else {
        setSaveStage('checking');
        try {
          const latest = await api.detail(id);
          if (latest.entry.captureId) {
            await completeSave(latest.entry, savedExcerpt);
            return;
          }
        } catch {
          // The next attempt uses the same server-side article association.
        }
        setSaveError('未能确认存入结果，请重试。');
      }
    } finally {
      setSaveStage(undefined);
    }
  };

  return {
    query,
    detail,
    markdown,
    contentSource,
    setContentSource,
    patchEntry,
    stateError,
    readingBusy,
    starBusy,
    extract,
    extractBusy,
    extractError,
    save,
    saveError,
    saveStage,
    excerptOpen,
    setExcerptOpen,
  };
}

export type SubscriptionReadingSession = ReturnType<typeof useSubscriptionReadingSession>;

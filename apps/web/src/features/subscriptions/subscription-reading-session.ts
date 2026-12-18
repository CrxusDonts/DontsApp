import { BackendApiError } from '@dontsapp/api-client';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useCallback, useEffect, useRef, useState } from 'react';
import type {
  SubscriptionApi,
  SubscriptionDetail,
  SubscriptionEntry,
  SubscriptionSaveRequest,
  SubscriptionStateRequest,
} from './subscription-api';
import { useSubscriptionStateQueue } from './subscription-state-queue';
import {
  detailKey,
  mergeEntryFields,
  type SubscriptionEntryField,
  subscriptionDetailOptions,
} from './subscription-timeline';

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

export function normalizeSubscriptionInputUrl(
  value: string,
  appOrigin = globalThis.location?.origin,
): string | undefined {
  const trimmed = value.trim();
  if (!trimmed) return undefined;
  const withScheme =
    !trimmed.includes('://') && !trimmed.startsWith('//') && !/^[a-z][a-z0-9+.-]*:/i.test(trimmed)
      ? `https://${trimmed}`
      : trimmed;
  return safeSubscriptionLink(withScheme, appOrigin);
}

export function estimateReadingMinutes(markdown: string): number {
  const stripped = markdown.replace(/```[\s\S]*?```/g, ' ').replace(/[#>*_`[\]()!-]/g, ' ');
  const cjkCount = (stripped.match(/[\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]/g) ?? []).length;
  const latinWords = stripped
    .replace(/[\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]/g, ' ')
    .trim()
    .split(/\s+/)
    .filter(Boolean).length;
  const minutes = Math.round(cjkCount / 320 + latinWords / 220);
  return Math.max(1, minutes);
}

export interface MarkdownParagraphSlice {
  index: number;
  start: number;
  end: number;
  raw: string;
  preview: string;
}

export function splitMarkdownParagraphs(markdown: string): MarkdownParagraphSlice[] {
  const slices: MarkdownParagraphSlice[] = [];
  const separator = /\r?\n\r?\n+/g;
  let lastIndex = 0;
  let match: RegExpExecArray | null;
  while ((match = separator.exec(markdown)) !== null) {
    if (match.index > lastIndex) {
      const raw = markdown.slice(lastIndex, match.index);
      if (raw.trim()) {
        slices.push({
          index: slices.length,
          start: lastIndex,
          end: match.index,
          raw,
          preview: raw.replace(/\s+/g, ' ').trim(),
        });
      }
    }
    lastIndex = match.index + match[0].length;
  }
  if (lastIndex < markdown.length) {
    const raw = markdown.slice(lastIndex);
    if (raw.trim()) {
      slices.push({
        index: slices.length,
        start: lastIndex,
        end: markdown.length,
        raw,
        preview: raw.replace(/\s+/g, ' ').trim(),
      });
    }
  }
  return slices;
}

export function leadingMarkdownExcerpt(markdown: string, maxCodePoints = EXCERPT_LIMIT): string {
  const chars = Array.from(markdown);
  if (chars.length <= maxCodePoints) return markdown;
  const candidate = chars.slice(0, maxCodePoints).join('');
  const lastBreak = candidate.lastIndexOf('\n\n');
  if (lastBreak > Math.floor(candidate.length * 0.5)) {
    return candidate.slice(0, lastBreak).trimEnd();
  }
  return candidate.trimEnd();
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
  const query = useQuery(subscriptionDetailOptions(api, id));
  const [source, setSource] = useState<SubscriptionSaveRequest['contentSource']>('feed');
  const activeIdRef = useRef(id);
  activeIdRef.current = id;
  const readAttemptedFor = useRef<string | undefined>(undefined);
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

  useEffect(() => {
    setSource('feed');
    setStateError(undefined);
    setReadingBusy(false);
    setStarBusy(false);
    setExtractBusy(false);
    setExtractError(undefined);
    setSaveStage(undefined);
    setSaveError(undefined);
    setSelectionRequired(false);
    setExcerptOpen(false);
  }, [id]);

  const detail = query.data;
  const contentSource = source === 'extracted' && detail?.extractedMarkdown ? 'extracted' : 'feed';
  const markdown = (contentSource === 'extracted' ? detail?.extractedMarkdown : detail?.markdown) ?? '';

  const patchEntry = useCallback(
    (patch: SubscriptionStateRequest, automatic = false) => {
      const targetId = id;
      const setBusy = patch.read === undefined ? setStarBusy : setReadingBusy;
      if (patch.read !== undefined) readAttemptedFor.current = targetId;
      setBusy(true);
      setStateError(undefined);
      void writes(async () => {
        try {
          if (automatic && queryClient.getQueryData<SubscriptionDetail>(detailKey(targetId))?.entry.read) return;
          const entry = await api.state(targetId, patch);
          await queryClient.cancelQueries({ queryKey: detailKey(targetId) });
          await onEntry(entry, [patch.read === undefined ? 'starred' : 'read']);
        } catch (error) {
          if (activeIdRef.current === targetId) {
            setStateError({ message: subscriptionError(error, '未能同步阅读状态。'), patch });
          }
        } finally {
          if (activeIdRef.current === targetId) setBusy(false);
        }
      });
    },
    [api, id, onEntry, queryClient, writes],
  );
  useEffect(() => {
    if (!explicit) {
      readAttemptedFor.current = undefined;
      return;
    }
    if (!detail || detail.entry.id !== id || query.isFetching || query.isError || readAttemptedFor.current === id) {
      return;
    }
    readAttemptedFor.current = id;
    if (!detail.entry.read) patchEntry({ read: true }, true);
  }, [detail, explicit, id, patchEntry, query.isError, query.isFetching]);

  const extract = async () => {
    const targetId = id;
    setExtractBusy(true);
    setExtractError(undefined);
    try {
      const before = queryClient.getQueryData<SubscriptionDetail>(detailKey(targetId))?.entry;
      const extracted = await api.extract(targetId);
      await queryClient.cancelQueries({ queryKey: detailKey(targetId) });
      queryClient.setQueryData<SubscriptionDetail>(detailKey(targetId), current => ({
        ...extracted,
        entry:
          current && current.entry !== before
            ? mergeEntryFields(extracted.entry, current.entry, ['read', 'starred', 'captureId', 'captureTrashed'])
            : extracted.entry,
      }));
      if (activeIdRef.current === targetId) {
        setSource('extracted');
        setSelectionRequired(false);
        setSaveError(undefined);
      }
    } catch (error) {
      if (activeIdRef.current === targetId) {
        setExtractError(subscriptionError(error, '暂未提取到正文。'));
      }
    } finally {
      if (activeIdRef.current === targetId) setExtractBusy(false);
    }
  };
  const setContentSource = (next: SubscriptionSaveRequest['contentSource']) => {
    setSource(next);
    setSelectionRequired(false);
    setSaveError(undefined);
  };
  const completeSave = async (targetId: string, entry: SubscriptionEntry, excerpt: boolean) => {
    await queryClient.cancelQueries({ queryKey: detailKey(targetId) });
    await onEntry(entry, ['captureId', 'captureTrashed']);
    await queryClient.invalidateQueries({ queryKey: ['captures'] });
    if (activeIdRef.current === targetId) setExcerptOpen(false);
    if (entry.captureId) onSaved(entry.captureId, entry.captureTrashed, excerpt);
  };
  const save = async (excerpt?: string) => {
    const targetId = id;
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
      const saved = await api.save(targetId, {
        version: detail.version,
        contentSource,
        ...(excerpt === undefined ? {} : { excerpt }),
      });
      await completeSave(
        targetId,
        { ...detail.entry, captureId: saved.captureId, captureTrashed: saved.trashed },
        savedExcerpt,
      );
    } catch (error) {
      if (error instanceof BackendApiError && error.status === 409) {
        if (activeIdRef.current === targetId) {
          setExcerptOpen(false);
          setSelectionRequired(false);
        }
        await query.refetch();
        if (activeIdRef.current === targetId) setSaveError('内容已更新，请查看当前内容后重新存入。');
      } else if (error instanceof BackendApiError && error.code === 'subscription_excerpt_required') {
        if (activeIdRef.current === targetId) {
          setSelectionRequired(true);
          setExcerptOpen(true);
        }
      } else if (error instanceof BackendApiError && error.status >= 400 && error.status < 500) {
        if (activeIdRef.current === targetId) setSaveError(subscriptionError(error, '暂时无法存入收集箱。'));
      } else {
        if (activeIdRef.current === targetId) setSaveStage('checking');
        try {
          const latest = await api.detail(targetId);
          if (latest.entry.captureId) {
            await completeSave(targetId, latest.entry, savedExcerpt);
            return;
          }
        } catch {
          // The next attempt uses the same server-side article association.
        }
        if (activeIdRef.current === targetId) setSaveError('未能确认存入结果，请重试。');
      }
    } finally {
      if (activeIdRef.current === targetId) setSaveStage(undefined);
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

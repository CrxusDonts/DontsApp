import { backendData } from '@dontsapp/api-client';
import { Badge } from '@dontsapp/ui/kit/badge';
import { Button, buttonVariants } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Input } from '@dontsapp/ui/kit/input';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { RollingNumber } from '@dontsapp/ui/kit/rolling-number';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { keepPreviousData, useQuery } from '@tanstack/react-query';
import { Hash, LayoutGrid, List, Plus, Search, X } from 'lucide-react';
import { LayoutGroup, motion } from 'motion/react';
import { useContext, useEffect, useId, useMemo, useRef, useState } from 'react';
import { useBackendClient } from '../../app/providers';
import { queryKeys } from '../../app/query-keys';
import { useAccountId } from '../auth/account-scope';
import type { DocumentTreeItem } from '../documents/document-contract';
import { documentPaths } from '../documents/document-tree';
import { PeekDocumentContext } from '../documents/peek-document-context';
import {
  createDocumentTagsApi,
  type DocumentTagsApi,
  useWorkspaceTagFilter,
} from '../documents/tags/use-document-tags';
import { useDocumentDisplayTitle } from '../navigation/document-display-title';
import { AllDocsListContent, type AllDocsRowItem } from './all-docs-list-content';

export interface AllDocsSummaryItem {
  id: string;
  title: string;
  updatedAt?: string | undefined;
  revision?: number | undefined;
}

export interface AllDocsDataApi {
  listDocuments(signal?: AbortSignal): Promise<readonly AllDocsSummaryItem[]>;
  listTagDocuments(tagId: string, signal?: AbortSignal): Promise<readonly AllDocsSummaryItem[]>;
}

export interface AllDocsViewProps {
  items: readonly DocumentTreeItem[];
  treePending: boolean;
  treeError: Error | null;
  retryTree: () => void;
  activeTag?: string | undefined;
  onTagChange: (tag: string | undefined) => void;
  creating?: boolean | undefined;
  onCreate: () => void;
  onOpenDocument: (documentId: string) => void | Promise<void>;
  onPrefetchDocument?: ((documentId: string) => void) | undefined;
  onPeekDocument?: ((documentId: string) => void) | undefined;
  tagsApi?: DocumentTagsApi | undefined;
  allDocsApi?: AllDocsDataApi | undefined;
}

type SortMode = 'updated' | 'title';
type ViewMode = 'list' | 'grid';

const viewModeStorageKey = 'dontsapp:all-docs-view-mode';

function readInitialViewMode(): ViewMode {
  try {
    return window.localStorage.getItem(viewModeStorageKey) === 'grid' ? 'grid' : 'list';
  } catch {
    return 'list';
  }
}

export function AllDocsView({
  items,
  treePending,
  treeError,
  retryTree,
  activeTag,
  onTagChange,
  creating = false,
  onCreate,
  onOpenDocument,
  onPrefetchDocument,
  onPeekDocument,
  tagsApi: providedTagsApi,
  allDocsApi: providedAllDocsApi,
}: AllDocsViewProps) {
  const backendClient = useBackendClient();
  const accountId = useAccountId();
  const peekContext = useContext(PeekDocumentContext);
  const openPeek = onPeekDocument ?? peekContext?.openPeek;
  const displayTitle = useDocumentDisplayTitle();
  const workspaceId = accountId ?? items[0]?.ownerId;

  const [keyword, setKeyword] = useState('');
  const [sortBy, setSortBy] = useState<SortMode>('updated');
  const [viewMode, setViewMode] = useState<ViewMode>(readInitialViewMode);
  const viewGroupId = useId();
  const tagGroupId = useId();
  const reduced = usePrefersReducedMotion();

  const tagsApi = useMemo(
    () => providedTagsApi ?? createDocumentTagsApi(backendClient),
    [backendClient, providedTagsApi],
  );

  const dataApi = useMemo<AllDocsDataApi>(
    () =>
      providedAllDocsApi ?? {
        async listDocuments(signal) {
          const result = await backendClient.GET('/api/v1/documents', {
            params: { query: { limit: 100 } },
            ...(signal === undefined ? {} : { signal }),
          });
          return backendData(result).map(doc => ({
            id: doc.id,
            title: doc.title,
            updatedAt: doc.updatedAt,
            revision: doc.revision,
          }));
        },
        async listTagDocuments(tagId, signal) {
          const result = await backendClient.GET('/api/v1/tags/{id}/documents', {
            params: { path: { id: tagId }, query: { limit: 100 } },
            ...(signal === undefined ? {} : { signal }),
          });
          return backendData(result).map(doc => ({
            id: doc.id,
            title: doc.title,
            updatedAt: doc.updatedAt,
            revision: doc.revision,
          }));
        },
      },
    [backendClient, providedAllDocsApi],
  );

  const tagFilter = useWorkspaceTagFilter(tagsApi, activeTag);
  const { workspaceTags, normalizedActiveTag, matchedTag } = tagFilter;

  const recentDocsQuery = useQuery({
    queryKey: queryKeys.documents.allDocsList(workspaceId),
    queryFn: ({ signal }) => dataApi.listDocuments(signal),
    enabled: normalizedActiveTag === undefined,
    staleTime: 30_000,
    retry: false,
  });

  const tagDocsQuery = useQuery({
    queryKey: queryKeys.documents.allDocsTag(matchedTag?.id ?? normalizedActiveTag ?? '', workspaceId),
    queryFn: ({ signal }) => dataApi.listTagDocuments(matchedTag!.id!, signal),
    enabled: Boolean(normalizedActiveTag && matchedTag?.id),
    placeholderData: (previousData, previousQuery) =>
      previousQuery?.queryKey[3] === (workspaceId ?? 'default') ? keepPreviousData(previousData) : undefined,
    staleTime: 30_000,
    retry: false,
  });

  const changeViewMode = (mode: ViewMode) => {
    setViewMode(mode);
    try {
      window.localStorage.setItem(viewModeStorageKey, mode);
    } catch {
      // 存储受限时保留本次会话视图状态。
    }
  };

  const treeById = useMemo(() => new Map(items.map(item => [item.id, item])), [items]);

  const pathById = useMemo(
    () => documentPaths(items, item => displayTitle(item.id, item.title, item.previewText ?? '', workspaceId)),
    [displayTitle, items, workspaceId],
  );

  const mergedDocs = useMemo(() => {
    if (normalizedActiveTag) {
      if (!matchedTag?.id) return [];
      return (tagDocsQuery.data ?? []).map(doc => {
        const treeItem = treeById.get(doc.id);
        return {
          id: doc.id,
          title: displayTitle(doc.id, doc.title, treeItem?.previewText ?? '', workspaceId),
          rawTitle: doc.title,
          path: pathById.get(doc.id)?.parentPath || '个人空间',
          updatedAt: doc.updatedAt,
          revision: doc.revision ?? treeItem?.revision,
        };
      });
    }

    const byId = new Map<string, AllDocsRowItem>();

    for (const doc of recentDocsQuery.data ?? []) {
      const treeItem = treeById.get(doc.id);
      byId.set(doc.id, {
        id: doc.id,
        title: displayTitle(doc.id, doc.title, treeItem?.previewText ?? '', workspaceId),
        rawTitle: doc.title,
        path: pathById.get(doc.id)?.parentPath || '个人空间',
        updatedAt: doc.updatedAt,
        revision: doc.revision ?? treeItem?.revision,
      });
    }

    for (const item of items) {
      if (byId.has(item.id)) continue;
      byId.set(item.id, {
        id: item.id,
        title: displayTitle(item.id, item.title, item.previewText ?? '', workspaceId),
        rawTitle: item.title,
        path: pathById.get(item.id)?.parentPath || '个人空间',
        updatedAt: undefined,
        revision: item.revision,
      });
    }

    return [...byId.values()];
  }, [
    displayTitle,
    items,
    matchedTag,
    normalizedActiveTag,
    pathById,
    recentDocsQuery.data,
    tagDocsQuery.data,
    treeById,
    workspaceId,
  ]);

  const filteredDocs = useMemo(() => {
    const query = keyword.trim().toLocaleLowerCase();
    const matched = query
      ? mergedDocs.filter(
          doc =>
            doc.title.toLocaleLowerCase().includes(query) ||
            doc.rawTitle.toLocaleLowerCase().includes(query) ||
            doc.path.toLocaleLowerCase().includes(query),
        )
      : mergedDocs;

    return [...matched].sort((left, right) => {
      if (sortBy === 'title') {
        const compare = left.title.localeCompare(right.title, 'zh-CN');
        return compare !== 0 ? compare : left.id.localeCompare(right.id);
      }
      const leftTime = left.updatedAt ? Date.parse(left.updatedAt) : Number.NEGATIVE_INFINITY;
      const rightTime = right.updatedAt ? Date.parse(right.updatedAt) : Number.NEGATIVE_INFINITY;
      if (rightTime !== leftTime) return rightTime - leftTime;
      return left.title.localeCompare(right.title, 'zh-CN');
    });
  }, [keyword, mergedDocs, sortBy]);

  const activeError = normalizedActiveTag
    ? (tagFilter.error ?? tagDocsQuery.error)
    : treeError && recentDocsQuery.error;
  const missingTag = Boolean(normalizedActiveTag && !tagFilter.isPending && !tagFilter.error && !matchedTag);
  const lastSettledDocsRef = useRef<{ workspaceId: string | undefined; docs: typeof filteredDocs } | null>(null);
  const rawTagPending = Boolean(
    normalizedActiveTag && (tagFilter.isPending || (matchedTag?.id && tagDocsQuery.isPending)),
  );
  const canKeepPreviousList = Boolean(
    rawTagPending &&
      !activeError &&
      !missingTag &&
      lastSettledDocsRef.current !== null &&
      lastSettledDocsRef.current.workspaceId === workspaceId &&
      lastSettledDocsRef.current.docs.length > 0,
  );
  const displayedDocs = canKeepPreviousList ? lastSettledDocsRef.current!.docs : filteredDocs;
  const isLoading = normalizedActiveTag
    ? rawTagPending && !canKeepPreviousList
    : filteredDocs.length === 0 && (treePending || recentDocsQuery.isPending);
  const isUpdatingList = Boolean(
    !isLoading &&
      !activeError &&
      !missingTag &&
      (canKeepPreviousList || (normalizedActiveTag && (tagDocsQuery.isPlaceholderData || tagDocsQuery.isFetching))),
  );

  useEffect(() => {
    const settled = normalizedActiveTag
      ? Boolean(matchedTag?.id && tagDocsQuery.isSuccess && !tagDocsQuery.isPlaceholderData)
      : filteredDocs.length > 0 || (!treePending && !recentDocsQuery.isPending);
    if (settled && !activeError && !missingTag) {
      lastSettledDocsRef.current = { workspaceId, docs: filteredDocs };
    }
  }, [
    activeError,
    filteredDocs,
    matchedTag?.id,
    missingTag,
    normalizedActiveTag,
    recentDocsQuery.isPending,
    tagDocsQuery.isPlaceholderData,
    tagDocsQuery.isSuccess,
    treePending,
    workspaceId,
  ]);
  const isTruncated = normalizedActiveTag
    ? (tagDocsQuery.data?.length ?? 0) >= 100
    : (recentDocsQuery.data?.length ?? 0) >= 100;
  const now = new Date();

  return (
    <div className="mx-auto box-border w-full max-w-[1040px] px-4 pt-4 pb-14 font-da-ui text-da-ink sm:px-6 sm:pt-7">
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div className="min-w-0">
          <div className="flex flex-wrap items-center gap-2.5">
            <h1 className="m-0 text-[30px] leading-tight font-bold text-da-ink sm:text-[34px]">全部文档</h1>
            {activeTag && (
              <Badge tone="accent" className="gap-1 py-0.5 pr-1 pl-2.5 text-xs">
                <Hash size={11} aria-hidden="true" />
                <span>{matchedTag?.name ?? activeTag}</span>
                <button
                  type="button"
                  aria-label="清除标签筛选"
                  onClick={() => onTagChange(undefined)}
                  className="inline-grid size-4 cursor-pointer place-items-center rounded-full border-0 bg-transparent p-0 text-inherit hover:bg-da-well"
                >
                  <X size={11} aria-hidden="true" />
                </button>
              </Badge>
            )}
          </div>
          <p className="da-tabular mt-1.5 mb-0 flex items-center gap-2 text-[14px] text-da-ink-2">
            <span>
              {isLoading ? (
                '正在整理知识库文档…'
              ) : missingTag ? (
                '未找到对应标签'
              ) : (
                <RollingNumber value={displayedDocs.length} prefix="共 " suffix=" 篇文档" />
              )}
            </span>
            {isUpdatingList && <Spinner label="正在更新文档列表" />}
          </p>
        </div>

        <Button
          aria-label={creating ? '正在创建…' : undefined}
          variant="primary"
          size="lg"
          disabled={creating}
          aria-busy={creating}
          onClick={onCreate}
        >
          <Plus size={16} aria-hidden="true" />
          新建页面
        </Button>
      </div>

      <div className="mt-5 flex flex-wrap items-center gap-2.5 sm:mt-6">
        <div className="relative min-w-0 flex-1 sm:min-w-[200px]">
          <Search
            size={15}
            aria-hidden="true"
            className="pointer-events-none absolute top-1/2 left-3.5 -translate-y-1/2 text-da-ink-2"
          />
          <Input
            type="search"
            aria-label="筛选文档"
            placeholder="按标题或路径筛选…"
            value={keyword}
            onChange={event => setKeyword(event.currentTarget.value)}
            className="pl-9"
          />
        </div>

        <Segmented
          size="sm"
          aria-label="排序方式"
          value={sortBy}
          options={[
            { value: 'updated', label: '最近更新' },
            { value: 'title', label: '按标题' },
          ]}
          onValueChange={setSortBy}
        />

        <LayoutGroup id={viewGroupId}>
          <div
            className="hidden items-center rounded-full bg-da-well p-0.5 sm:inline-flex"
            role="group"
            aria-label="视图模式"
          >
            {(
              [
                ['list', '列表视图', List],
                ['grid', '卡片视图', LayoutGrid],
              ] as const
            ).map(([mode, label, Icon]) => {
              const selected = viewMode === mode;
              return (
                <button
                  key={mode}
                  type="button"
                  aria-label={label}
                  aria-pressed={selected}
                  onClick={() => changeViewMode(mode)}
                  className={cn(
                    buttonVariants({ variant: 'ghost', size: 'sm' }),
                    'relative size-7 rounded-full border-0 bg-transparent p-0 text-da-ink-2 hover:bg-transparent hover:text-da-ink pointer-coarse:min-h-11 pointer-coarse:min-w-11',
                    selected && 'text-da-ink',
                  )}
                >
                  {selected && (
                    <motion.span
                      aria-hidden="true"
                      layoutId={`all-docs-view-pill-${viewGroupId}`}
                      transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
                      className="pointer-events-none absolute inset-0 z-0 rounded-full bg-(--da-segment-thumb) shadow-da-segment"
                    />
                  )}
                  <span className="relative z-1 inline-flex items-center justify-center">
                    <Icon size={15} aria-hidden="true" />
                  </span>
                </button>
              );
            })}
          </div>
        </LayoutGroup>
      </div>

      {workspaceTags.length > 0 && (
        <LayoutGroup id={tagGroupId}>
          <div
            className="mt-4 flex flex-nowrap items-center gap-2 overflow-x-auto pb-0.5 [-ms-overflow-style:none] [scrollbar-width:none] [&::-webkit-scrollbar]:hidden sm:flex-wrap sm:overflow-visible sm:pb-0"
            role="group"
            aria-label="按标签筛选"
          >
            <button
              type="button"
              aria-pressed={!normalizedActiveTag}
              onClick={() => onTagChange(undefined)}
              className={cn(
                'relative h-7 shrink-0 cursor-pointer rounded-full border-0 px-3 text-[13px] transition-colors duration-(--da-dur-fast)',
                !normalizedActiveTag
                  ? 'bg-transparent font-semibold text-da-ink'
                  : 'bg-da-well font-medium text-da-ink-2 hover:text-da-ink',
              )}
            >
              {!normalizedActiveTag && (
                <motion.span
                  aria-hidden="true"
                  layoutId={`all-docs-tag-pill-${tagGroupId}`}
                  transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
                  className="pointer-events-none absolute inset-0 z-0 rounded-full bg-(--da-segment-thumb) shadow-da-segment"
                />
              )}
              <span className="relative z-1">全部</span>
            </button>
            {workspaceTags.map(tag => {
              const selected = normalizedActiveTag === tag.normalizedName;
              return (
                <button
                  key={tag.normalizedName}
                  type="button"
                  aria-pressed={selected}
                  onClick={() => onTagChange(selected ? undefined : tag.normalizedName)}
                  className={cn(
                    'relative inline-flex h-7 shrink-0 cursor-pointer items-center gap-1 rounded-full border-0 px-3 text-[13px] transition-colors duration-(--da-dur-fast)',
                    selected
                      ? 'bg-transparent font-semibold text-da-ink'
                      : 'bg-da-well font-medium text-da-ink-2 hover:text-da-ink',
                  )}
                >
                  {selected && (
                    <motion.span
                      aria-hidden="true"
                      layoutId={`all-docs-tag-pill-${tagGroupId}`}
                      transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
                      className="pointer-events-none absolute inset-0 z-0 rounded-full bg-(--da-segment-thumb) shadow-da-segment"
                    />
                  )}
                  <span className="relative z-1 inline-flex items-center gap-1">
                    <Hash size={11} aria-hidden="true" className="opacity-70" />
                    <span>{tag.name}</span>
                  </span>
                </button>
              );
            })}
          </div>
        </LayoutGroup>
      )}

      <AllDocsListContent
        displayedDocs={displayedDocs}
        viewMode={viewMode}
        isLoading={isLoading}
        isUpdatingList={isUpdatingList}
        activeError={activeError}
        missingTag={missingTag}
        activeTag={activeTag}
        normalizedActiveTag={normalizedActiveTag}
        keyword={keyword}
        creating={creating}
        isTruncated={isTruncated}
        now={now}
        onRetry={() => {
          retryTree();
          if (normalizedActiveTag) {
            if (tagFilter.error) void tagFilter.retry();
            if (matchedTag?.id) void tagDocsQuery.refetch();
          } else {
            void recentDocsQuery.refetch();
          }
        }}
        onClearFilters={() => {
          setKeyword('');
          onTagChange(undefined);
        }}
        onCreate={onCreate}
        onOpenDocument={onOpenDocument}
        onPrefetchDocument={onPrefetchDocument}
        openPeek={openPeek}
      />
    </div>
  );
}

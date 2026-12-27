import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { GlassPanel } from '@dontsapp/ui/kit/glass-panel';
import { ListPanel } from '@dontsapp/ui/kit/list-row';
import { DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { Skeleton } from '@dontsapp/ui/kit/skeleton';
import { ChevronRight, Eye, FileText, Plus } from 'lucide-react';
import { AnimatePresence, LayoutGroup, motion, useIsPresent } from 'motion/react';
import { type ReactNode, useId } from 'react';
import { formatRelativeDocumentDate } from '../documents/document-contract';

export interface AllDocsRowItem {
  id: string;
  title: string;
  rawTitle: string;
  path: string;
  updatedAt?: string | undefined;
  revision?: number | undefined;
}

function AllDocsItemMotion({ docId, className, children }: { docId: string; className: string; children: ReactNode }) {
  const isPresent = useIsPresent();
  const reduced = usePrefersReducedMotion();
  return (
    <motion.li
      layout={reduced ? false : 'position'}
      layoutId={`all-docs-item-${docId}`}
      initial={false}
      animate={{ opacity: 1, scale: 1 }}
      exit={
        reduced
          ? { opacity: 0, transition: { duration: 0 } }
          : { opacity: 0, scale: 0.98, transition: { duration: DA_DURATIONS.fast, ease: 'easeOut' } }
      }
      transition={reduced ? { duration: 0 } : { layout: DA_SPRINGS.fluid }}
      aria-hidden={!isPresent || undefined}
      inert={!isPresent}
      className={className}
    >
      {children}
    </motion.li>
  );
}

export function AllDocsListContent({
  displayedDocs,
  viewMode,
  isLoading,
  isUpdatingList,
  activeError,
  missingTag,
  activeTag,
  normalizedActiveTag,
  keyword,
  creating,
  isTruncated,
  now,
  onRetry,
  onClearFilters,
  onCreate,
  onOpenDocument,
  onPrefetchDocument,
  openPeek,
}: {
  displayedDocs: readonly AllDocsRowItem[];
  viewMode: 'list' | 'grid';
  isLoading: boolean;
  isUpdatingList: boolean;
  activeError: unknown;
  missingTag: boolean;
  activeTag?: string | undefined;
  normalizedActiveTag?: string | undefined;
  keyword: string;
  creating: boolean;
  isTruncated: boolean;
  now: Date;
  onRetry: () => void;
  onClearFilters: () => void;
  onCreate: () => void;
  onOpenDocument: (documentId: string) => void | Promise<void>;
  onPrefetchDocument?: ((documentId: string) => void) | undefined;
  openPeek?: ((documentId: string) => void) | undefined;
}) {
  const listGroupId = useId();
  return (
    <LayoutGroup id={listGroupId}>
      <section className="mt-6" aria-label="文档列表">
        {isLoading ? (
          <ListPanel role="status" aria-label="正在加载文档" aria-busy="true">
            {[0, 1, 2, 3].map(row => (
              <div
                key={row}
                className="relative flex min-h-[62px] items-center gap-3 px-[18px] py-2.5 after:pointer-events-none after:absolute after:right-0 after:bottom-0 after:left-[60px] after:h-[0.5px] after:bg-da-hairline after:content-[''] last:after:hidden"
              >
                <Skeleton className="size-5 shrink-0 rounded-full bg-da-well" />
                <div className="min-w-0 flex-1 space-y-2">
                  <Skeleton className={cn('h-3.5 rounded-full', row % 2 === 0 ? 'w-2/5' : 'w-1/3')} />
                  <Skeleton className="h-2.5 w-1/4 rounded-full bg-da-well" />
                </div>
                <Skeleton className="h-3 w-14 shrink-0 rounded-full bg-da-well" />
              </div>
            ))}
          </ListPanel>
        ) : activeError ? (
          <GlassPanel role="alert" radius="panel" className="p-6 text-center">
            <p className="mt-0 mb-3 text-[14px] text-da-danger">暂时无法加载文档列表。</p>
            <Button type="button" variant="secondary" onClick={onRetry}>
              重试加载
            </Button>
          </GlassPanel>
        ) : displayedDocs.length === 0 ? (
          <GlassPanel radius="panel" className="px-6 py-10 text-center">
            <p className="mt-0 mb-4 text-[14px] text-da-ink-2">
              {missingTag
                ? `未找到标签“${activeTag}”，可能已被删除或暂未关联任何文档。`
                : keyword.trim() || normalizedActiveTag
                  ? '没有符合当前筛选条件的文档。'
                  : '工作区还没有文档。'}
            </p>
            <div className="flex flex-wrap justify-center gap-2">
              {(keyword.trim() || normalizedActiveTag) && (
                <Button type="button" variant="secondary" onClick={onClearFilters}>
                  清除筛选
                </Button>
              )}
              <Button variant="primary" type="button" disabled={creating} onClick={onCreate}>
                <Plus size={14} aria-hidden="true" />
                新建页面
              </Button>
            </div>
          </GlassPanel>
        ) : viewMode === 'list' ? (
          <ListPanel className={cn('transition-opacity duration-(--da-dur-overlay)', isUpdatingList && 'opacity-65')}>
            <ul className="m-0 list-none p-0">
              <AnimatePresence mode="popLayout" initial={false}>
                {displayedDocs.map(doc => (
                  <AllDocsItemMotion
                    key={doc.id}
                    docId={doc.id}
                    className="group relative flex min-h-[62px] items-center gap-2 px-3 py-1.5 transition-colors duration-(--da-dur-fast) hover:bg-da-hover after:pointer-events-none after:absolute after:right-0 after:bottom-0 after:left-[60px] after:h-[0.5px] after:bg-da-hairline after:content-[''] last:after:hidden"
                  >
                    <button
                      type="button"
                      onMouseEnter={() => onPrefetchDocument?.(doc.id)}
                      onPointerDown={() => onPrefetchDocument?.(doc.id)}
                      onFocus={() => onPrefetchDocument?.(doc.id)}
                      onClick={() => void onOpenDocument(doc.id)}
                      className="flex min-h-11 min-w-0 flex-1 cursor-pointer items-center gap-3 rounded-da-ribbon border-0 bg-transparent px-1.5 py-1 text-left text-da-ink focus-visible:outline-da-accent"
                    >
                      <span
                        aria-hidden="true"
                        className="flex w-[30px] shrink-0 items-center justify-center text-da-ink-2"
                      >
                        <FileText size={18} aria-hidden="true" />
                      </span>
                      <span className="min-w-0 flex-1">
                        <span className="block truncate text-[15px] font-normal text-da-ink sm:text-[16px]">
                          {doc.title}
                        </span>
                        <span className="mt-0.5 block truncate text-[13px] text-da-ink-2">{doc.path}</span>
                      </span>
                      <time
                        dateTime={doc.updatedAt}
                        className="da-tabular hidden shrink-0 text-[13px] text-da-ink-2 sm:inline"
                      >
                        {formatRelativeDocumentDate(doc.updatedAt, now)}
                      </time>
                      <ChevronRight
                        size={14}
                        strokeWidth={2.25}
                        aria-hidden="true"
                        className="hidden shrink-0 text-da-ink-3 sm:inline"
                      />
                    </button>
                    {openPeek && (
                      <Button
                        variant="ghost"
                        size="sm"
                        type="button"
                        aria-label={`预览：${doc.title}`}
                        onClick={() => openPeek(doc.id)}
                        className="hidden shrink-0 text-da-ink-2 opacity-80 hover:text-da-ink hover:opacity-100 sm:inline-flex"
                      >
                        <Eye size={14} aria-hidden="true" />
                        预览
                      </Button>
                    )}
                  </AllDocsItemMotion>
                ))}
              </AnimatePresence>
            </ul>
          </ListPanel>
        ) : (
          <ul
            data-view-mode="grid"
            className={cn(
              'm-0 grid list-none grid-cols-1 gap-3.5 p-0 transition-opacity duration-(--da-dur-overlay) sm:grid-cols-2 lg:grid-cols-3',
              isUpdatingList && 'opacity-65',
            )}
          >
            <AnimatePresence mode="popLayout" initial={false}>
              {displayedDocs.map(doc => (
                <AllDocsItemMotion
                  key={doc.id}
                  docId={doc.id}
                  className="da-glass-panel group flex flex-col justify-between rounded-da-tile p-[18px] transition-colors duration-(--da-dur-fast) hover:bg-da-surface/85"
                >
                  <button
                    type="button"
                    onMouseEnter={() => onPrefetchDocument?.(doc.id)}
                    onPointerDown={() => onPrefetchDocument?.(doc.id)}
                    onFocus={() => onPrefetchDocument?.(doc.id)}
                    onClick={() => void onOpenDocument(doc.id)}
                    className="flex min-w-0 flex-1 cursor-pointer flex-col items-start gap-2 border-0 bg-transparent p-0 text-left text-da-ink focus-visible:outline-da-accent"
                  >
                    <div className="flex w-full items-center gap-2.5">
                      <FileText size={18} aria-hidden="true" className="shrink-0 text-da-ink-2" />
                      <span className="min-w-0 flex-1 truncate text-[15px] font-semibold text-da-ink">{doc.title}</span>
                    </div>
                    <span className="line-clamp-1 text-[13px] text-da-ink-2">{doc.path}</span>
                  </button>
                  <div className="mt-4 flex items-center justify-between gap-2 border-t-[0.5px] border-da-hairline pt-2.5 text-[12px] text-da-ink-2">
                    <time dateTime={doc.updatedAt} className="da-tabular">
                      {formatRelativeDocumentDate(doc.updatedAt, now)}
                    </time>
                    {openPeek && (
                      <Button
                        variant="ghost"
                        size="sm"
                        type="button"
                        aria-label={`预览：${doc.title}`}
                        onClick={() => openPeek(doc.id)}
                        className="hidden h-7 px-2.5 text-xs text-da-ink-2 hover:text-da-ink sm:inline-flex"
                      >
                        <Eye size={13} aria-hidden="true" />
                        预览
                      </Button>
                    )}
                  </div>
                </AllDocsItemMotion>
              ))}
            </AnimatePresence>
          </ul>
        )}
        {!isLoading && !activeError && displayedDocs.length > 0 && isTruncated && (
          <p role="status" className="mt-3 mb-0 text-center text-[12px] text-da-ink-2">
            当前最多展示最近 100 篇文档；可输入关键词缩小筛选范围。
          </p>
        )}
      </section>
    </LayoutGroup>
  );
}

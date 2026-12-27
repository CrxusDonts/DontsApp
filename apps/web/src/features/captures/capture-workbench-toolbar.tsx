import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button } from '@dontsapp/ui/kit/button';
import { SearchInput } from '@dontsapp/ui/kit/search-input';
import { Segmented } from '@dontsapp/ui/kit/segmented';
import { Shuffle, X } from 'lucide-react';
import type { CaptureFilters, CaptureKind, CaptureView } from './capture-api';
import { type CaptureFilterState, captureKindNames, captureViewNames } from './listing/capture-filter-model';

const ALL_VIEWS: CaptureView[] = ['all', 'pinned', 'random', 'archived', 'trashed'];
const ALL_KINDS: CaptureKind[] = ['note', 'link', 'quote', 'image'];

export function CaptureWorkbenchToolbar({
  compactFilters,
  filterState,
  filters,
  layout,
  searchInput,
  onSearchInput,
  onSearchChange,
  onClearSearch,
  onLayoutChange,
  onShuffleRandom,
  onApplyFilters,
}: {
  compactFilters: boolean;
  filterState: CaptureFilterState;
  filters: CaptureFilters;
  layout: 'masonry' | 'list';
  searchInput: string;
  onSearchInput: (value: string) => void;
  onSearchChange: (value: string) => void;
  onClearSearch: () => void;
  onLayoutChange: (value: string) => void;
  onShuffleRandom: () => void;
  onApplyFilters: (next: CaptureFilters) => void;
}) {
  const mobileQuickViews: ReadonlyArray<{ view: CaptureView; label: string }> = [
    { view: 'all', label: '全部' },
    { view: 'pinned', label: '星标' },
    { view: 'random', label: '随便看看' },
    { view: 'archived', label: '归档' },
    ...(filterState.view === 'trashed' ? [{ view: 'trashed' as const, label: '回收站' }] : []),
  ];

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2.5">
        <SearchInput
          aria-label="搜索收藏"
          clearLabel="清空搜索"
          placeholder="搜索标题、正文或标签…"
          className="h-10 flex-1 [&_input]:max-md:text-base"
          value={searchInput}
          onValueChange={onSearchInput}
          onQueryChange={onSearchChange}
          onClear={onClearSearch}
          onKeyDown={event => {
            if (event.key === 'Escape' && !isImeComposing(event) && searchInput) {
              event.stopPropagation();
              onClearSearch();
            }
          }}
        />

        <div className="flex shrink-0 flex-wrap items-center gap-2">
          {filterState.view === 'random' && (
            <Button size="sm" variant="secondary" onClick={onShuffleRandom}>
              <Shuffle size={13} aria-hidden />
              换一批
            </Button>
          )}

          <div className="hidden sm:inline-flex">
            <Segmented
              aria-label="布局视图"
              size="sm"
              value={layout}
              onValueChange={onLayoutChange}
              options={[
                { value: 'masonry', label: '瀑布流' },
                { value: 'list', label: '时间流' },
              ]}
            />
          </div>
        </div>
      </div>

      {!compactFilters && (
        <Segmented<CaptureView>
          aria-label="收集箱视图筛选"
          value={filterState.view}
          onValueChange={view => onApplyFilters({ view, ...(filters.q ? { q: filters.q } : {}) })}
          options={mobileQuickViews.map(({ view, label }) => ({ value: view, label }))}
          className="w-full min-w-0 overflow-x-auto md:hidden [scrollbar-width:none] [&::-webkit-scrollbar]:hidden [&_button]:flex-auto [&_button]:px-2"
        />
      )}

      {compactFilters && (
        <div className="flex flex-wrap items-center gap-1.5">
          {ALL_VIEWS.map(view => (
            <Button
              key={view}
              size="sm"
              variant="ghost"
              className={
                filterState.view === view
                  ? 'h-7 rounded-da-ribbon border-0 bg-(--da-segment-thumb) px-3 font-semibold text-da-ink shadow-da-segment hover:bg-(--da-segment-thumb)'
                  : 'h-7 rounded-da-ribbon px-3 text-da-ink-2 hover:bg-da-well hover:text-da-ink'
              }
              onClick={() => onApplyFilters({ view, ...(filters.q ? { q: filters.q } : {}) })}
            >
              {captureViewNames[view]}
            </Button>
          ))}
          <span className="mx-1 h-4 w-[0.5px] bg-da-hairline" aria-hidden />
          {ALL_KINDS.map(kind => (
            <Button
              key={kind}
              size="sm"
              variant="ghost"
              className={
                filterState.kind === kind
                  ? 'h-7 rounded-da-ribbon border-0 bg-da-accent-soft px-3 font-semibold text-da-accent-fg hover:bg-da-accent-soft'
                  : 'h-7 rounded-da-ribbon px-3 text-da-ink-2 hover:bg-da-well hover:text-da-ink'
              }
              onClick={() => {
                const next = { ...filters };
                if (filters.kind === kind) delete next.kind;
                else next.kind = kind;
                onApplyFilters(next);
              }}
            >
              {captureKindNames[kind]}
            </Button>
          ))}
        </div>
      )}

      {(filters.kind || filters.tag) && (
        <div className="flex flex-wrap items-center gap-2 text-xs text-da-ink-2">
          <span>当前筛选：</span>
          {filters.kind && (
            <button
              type="button"
              onClick={() => {
                const next = { ...filters };
                delete next.kind;
                onApplyFilters(next);
              }}
              className="inline-flex h-7 cursor-pointer appearance-none items-center gap-1 rounded-da-ribbon border-0 bg-da-accent-soft px-3 text-[12px] font-medium text-da-accent-fg transition-colors hover:bg-da-accent-soft/80"
            >
              <span>类型：{captureKindNames[filters.kind]}</span>
              <X size={11} aria-hidden />
            </button>
          )}
          {filters.tag && (
            <button
              type="button"
              onClick={() => {
                const next = { ...filters };
                delete next.tag;
                onApplyFilters(next);
              }}
              className="inline-flex h-7 cursor-pointer appearance-none items-center gap-1 rounded-da-ribbon border-0 bg-da-accent-soft px-3 text-[12px] font-medium text-da-accent-fg transition-colors hover:bg-da-accent-soft/80"
            >
              <span>#{filters.tag}</span>
              <X size={11} aria-hidden />
            </button>
          )}
        </div>
      )}
    </div>
  );
}

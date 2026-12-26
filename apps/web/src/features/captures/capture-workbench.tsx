import { useMediaQuery } from '@dontsapp/ui/kit/motion';
import { Button } from '@dontsapp/ui/kit/button';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  type DialogOrigin,
  measureDialogOrigin,
} from '@dontsapp/ui/kit/dialog';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useRouter } from '@tanstack/react-router';
import { Plus } from 'lucide-react';
import { useCallback, useContext, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { queryKeys } from '../../app/query-keys';
import { InlineNotice } from '../../ui/inline-notice';
import { InlineSidePanel } from '../../ui/inline-side-panel';
import { ContextAgentSidebar } from '../personal-agent/agent-panel';
import {
  type CaptureApi,
  type CaptureCard,
  type CaptureDetail,
  type CaptureFilters,
  useCaptureApi,
} from './capture-api';
import { CaptureWorkbenchToolbar } from './capture-workbench-toolbar';
import { CaptureComposerHost } from './composing/capture-compose-surface';
import type { CaptureComposerProps } from './composing/capture-composer';
import { CaptureDetailDialog } from './detail/capture-detail-dialog';
import { CaptureSplitPane } from './detail/capture-split-pane';
import {
  CaptureFilterNavigationContext,
  type CaptureFilterState,
  captureFiltersFromState,
  captureViewNames,
  filtersFromSearch,
  searchFromFilters,
} from './listing/capture-filter-model';
import { findCaptureCard, focusCaptureCard } from './listing/capture-card';
import { CaptureInbox } from './listing/capture-inbox';
import { useCaptureWorkbenchActions } from './use-capture-workbench-actions';
import { CaptureUndoNotice } from './workflow/capture-undo';

type CaptureLayoutMode = 'masonry' | 'list';
const LAYOUT_STORAGE_KEY = 'dontsapp:capture-layout';

function readInitialLayout(): CaptureLayoutMode {
  try {
    const raw = window.localStorage?.getItem(LAYOUT_STORAGE_KEY);
    return raw === 'list' ? 'list' : 'masonry';
  } catch {
    return 'masonry';
  }
}

function useWideSplitBreakpoint(): boolean {
  return useMediaQuery('(min-width: 1024px)', true);
}

/** 列表列数变化可能将卡片移到新父节点，按 id 定位焦点与共享转场几何源。 */
function useCaptureMotion(activeId: string | null, split: boolean) {
  const root = useRef<HTMLDivElement>(null);
  // Start a fresh dialog only on entry from the wall. In-reader turns keep
  // the same surface. An exiting Radix layer can still receive the next tap.
  const [readerSession, setReaderSession] = useState(0);
  const [origin, setOrigin] = useState<DialogOrigin>();
  const pendingFocus = useRef<string | null>(null);
  const openedHere = useRef(false);
  const prepare = useCallback((id: string, inline: boolean) => {
    if (!inline) setReaderSession(previous => previous + 1);
    pendingFocus.current = null;
    openedHere.current = true;
    setOrigin(inline ? undefined : measureDialogOrigin(findCaptureCard(root.current, id), 'top'));
  }, []);

  const leave = useCallback(
    (id: string, inline: boolean) => {
      if (!openedHere.current) return;
      pendingFocus.current = id;
      if (origin && !inline) setOrigin(measureDialogOrigin(findCaptureCard(root.current, id), 'top'));
      openedHere.current = false;
    },
    [origin],
  );

  const restore = useCallback(() => {
    const id = pendingFocus.current;
    pendingFocus.current = null;
    if (id) setOrigin(undefined);
    const host = root.current;
    if (!id || !host?.isConnected || host.closest('[inert]')) return;
    const focused = document.activeElement;
    if (
      focused === host ||
      focused === document.body ||
      (host.contains(focused) && focused?.closest('[data-capture-open], [inert]'))
    ) {
      focusCaptureCard(host, id);
    }
  }, []);

  const [splitId, setSplitId] = useState(split ? activeId : null);
  if (split && activeId !== splitId) setSplitId(activeId);
  const splitRef = useRef(split);
  splitRef.current = split;
  const clearSplit = useCallback(() => {
    if (!splitRef.current) setSplitId(null);
  }, []);

  const wasSplit = useRef(split);
  useLayoutEffect(() => {
    const closingSplit = wasSplit.current && !activeId;
    wasSplit.current = split;
    if (!activeId) openedHere.current = false;
    if (split || (!activeId && !pendingFocus.current)) setOrigin(undefined);
    if (closingSplit) {
      const frame = requestAnimationFrame(restore);
      return () => cancelAnimationFrame(frame);
    }
  }, [activeId, split, restore]);

  return { root, prepare, leave, restore, origin, readerSession, splitId, clearSplit };
}

export function CaptureWorkbench({
  filters: rawFilters,
  onFiltersChange,
  api: overrideApi,
  initialId,
  inlineNavigation = false,
  compactFilters = false,
  pendingText,
  composeRequestSeq,
  onComposeHandled,
  onPromotedDocument,
}: {
  filters: CaptureFilters;
  onFiltersChange: (value: CaptureFilters) => void;
  api?: CaptureApi | undefined;
  initialId?: string | undefined;
  inlineNavigation?: boolean | undefined;
  compactFilters?: boolean | undefined;
  pendingText?: CaptureComposerProps['pendingText'];
  composeRequestSeq?: number | undefined;
  onComposeHandled?: (() => void) | undefined;
  onPromotedDocument?: ((documentId: string) => void) | undefined;
}) {
  const api = useCaptureApi(overrideApi);
  const client = useQueryClient();
  const router = useRouter({ warn: false });
  const filterController = useContext(CaptureFilterNavigationContext);
  const desktop = useMediaQuery('(min-width: 768px)', true);
  const wideSplit = useWideSplitBreakpoint();

  const filterState = useMemo(
    () => filtersFromSearch({ view: rawFilters.view, kind: rawFilters.kind, tag: rawFilters.tag, q: rawFilters.q }),
    [rawFilters.view, rawFilters.kind, rawFilters.tag, rawFilters.q],
  );
  const filters = useMemo(() => captureFiltersFromState(filterState), [filterState]);
  const filtersRef = useRef(filters);
  filtersRef.current = filters;
  const filterStateRef = useRef(filterState);
  filterStateRef.current = filterState;

  const [layout, setLayout] = useState<CaptureLayoutMode>(readInitialLayout);
  const [randomNonce, setRandomNonce] = useState(0);
  const [items, setItems] = useState<CaptureCard[]>([]);
  const [activeId, setActiveId] = useState<string | null>(initialId ?? null);
  const activeIdRef = useRef(activeId);
  activeIdRef.current = activeId;
  const [dialogExpanded, setDialogExpanded] = useState(false);
  const showInlineSplitHost = wideSplit && !compactFilters;
  const inline = showInlineSplitHost && !dialogExpanded;
  const useInlineSplitPane = Boolean(activeId && inline);
  const useDialogDetail = Boolean(activeId && !inline);
  const { root, prepare, leave, restore, origin, readerSession, splitId, clearSplit } = useCaptureMotion(
    activeId,
    useInlineSplitPane,
  );
  useEffect(() => {
    if (!showInlineSplitHost && splitId) clearSplit();
  }, [showInlineSplitHost, splitId, clearSplit]);
  const [agentCapture, setAgentCapture] = useState<{ id: string; title: string; revision: number } | null>(null);
  const promotedNavigationRef = useRef(false);
  const actionErrorResetRef = useRef<(error: string | null) => void>(() => {});

  const [searchInput, setSearchInput] = useState(filters.q ?? '');
  const [committedSearch, setCommittedSearch] = useState(filters.q ?? '');
  const searchTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(searchTimer.current), []);

  useEffect(() => {
    setSearchInput(filters.q ?? '');
    setCommittedSearch(filters.q ?? '');
  }, [filters.q]);

  const previousInitialId = useRef(initialId);
  useEffect(() => {
    if (previousInitialId.current !== initialId) {
      previousInitialId.current = initialId;
      setActiveId(initialId ?? null);
      setDialogExpanded(false);
    }
  }, [initialId]);

  const tagsQuery = useQuery({
    queryKey: queryKeys.captures.tags,
    queryFn: ({ signal }) => api.listTags(signal),
    staleTime: 15_000,
    refetchOnWindowFocus: false,
  });
  const existingTags = useMemo(() => (tagsQuery.data ?? []).map(item => item.name), [tagsQuery.data]);

  const applyFilters = useCallback(
    (next: CaptureFilters) => {
      actionErrorResetRef.current(null);
      onFiltersChange(next);
    },
    [onFiltersChange],
  );

  useEffect(() => {
    return filterController?.register(async (nextState: CaptureFilterState) => {
      setActiveId(null);
      setDialogExpanded(false);
      setAgentCapture(null);
      applyFilters(captureFiltersFromState(nextState));
    });
  }, [filterController, applyFilters]);

  function handleLayoutChange(next: string) {
    const mode: CaptureLayoutMode = next === 'list' ? 'list' : 'masonry';
    setLayout(mode);
    try {
      window.localStorage?.setItem(LAYOUT_STORAGE_KEY, mode);
    } catch {
      /* 忽略存储受限环境 */
    }
  }

  function handleSearchChange(value: string, composing: boolean) {
    setSearchInput(value);
    if (composing) return;
    const trimmed = value.trim();
    setCommittedSearch(trimmed);
    clearTimeout(searchTimer.current);
    searchTimer.current = setTimeout(() => {
      const nextFilters: CaptureFilters = { ...filtersRef.current };
      if (trimmed) nextFilters.q = trimmed;
      else delete nextFilters.q;
      applyFilters(nextFilters);
    }, 220);
  }

  function clearSearch() {
    clearTimeout(searchTimer.current);
    setSearchInput('');
    setCommittedSearch('');
    const nextFilters: CaptureFilters = { ...filtersRef.current };
    delete nextFilters.q;
    applyFilters(nextFilters);
  }

  const closeDetail = useCallback(() => {
    const hadActive = activeIdRef.current;
    if (hadActive) leave(hadActive, inline);
    setActiveId(null);
    setDialogExpanded(false);
    setAgentCapture(null);
    if (!hadActive) return;
    if (promotedNavigationRef.current) {
      promotedNavigationRef.current = false;
      return;
    }
    if (initialId && router && !inlineNavigation) {
      void router.navigate({
        to: '/captures',
        search: searchFromFilters(filterStateRef.current),
        resetScroll: false,
      });
    }
  }, [initialId, inlineNavigation, router, leave, inline]);

  const selectDetail = useCallback(
    (id: string) => {
      setActiveId(id);
      setAgentCapture(prev => (prev && prev.id !== id ? null : prev));
      if (initialId && router && !inlineNavigation) {
        void router.navigate({
          to: '/captures/$captureId',
          params: { captureId: id },
          search: searchFromFilters(filterStateRef.current),
          replace: true,
          resetScroll: false,
        });
      }
    },
    [initialId, inlineNavigation, router],
  );

  const handleOpenCard = useCallback(
    (card: CaptureCard) => {
      prepare(card.id, inline);
      selectDetail(card.id);
    },
    [selectDetail, prepare, inline],
  );
  const [internalComposeSeq, setInternalComposeSeq] = useState(0);
  const handleCollect = useCallback(() => {
    setInternalComposeSeq(seq => seq + 1);
  }, []);

  const {
    actionBusy,
    actionError,
    setActionError,
    deleteCandidate,
    setDeleteCandidate,
    cardActions,
    handleTrash,
    confirmDeletePermanently,
  } = useCaptureWorkbenchActions({
    api,
    client,
    activeIdRef,
    filtersRef,
    applyFilters,
    closeDetail,
  });
  actionErrorResetRef.current = setActionError;

  const effectiveLayout: CaptureLayoutMode = !desktop && !compactFilters ? 'list' : layout;

  const agentPanel = agentCapture ? (
    <ContextAgentSidebar
      embedded
      capture={agentCapture}
      onOpenFullPage={href => {
        setAgentCapture(null);
        setActiveId(null);
        setDialogExpanded(false);
        void router?.navigate({ href });
      }}
      onClose={() => setAgentCapture(null)}
    />
  ) : null;

  const handleToggleAgent = (detail: CaptureDetail) =>
    setAgentCapture(prev =>
      prev?.id === detail.id
        ? null
        : {
            id: detail.id,
            title: detail.displayTitle,
            revision: detail.revision,
          },
    );

  const handlePromoted = (documentId: string) => {
    promotedNavigationRef.current = true;
    setActiveId(null);
    setDialogExpanded(false);
    setAgentCapture(null);
    if (onPromotedDocument) {
      onPromotedDocument(documentId);
    } else {
      void router?.navigate({ to: '/documents/$documentId', params: { documentId } });
    }
  };

  return (
    <div
      ref={root}
      tabIndex={-1}
      data-capture-workbench
      data-split-open={useInlineSplitPane ? 'true' : 'false'}
      className="inbox-workspace flex min-h-0 w-full flex-1 overflow-hidden bg-transparent text-da-ink"
    >
      {/* 主内容流：保持稳定最大宽度上限，避免展开右侧 440px 精读栏时因 max-width 瞬时放开触发瀑布流 3→4→3 列抖动 */}
      <div className="min-w-0 flex-1 overflow-y-auto px-4 pt-3 pb-[calc(96px+max(env(safe-area-inset-bottom,0px),var(--mobile-safe-bottom,0px)))] sm:px-7 sm:pt-5 md:pb-14">
        <div className={`mx-auto flex w-full flex-col gap-4 ${layout === 'list' ? 'max-w-[760px]' : 'max-w-[1080px]'}`}>
          {!compactFilters && (
            <header className="flex flex-wrap items-center justify-between gap-2 px-0.5 pt-0.5">
              <div className="flex min-w-0 items-baseline gap-2.5">
                <h1 className="m-0 font-da-ui text-[34px] leading-[1.14] font-bold tracking-[-0.025em] text-da-ink md:text-[28px]">
                  {filterState.view === 'all' ? '收集箱' : captureViewNames[filterState.view]}
                </h1>
                <span className="da-tabular shrink-0 text-[13px] text-da-ink-2">
                  {items.length > 0 ? `${items.length} 条` : '想法、链接与摘录'}
                </span>
              </div>
              {filterState.view !== 'trashed' && (
                <Button
                  type="button"
                  variant="primary"
                  size="sm"
                  aria-label="随手记"
                  onClick={event => {
                    event.currentTarget.focus({ preventScroll: true });
                    handleCollect();
                  }}
                  className="h-9 shrink-0 rounded-full px-3.5 text-[13px] font-medium md:hidden"
                >
                  <Plus size={15} strokeWidth={2.2} aria-hidden="true" />
                  <span>随手记</span>
                </Button>
              )}
            </header>
          )}

          {/* 顶部单行轻捕捉框（移动端收敛到顶部标题右侧安全槽位，回收站视图仅保留弹窗宿主） */}
          <CaptureComposerHost
            quick={filterState.view !== 'trashed' && (compactFilters || desktop)}
            pendingText={pendingText}
            composeSignal={(composeRequestSeq ?? 0) + internalComposeSeq}
            onComposeHandled={onComposeHandled}
          />

          <CaptureWorkbenchToolbar
            compactFilters={compactFilters}
            filterState={filterState}
            filters={filters}
            layout={layout}
            searchInput={searchInput}
            onSearchChange={handleSearchChange}
            onClearSearch={clearSearch}
            onLayoutChange={handleLayoutChange}
            onShuffleRandom={() => setRandomNonce(n => n + 1)}
            onApplyFilters={applyFilters}
          />

          {actionError && <InlineNotice tone="error">{actionError}</InlineNotice>}

          {/* 卡片墙 / 时间流 */}
          <CaptureInbox
            api={api}
            filters={filters}
            layout={effectiveLayout}
            activeId={activeId ?? undefined}
            randomNonce={randomNonce}
            waitingForSearch={committedSearch !== (filters.q ?? '')}
            actions={cardActions}
            onOpen={handleOpenCard}
            onFiltersChange={applyFilters}
            onItemsChange={setItems}
            onCollect={handleCollect}
          />
        </div>
      </div>

      {/* 桌面端 440px 动态分栏精读与整理面板 */}
      {showInlineSplitHost && (
        <InlineSidePanel
          open={useInlineSplitPane}
          keepMounted={!!splitId}
          width={440}
          onExitComplete={clearSplit}
          className={useInlineSplitPane ? 'my-3 mr-3 ml-1 rounded-da-panel' : 'my-3 mr-3 -ml-3'}
        >
          {splitId && (
            <CaptureSplitPane
              api={api}
              captureId={splitId}
              paused={!useInlineSplitPane}
              items={items}
              existingTags={existingTags}
              agentOpen={Boolean(agentCapture)}
              agentPanel={agentPanel}
              onClose={closeDetail}
              onSelectId={selectDetail}
              onExpandDialog={() => setDialogExpanded(true)}
              onToggleAgent={handleToggleAgent}
              onPromotedDocument={handlePromoted}
              onTrashed={detail => handleTrash(detail, { rethrow: true })}
            />
          )}
        </InlineSidePanel>
      )}

      {/* 5 秒撤销提示条 */}
      <CaptureUndoNotice api={api} />

      {/* 窄屏、紧凑嵌入式工作台或手动弹窗展开时使用双栏灯箱阅读详情 */}
      <CaptureDetailDialog
        key={readerSession}
        api={api}
        captureId={useDialogDetail ? activeId : null}
        origin={origin}
        restoreFocus={restore}
        items={items}
        existingTags={existingTags}
        agentOpen={Boolean(agentCapture)}
        agentPanel={agentPanel}
        onClose={closeDetail}
        onEscapeLayerClose={dialogExpanded && wideSplit && !compactFilters ? () => setDialogExpanded(false) : undefined}
        onSelectId={selectDetail}
        onToggleAgent={handleToggleAgent}
        onPromotedDocument={handlePromoted}
        onTrashed={detail => handleTrash(detail, { rethrow: true })}
      />

      {/* 回收站卡片永久删除二次确认 */}
      <Dialog
        open={Boolean(deleteCandidate)}
        onOpenChange={open => {
          if (!open && !actionBusy) setDeleteCandidate(null);
        }}
      >
        <DialogContent size="sm" className="rounded-da-hero-panel da-reading-sheet">
          <DialogHeader>
            <DialogTitle>永久删除这张卡片？</DialogTitle>
            <DialogDescription>永久删除后无法恢复，相关追记与快照内容也会一并清除。</DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <Button variant="ghost" disabled={actionBusy} onClick={() => setDeleteCandidate(null)}>
              取消
            </Button>
            <Button variant="danger" disabled={actionBusy} onClick={() => void confirmDeletePermanently()}>
              确认永久删除
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
}

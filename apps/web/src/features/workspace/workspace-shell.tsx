import { IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { QueryClientContext } from '@tanstack/react-query';
import { useRouter } from '@tanstack/react-router';
import { Sparkles } from 'lucide-react';
import { lazy, Suspense, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react';
import { useReadingFontPreference, useReadingWidthPreference } from '../../app/reading-preference';
import { useThemePreference } from '../../app/theme';
import { useAccountId } from '../auth/account-scope';
import { PeekDocumentContext } from '../documents/peek-document-context';
import { useDocumentApi } from '../documents/use-document';
import { EditorToolbarHost, type ToolbarBinding } from '../editor/toolbars/format-toolbar';
import { AppShell } from '../shell/app-shell';
import { MobileNav } from '../shell/mobile-nav';
import { PageActionSlotContext } from '../shell/page-action-slot';
import { useShellLayout } from '../shell/shell-layout-state';
import {
  DocumentAgentBridgeHost,
  type DocumentBridgeSnapshot,
  EMPTY_DOCUMENT_BRIDGE,
} from './document-agent-bridge-host';
import type { ContextTab } from './panels/context-panel';
import { useCreatePageFromAgentAnswer } from './use-agent-document-bridge';
import { useWorkspaceNavigation } from './use-workspace-navigation';
import {
  resolveShellArea,
  useAutoFocusNewDocumentTitle,
  useHtmlWorkspaceOpener,
  usePeekDocumentState,
  useWorkspaceRightPanelMount,
  useWorkspaceSearchState,
} from './use-workspace-shell-helpers';
import { useWorkspaceShellKeyboard } from './use-workspace-shell-keyboard';
import { WorkspaceAgentToggleContext } from './workspace-agent-toggle';
import type { WorkspaceShellProps } from './workspace-chrome-types';
import { WorkspaceOverlays } from './workspace-overlays';
import { WorkspaceRightPanel } from './workspace-right-panel';
import { WorkspaceSaveIndicator } from './workspace-save-indicator';
import {
  buildWorkspacePaletteCommands,
  WorkspaceDocumentCanvas,
  WorkspaceSidebarSlot,
} from './workspace-shell-regions';
import { WorkspaceTopBar } from './workspace-top-bar';

export type { WorkspaceShellProps } from './workspace-chrome-types';

const WorkspacePageAction = lazy(() =>
  import('./workspace-content-regions').then(m => ({ default: m.WorkspacePageAction })),
);

export function WorkspaceShell(props: WorkspaceShellProps) {
  const {
    editor,
    collectionTitle = '收集箱',
    contentLayout = 'document',
    settingsHref = '/settings',
    navigationDisabled = false,
    beforeWorkspaceNavigation,
    documentTitle = '未命名页面',
    documentRevision,
    saveStatus = 'saved',
    documentLoading = false,
    documentPreparing = false,
    api,
    currentDocumentId,
    onCreatePage,
    createPageBusy = false,
    documentContent,
    documentEditingDisabled = false,
  } = props;
  const [layout, dispatch] = useShellLayout();
  const queryClient = useContext(QueryClientContext);
  const htmlDocumentApi = useDocumentApi(api);
  const router = useRouter({ warn: false });
  const shellRef = useRef<HTMLDivElement>(null);
  const [theme, changeTheme] = useThemePreference();
  const [importOpen, setImportOpen] = useState(false);
  const [exportDocumentId, setExportDocumentId] = useState<string | null>(null);
  const [trashActionContainer, setTrashActionContainer] = useState<HTMLDivElement | null>(null);
  const [moreOpen, setMoreOpen] = useState(false);
  const [pageActionContainer, setPageActionContainer] = useState<HTMLDivElement | null>(null);
  const [topBarActionContainer, setTopBarActionContainer] = useState<HTMLDivElement | null>(null);
  const moreTrigger = useRef<HTMLButtonElement>(null);
  const moreFocusTransfer = useRef(false);
  const documentLayout = contentLayout === 'document';
  const activeArea = resolveShellArea(contentLayout, props.pendingArea);
  const agentPanelEnabled =
    contentLayout !== 'settings' &&
    contentLayout !== 'agent' &&
    contentLayout !== 'subscriptions' &&
    !navigationDisabled;
  const focusMode = documentLayout && Boolean(layout.focusMode);
  const contextOpen = documentLayout && !focusMode && layout.rightPanel === 'details';
  const agentOpen = agentPanelEnabled && !focusMode && layout.rightPanel === 'agent';
  const [topBarScrolled, setTopBarScrolled] = useState(false);
  const { peekTarget, peekController, closePeek } = usePeekDocumentState();
  const {
    searchInput,
    setSearchInput,
    searchMounted,
    searchOpen,
    setSearchOpen,
    openSearch,
    resetSearchSelection,
    markSearchSelection,
  } = useWorkspaceSearchState(props.searchQuery, navigationDisabled);
  const [localContextTab, setLocalContextTab] = useState<ContextTab>('Outline');
  const [toolbarBinding, setToolbarBinding] = useState<ToolbarBinding | null>(null);
  const accountId = useAccountId();
  const accountScope = accountId ?? props.workspaceId;
  const { detailsMounted, agentMounted, hasMountedRightPanel } = useWorkspaceRightPanelMount({
    accountScope,
    documentLayout,
    agentPanelEnabled,
    contextOpen,
    agentOpen,
  });
  const rightPanelOpen = contextOpen || agentOpen;
  const { htmlWorkspace, htmlOpenError, closeHtmlWorkspace, createHtml } = useHtmlWorkspaceOpener({
    router,
    queryClient,
    accountId,
    beforeWorkspaceNavigation,
  });
  const [readingWidth] = useReadingWidthPreference();
  const [readingFont] = useReadingFontPreference();
  const selectedContextTab = props.activeContextTab ?? localContextTab;
  const selectContextTab = (tab: ContextTab) => {
    setLocalContextTab(tab);
    props.onActiveContextTabChange?.(tab);
  };
  const expandContext = () => {
    if (!contextOpen) dispatch({ type: 'togglePanel', panel: 'details' });
  };
  const closePanel = useCallback(() => dispatch({ type: 'closePanel' }), [dispatch]);
  const openAgentPanel = useCallback(() => {
    dispatch({ type: 'togglePanel', panel: 'agent' });
  }, [dispatch]);
  useEffect(() => {
    dispatch({ type: 'setDrawer', open: false });
    setTopBarScrolled(false);
  }, [currentDocumentId, contentLayout, dispatch]);
  useEffect(() => {
    if (!documentLayout && layout.focusMode) {
      dispatch({ type: 'setFocusMode', active: false });
    }
  }, [documentLayout, layout.focusMode, dispatch]);
  const {
    navigate,
    openDocument: onOpenDocument,
    utilityHref,
    openProfile,
    openSettings,
    openShortcuts,
    openTrash,
    openFromPanel,
    createPageWithTitle,
  } = useWorkspaceNavigation({
    shellRef,
    currentDocumentId,
    documentLoading,
    documentPreparing,
    readingWidth,
    readingFont,
    beforeWorkspaceNavigation,
    navigationDisabled,
    onNavigate: props.onNavigate,
    onOpenDocument: props.onOpenDocument,
    dispatch,
    closePanel,
    router,
    queryClient,
    api: htmlDocumentApi,
  });
  const openQuickCapture = () => {
    if (props.onQuickCapture) return props.onQuickCapture();
    void navigate('/captures?compose=1');
  };
  useWorkspaceShellKeyboard({
    shellRef,
    documentLayout,
    focusMode,
    agentPanelEnabled,
    disabled: navigationDisabled,
    createPageEnabled: !createPageBusy && (contentLayout === 'home' || contentLayout === 'all-docs' || documentLayout),
    onCreatePage,
    onSearch: openSearch,
    onShortcuts: openShortcuts,
    dispatch,
  });
  useAutoFocusNewDocumentTitle({
    shellRef,
    currentDocumentId,
    documentLoading,
    documentPreparing,
    documentEditingDisabled,
    hasTitleChangeHandler: props.onDocumentTitleChange !== undefined,
    documentRevision,
    documentTitle,
  });
  const saveState = (
    <WorkspaceSaveIndicator
      saveStatus={saveStatus}
      saveStatusDescription={props.saveStatusDescription}
      onSaveStatusClick={props.onSaveStatusClick}
    />
  );
  const createPageFromAnswer = useCreatePageFromAgentAnswer({
    api: htmlDocumentApi,
    queryClient,
    router,
    beforeWorkspaceNavigation,
    onOpenDocument,
  });
  const [documentBridge, setDocumentBridge] = useState<DocumentBridgeSnapshot>(EMPTY_DOCUMENT_BRIDGE);
  const {
    agentSelection,
    clearAgentSelection,
    canInsertIntoDocument,
    hasActiveSelection,
    insertIntoDocument,
    askAgentContextValue,
  } = documentLayout ? documentBridge : EMPTY_DOCUMENT_BRIDGE;
  const paletteCommands = buildWorkspacePaletteCommands({
    createHtml,
    onCreatePage,
    beforeWorkspaceNavigation,
    onOpenImport: () => setImportOpen(true),
    navigate,
    settingsHref,
    theme,
    changeTheme,
    openTrash,
    openShortcuts,
  });
  const sidebar = (
    <WorkspaceSidebarSlot
      activeArea={activeArea}
      contentLayout={contentLayout}
      documentTitle={documentTitle}
      settingsHref={settingsHref}
      sidebarContext={props.sidebarContext}
      activeTag={props.activeTag}
      tagsApi={props.tagsApi}
      api={api}
      accountScope={accountScope}
      currentDocumentId={currentDocumentId}
      onOpenFromPanel={openFromPanel}
      onMoveDocument={props.onMoveDocument}
      onCreatePage={onCreatePage}
      createPageBusy={createPageBusy}
      createPageError={props.createPageError}
      navigate={navigate}
      openSearch={openSearch}
      openQuickCapture={openQuickCapture}
      openProfile={openProfile}
      openSettings={openSettings}
      openTrash={openTrash}
      openShortcuts={openShortcuts}
      dispatch={dispatch}
    />
  );
  const closeMore = (transferFocus = false) => {
    moreFocusTransfer.current = transferFocus;
    setMoreOpen(false);
  };
  const overlays = (
    <WorkspaceOverlays
      exportDocumentId={exportDocumentId}
      onCloseExport={() => setExportDocumentId(null)}
      moreTriggerElement={moreTrigger.current}
      beforeExport={props.beforeExport}
      exportDisabledReason={props.exportDisabledReason}
      exportApi={props.exportApi}
      htmlWorkspace={htmlWorkspace}
      onCloseHtml={closeHtmlWorkspace}
      htmlDocumentApi={htmlDocumentApi}
      queryClient={queryClient}
      router={router}
      searchMounted={searchMounted}
      searchOpen={searchOpen}
      searchInput={searchInput}
      onSearchInputChange={setSearchInput}
      onSearchQueryChange={props.onSearchQueryChange}
      onSearchOpenChange={setSearchOpen}
      onResetSearchSelection={resetSearchSelection}
      onMarkSearchSelection={markSearchSelection}
      accountScope={accountScope}
      api={api}
      tagsApi={props.tagsApi}
      searchApi={props.searchApi}
      paletteCommands={paletteCommands}
      createPageWithTitle={createPageWithTitle}
      onPeekDocument={peekController.openPeek}
      onNavigate={navigate}
      onOpenDocument={onOpenDocument}
      peekTarget={peekTarget}
      onClosePeek={closePeek}
      importOpen={importOpen}
      onCloseImport={() => setImportOpen(false)}
      importApi={props.importApi}
      trashApi={props.trashApi}
    />
  );
  const agentTrigger = (
    <Tooltip content="Agent" shortcut="⌘J">
      <IconButton
        variant="ghost"
        size="lg"
        label={documentLayout ? '与 Agent 讨论这篇文章' : '打开 Agent 面板'}
        icon={<Sparkles size={18} aria-hidden="true" />}
        aria-expanded={layout.rightPanel === 'agent'}
        className={cn('size-9 max-md:size-11', layout.rightPanel === 'agent' && 'text-da-accent-fg')}
        onClick={() => dispatch({ type: 'togglePanel', panel: 'agent' })}
      />
    </Tooltip>
  );
  const agentToggleContext = useMemo(
    () =>
      !agentPanelEnabled
        ? null
        : {
            open: layout.rightPanel === 'agent',
            toggle: () => dispatch({ type: 'togglePanel', panel: 'agent' }),
          },
    [agentPanelEnabled, layout.rightPanel, dispatch],
  );
  const rawCanvas =
    contentLayout === 'agent' ||
    contentLayout === 'blog' ||
    contentLayout === 'settings' ||
    contentLayout === 'subscriptions' ||
    (contentLayout === 'pending' && activeArea !== 'knowledge');
  const shell = (
    <WorkspaceAgentToggleContext.Provider value={agentToggleContext}>
      <EditorToolbarHost.Provider value={setToolbarBinding}>
        {documentLayout && (
          <DocumentAgentBridgeHost
            currentDocumentId={currentDocumentId}
            documentEditingDisabled={documentEditingDisabled}
            toolbarBinding={toolbarBinding}
            rightPanel={layout.rightPanel}
            onOpenAgentPanel={openAgentPanel}
            beforeAgentEdit={props.beforeAgentEdit}
            createPageFromAnswer={createPageFromAnswer}
            onBridgeChange={setDocumentBridge}
          />
        )}
        <TooltipProvider>
          {contentLayout === 'collection' && <title>收集箱</title>}
          {contentLayout === 'subscriptions' && <title>订阅</title>}
          <div ref={shellRef} className="min-h-0 text-da-ink" data-content-layout={contentLayout}>
            <AppShell
              atmosphere={contentLayout === 'home' ? 'scenic' : 'quiet'}
              contentIdentity={
                contentLayout === 'pending' || documentLoading ? null : (currentDocumentId ?? contentLayout)
              }
              inlineSidebarButton={contentLayout === 'settings' || activeArea === 'subscriptions'}
              sidebarDockMinWidth={activeArea === 'subscriptions' ? '69rem' : undefined}
              hideWorkspaceNavigation={props.hideWorkspaceNavigation ?? false}
              navigationDisabled={navigationDisabled}
              mobileNav={
                props.hideWorkspaceNavigation ? null : (
                  <MobileNav
                    active={searchOpen ? 'search' : activeArea}
                    onNavigate={href => {
                      void navigate(href);
                    }}
                    onSearch={openSearch}
                  />
                )
              }
              overlays={overlays}
              sidebar={sidebar}
              sidebarHandlesDrawerClose
              layout={layout}
              dispatch={dispatch}
              onMainScroll={
                documentLayout || contentLayout === 'home' ? scrollTop => setTopBarScrolled(scrollTop >= 48) : undefined
              }
              topBar={
                focusMode ||
                activeArea === 'subscriptions' ||
                contentLayout === 'settings' ||
                (contentLayout === 'pending' && activeArea === 'settings') ? undefined : contentLayout === 'agent' ||
                  contentLayout === 'blog' ? (
                  props.pageTopBar
                ) : contentLayout === 'pending' && (activeArea === 'agent' || activeArea === 'blog') ? undefined : (
                  <WorkspaceTopBar
                    contentLayout={contentLayout}
                    documentLayout={documentLayout}
                    topBarScrolled={topBarScrolled}
                    api={api}
                    htmlDocumentApi={htmlDocumentApi}
                    accountScope={accountScope}
                    currentDocumentId={currentDocumentId}
                    documentTitle={documentTitle}
                    collectionTitle={collectionTitle}
                    documentLoading={documentLoading}
                    documentContent={documentContent}
                    hasDocumentContent={props.hasDocumentContent}
                    saveState={saveState}
                    focusMode={focusMode}
                    contextOpen={contextOpen}
                    agentTrigger={agentTrigger}
                    moreOpen={moreOpen}
                    onMoreOpenChange={setMoreOpen}
                    moreTrigger={moreTrigger}
                    moreFocusTransfer={moreFocusTransfer}
                    toolbarBinding={toolbarBinding}
                    onOpenFromPanel={openFromPanel}
                    onMoveDocument={props.onMoveDocument}
                    onHistory={() => {
                      selectContextTab('History');
                      expandContext();
                      requestAnimationFrame(() =>
                        shellRef.current
                          ?.querySelector<HTMLElement>('[data-tab=History] [role=tab][aria-selected=true]')
                          ?.focus({ preventScroll: true }),
                      );
                    }}
                    onExport={() => {
                      if (currentDocumentId) setExportDocumentId(currentDocumentId);
                    }}
                    onShortcuts={() => void navigate(utilityHref('shortcuts'))}
                    closeMore={closeMore}
                    setPageActionContainer={setPageActionContainer}
                    setTopBarActionContainer={setTopBarActionContainer}
                    setTrashActionContainer={setTrashActionContainer}
                    dispatch={dispatch}
                  />
                )
              }
              rightPanelLabel={layout.rightPanel === 'agent' ? 'Agent' : '页面详情'}
              rightPanelOpen={rightPanelOpen}
              keepRightPanelMounted={hasMountedRightPanel}
              onCloseRightPanel={closePanel}
              rightPanel={
                hasMountedRightPanel ? (
                  <WorkspaceRightPanel
                    detailsMounted={detailsMounted}
                    contextOpen={contextOpen}
                    agentMounted={agentMounted}
                    agentOpen={agentOpen}
                    documentLayout={documentLayout}
                    documentLoading={documentLoading}
                    currentDocumentId={currentDocumentId}
                    documentTitle={documentTitle}
                    documentRevision={documentRevision}
                    documentContent={documentContent}
                    backlinks={props.backlinks}
                    referenceTargets={props.referenceTargets}
                    tagsApi={props.tagsApi}
                    history={props.history}
                    selectedContextTab={selectedContextTab}
                    onSelectContextTab={selectContextTab}
                    shellRef={shellRef}
                    onClosePanel={closePanel}
                    onSwitchToAgent={() => dispatch({ type: 'togglePanel', panel: 'agent' })}
                    onSwitchToDetails={() => dispatch({ type: 'togglePanel', panel: 'details' })}
                    onOpenFromPanel={openFromPanel}
                    agentSelection={agentSelection}
                    onSelectionConsumed={clearAgentSelection}
                    onOpenFullPage={href => void navigate(href, closePanel)}
                    beforeAgentApply={props.beforeAgentApply}
                    canInsertIntoDocument={canInsertIntoDocument}
                    onInsertToDocument={insertIntoDocument}
                    onCreatePageFromAnswer={createPageFromAnswer}
                    hasActiveSelection={hasActiveSelection}
                  />
                ) : null
              }
            >
              <WorkspaceDocumentCanvas
                focusMode={focusMode}
                htmlOpenError={htmlOpenError}
                saveStatus={saveStatus}
                saveStatusDescription={props.saveStatusDescription}
                onSaveStatusClick={props.onSaveStatusClick}
                rawCanvas={rawCanvas}
                contentLayout={contentLayout}
                documentLayout={documentLayout}
                readingWidth={readingWidth}
                readingFont={readingFont}
                currentDocumentId={currentDocumentId}
                documentTitle={documentTitle}
                documentLoading={documentLoading}
                documentPreparing={documentPreparing}
                documentEditingDisabled={documentEditingDisabled}
                documentContent={documentContent}
                referenceTargets={props.referenceTargets}
                backlinks={props.backlinks}
                tagsApi={props.tagsApi}
                shellRef={shellRef}
                toolbarBinding={toolbarBinding}
                rightPanelOpen={layout.rightPanel !== null}
                askAgentContextValue={askAgentContextValue}
                editor={editor}
                onDocumentTitleChange={props.onDocumentTitleChange}
                onDocumentTitleCompositionChange={props.onDocumentTitleCompositionChange}
                onOpenFromPanel={openFromPanel}
                onNavigate={navigate}
                onSelectContextTab={selectContextTab}
                onExpandContext={expandContext}
                onExitFocusMode={() => dispatch({ type: 'setFocusMode', active: false })}
              />
            </AppShell>
            {documentLayout && !documentLoading && (
              <Suspense fallback={null}>
                <WorkspacePageAction documentId={currentDocumentId} fallback={props.currentPageAction} />
              </Suspense>
            )}
          </div>
        </TooltipProvider>
      </EditorToolbarHost.Provider>
    </WorkspaceAgentToggleContext.Provider>
  );
  return (
    <PageActionSlotContext.Provider
      value={{
        container: pageActionContainer,
        destructiveContainer: trashActionContainer,
        topBarContainer: topBarActionContainer,
        onAction: () => {
          moreFocusTransfer.current = true;
          setMoreOpen(false);
        },
        returnFocus: () => moreTrigger.current?.focus({ preventScroll: true }),
      }}
    >
      <PeekDocumentContext.Provider value={peekController}>{shell}</PeekDocumentContext.Provider>
    </PageActionSlotContext.Provider>
  );
}

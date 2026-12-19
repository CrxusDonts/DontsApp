import type { ReactNode } from 'react';
import type { SaveStatus } from '../documents/editing/save-controller';
import type { DocumentTagsApi } from '../documents/tags/use-document-tags';
import type { DocumentApi } from '../documents/use-document';
import type { WorkspaceExportApi } from '../exports/export-api';
import type { WorkspaceImportApi } from '../imports/import-api';
import type { DocumentSearchApi } from '../search/use-document-search';
import type { ShellArea } from '../shell/sidebar';
import type { TrashApi } from '../trash/trash-api';
import type { ContextTab } from './panels/context-panel';
import type { WorkspaceLiveContent } from './workspace-live-content';

export type WorkspaceContentLayout =
  | 'document'
  | 'collection'
  | 'home'
  | 'all-docs'
  | 'agent'
  | 'subscriptions'
  | 'blog'
  | 'settings'
  | 'pending';

export interface WorkspaceLayoutChromeProps {
  editor: ReactNode;
  sidebarContext?: ReactNode | ((closeSidebar: () => void) => ReactNode);
  pageTopBar?: ReactNode;
  hideWorkspaceNavigation?: boolean;
  collectionTitle?: string;
  contentLayout?: WorkspaceContentLayout;
  pendingArea?: ShellArea | undefined;
  settingsHref?: string | undefined;
  navigationDisabled?: boolean | undefined;
  activeTag?: string | undefined;
}

export interface WorkspaceNavigationChromeProps {
  onQuickCapture?: (() => void) | undefined;
  onNavigate?: ((href: string) => void) | undefined;
  beforeWorkspaceNavigation?: (() => Promise<boolean>) | undefined;
  onOpenDocument?: ((documentId: string, blockId?: string) => void | Promise<void>) | undefined;
  onCreatePage?: ((parentId: string | null) => void) | undefined;
  createPageBusy?: boolean | undefined;
  createPageError?: string | null | undefined;
  onSearchQueryChange?: ((query: string | undefined) => void) | undefined;
}

export interface WorkspaceDocumentChromeProps {
  documentTitle?: string | undefined;
  documentRevision?: number | undefined;
  documentLoading?: boolean;
  documentPreparing?: boolean;
  documentEditingDisabled?: boolean | undefined;
  hasDocumentContent?: boolean | undefined;
  saveStatus?: SaveStatus | undefined;
  onSaveStatusClick?: (() => void) | undefined;
  saveStatusDescription?: string | undefined;
  onMoveDocument?: DocumentApi['moveDocument'] | undefined;
  onDocumentTitleChange?: ((title: string) => void) | undefined;
  onDocumentTitleCompositionChange?: ((composing: boolean) => void) | undefined;
  activeContextTab?: ContextTab | undefined;
  onActiveContextTabChange?: ((tab: ContextTab) => void) | undefined;
  beforeExport?: (() => Promise<void>) | undefined;
  exportDisabledReason?: string | undefined;
  beforeAgentApply?: ((documentId: string) => Promise<boolean>) | undefined;
  beforeAgentEdit?: (() => Promise<number>) | undefined;
}

export interface WorkspaceServicesProps {
  api?: DocumentApi | undefined;
  workspaceId?: string | undefined;
  tagsApi?: DocumentTagsApi | undefined;
  searchQuery?: string | undefined;
  searchApi?: DocumentSearchApi | undefined;
  exportApi?: WorkspaceExportApi | undefined;
  importApi?: WorkspaceImportApi | undefined;
  trashApi?: TrashApi | undefined;
}

export interface WorkspaceShellProps
  extends WorkspaceLiveContent,
    WorkspaceLayoutChromeProps,
    WorkspaceNavigationChromeProps,
    WorkspaceDocumentChromeProps,
    WorkspaceServicesProps {}

export type WorkspaceChromeProps = Omit<WorkspaceShellProps, 'editor'>;

const CALLBACK_KEYS = new Set<keyof WorkspaceChromeProps>([
  'onQuickCapture',
  'onNavigate',
  'beforeWorkspaceNavigation',
  'onOpenDocument',
  'onCreatePage',
  'onSearchQueryChange',
  'onSaveStatusClick',
  'onMoveDocument',
  'onDocumentTitleChange',
  'onDocumentTitleCompositionChange',
  'onActiveContextTabChange',
  'beforeExport',
  'beforeAgentApply',
  'beforeAgentEdit',
]);

export function buildStableChromeSnapshot(
  chrome: WorkspaceChromeProps,
  latestRef: { current: WorkspaceChromeProps },
  callbackProxies: Map<string, (...args: unknown[]) => unknown>,
): WorkspaceChromeProps {
  const {
    documentContent,
    history: _history,
    currentPageAction: _currentPageAction,
    referenceTargets: _referenceTargets,
    backlinks: _backlinks,
    ...shell
  } = chrome;
  const next: Record<string, unknown> = {
    ...shell,
    hasDocumentContent: documentContent !== undefined,
  };
  for (const key of CALLBACK_KEYS) {
    const value = shell[key as keyof typeof shell];
    if (typeof value !== 'function') continue;
    let proxy = callbackProxies.get(key);
    if (!proxy) {
      proxy = (...args: unknown[]) => {
        const handler = (latestRef.current as Record<string, unknown>)[key];
        return typeof handler === 'function' ? handler(...args) : undefined;
      };
      callbackProxies.set(key, proxy);
    }
    next[key] = proxy;
  }
  return next as unknown as WorkspaceChromeProps;
}

export function chromePropsEqual(left: WorkspaceChromeProps, right: WorkspaceChromeProps): boolean {
  const leftObj = left as Record<string, unknown>;
  const rightObj = right as Record<string, unknown>;
  const rightKeys = Object.keys(rightObj);
  return (
    Object.keys(leftObj).length === rightKeys.length && rightKeys.every(key => Object.is(leftObj[key], rightObj[key]))
  );
}

import { createContext, createElement, type ReactNode, useContext, useLayoutEffect, useRef, useState } from 'react';
import { buildStableChromeSnapshot, chromePropsEqual, type WorkspaceChromeProps } from './workspace-chrome-types';
import { createWorkspaceLiveContent, type WorkspaceLiveContent, WorkspaceLiveContext } from './workspace-live-content';
import { WorkspaceShell, type WorkspaceShellProps } from './workspace-shell';

const DEFAULT_PENDING_CHROME: WorkspaceChromeProps = { contentLayout: 'pending' };

interface WorkspaceHostController {
  publish: (owner: symbol, nextLive: WorkspaceLiveContent, nextChrome: WorkspaceChromeProps) => number;
  unregister: (owner: symbol, generation: number) => void;
}

const WorkspaceHostContext = createContext<WorkspaceHostController | null>(null);

/** The document controller can remount without replacing the workspace chrome. */
export const DocumentChromeRenderer = createContext<((props: WorkspaceShellProps) => ReactNode) | null>(null);

export function DocumentWorkspaceHost({
  children,
  fallbackChrome = DEFAULT_PENDING_CHROME,
}: {
  children: ReactNode;
  fallbackChrome?: WorkspaceChromeProps;
}) {
  const existingHost = useContext(WorkspaceHostContext);
  const renderChrome = useContext(DocumentChromeRenderer);
  const [chrome, setChrome] = useState<WorkspaceChromeProps>(fallbackChrome);
  const [live] = useState(createWorkspaceLiveContent);
  const fallbackRef = useRef<WorkspaceChromeProps>(fallbackChrome);
  fallbackRef.current = fallbackChrome;
  const ownershipRef = useRef<{ activeOwner: symbol | null; activeGeneration: number }>({
    activeOwner: null,
    activeGeneration: 0,
  });

  const [controller] = useState<WorkspaceHostController>(() => ({
    publish(owner, nextLive, nextChrome) {
      const nextGeneration = ownershipRef.current.activeGeneration + 1;
      ownershipRef.current.activeOwner = owner;
      ownershipRef.current.activeGeneration = nextGeneration;
      live.publish(nextLive);
      setChrome(previous => (chromePropsEqual(previous, nextChrome) ? previous : nextChrome));
      return nextGeneration;
    },
    unregister(owner, generation) {
      // Ignore stale cleanups from a previous generation or after another route took ownership.
      if (ownershipRef.current.activeOwner !== owner || ownershipRef.current.activeGeneration !== generation) {
        return;
      }
      ownershipRef.current.activeOwner = null;
      live.reset();
      const nextFallback = fallbackRef.current;
      setChrome(previous => (chromePropsEqual(previous, nextFallback) ? previous : nextFallback));
    },
  }));

  useLayoutEffect(() => {
    if (ownershipRef.current.activeOwner !== null) return;
    const nextFallback = fallbackRef.current;
    setChrome(previous => (chromePropsEqual(previous, nextFallback) ? previous : nextFallback));
  }, [fallbackChrome]);

  if (existingHost !== null) return <>{children}</>;
  return (
    <WorkspaceHostContext.Provider value={controller}>
      <WorkspaceLiveContext.Provider value={live}>
        {renderChrome ? (
          createElement(renderChrome, { ...chrome, editor: children })
        ) : (
          <WorkspaceShell {...chrome} editor={children} />
        )}
      </WorkspaceLiveContext.Provider>
    </WorkspaceHostContext.Provider>
  );
}

export function WorkspaceContent({ editor, ...chrome }: WorkspaceShellProps) {
  const controller = useContext(WorkspaceHostContext);
  const latest = useRef<WorkspaceChromeProps>(chrome);
  const callbacks = useRef(new Map<string, (...args: unknown[]) => unknown>());
  const ownerRef = useRef<symbol | null>(null);
  ownerRef.current ??= Symbol('workspace-content');
  const publishedGenerationRef = useRef(0);

  useLayoutEffect(() => {
    if (!controller || !ownerRef.current) return;
    // Publish callbacks only after commit; stable wrappers must not expose an
    // abandoned concurrent render's closures to navigation or save guards.
    latest.current = chrome;
    const stable = buildStableChromeSnapshot(chrome, latest, callbacks.current);
    publishedGenerationRef.current = controller.publish(
      ownerRef.current,
      {
        currentDocumentId: chrome.currentDocumentId,
        documentContent: chrome.documentContent,
        history: chrome.history,
        currentPageAction: chrome.currentPageAction,
        referenceTargets: chrome.referenceTargets,
        backlinks: chrome.backlinks,
      },
      stable,
    );
  });

  useLayoutEffect(() => {
    const owner = ownerRef.current;
    if (!controller || !owner) return;
    return () => {
      controller.unregister(owner, publishedGenerationRef.current);
    };
  }, [controller]);

  if (controller === null) {
    return <WorkspaceShell {...chrome} editor={editor} />;
  }

  return editor;
}

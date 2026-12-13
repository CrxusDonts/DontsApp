import { useCallback, useSyncExternalStore } from 'react';

export const REDUCED_MOTION_QUERY = '(prefers-reduced-motion: reduce)';

export function matchesMediaQuery(query: string, defaultValue = false): boolean {
  return globalThis.matchMedia?.(query)?.matches ?? defaultValue;
}

export function prefersReducedMotion(): boolean {
  return matchesMediaQuery(REDUCED_MOTION_QUERY, false);
}

export function preferredScrollBehavior(): ScrollBehavior {
  return prefersReducedMotion() ? 'instant' : 'smooth';
}

export function subscribeMediaQuery(query: string, listen: () => void): () => void {
  const media = globalThis.matchMedia?.(query);
  media?.addEventListener?.('change', listen);
  return () => media?.removeEventListener?.('change', listen);
}

export function useMediaQuery(query: string | undefined, defaultValue = false): boolean {
  const subscribe = useCallback(
    (listen: () => void) => (query ? subscribeMediaQuery(query, listen) : () => {}),
    [query],
  );
  const getSnapshot = useCallback(
    () => (query ? matchesMediaQuery(query, defaultValue) : defaultValue),
    [query, defaultValue],
  );
  return useSyncExternalStore(subscribe, getSnapshot, () => defaultValue);
}

export function usePrefersReducedMotion(): boolean {
  return useMediaQuery(REDUCED_MOTION_QUERY, false);
}

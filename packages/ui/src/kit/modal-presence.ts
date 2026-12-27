import { useLayoutEffect, useRef, useState } from 'react';
import { DA_SPRING_CSS, usePrefersReducedMotion } from './motion';

export function useModalPresence(open: boolean, onCloseAutoFocus?: (event: Event) => void) {
  const reduced = usePrefersReducedMotion();
  const [mounted, setMounted] = useState(open);
  const [{ previous, generation }, setPresence] = useState({ previous: open, generation: 0 });
  const current = useRef(generation);
  // A rapid reopen must start a fresh Radix layer. Otherwise the deferred
  // outside click from the outgoing layer can close its replacement.
  if (previous !== open) {
    setPresence({ previous: open, generation: open && mounted ? generation + 1 : generation });
  }

  useLayoutEffect(() => {
    current.current = generation;
    if (open || reduced) {
      setMounted(open);
      return;
    }
    if (!mounted) return;
    // Let the surface finish even when the shorter scrim fade has ended.
    // Only intervene when a nested animation never reports completion.
    const timer = window.setTimeout(() => setMounted(false), 2 * DA_SPRING_CSS.fluid.duration);
    return () => window.clearTimeout(timer);
  }, [open, reduced, mounted, generation]);
  return {
    generation,
    mounted: open || (mounted && !reduced),
    // Radix defers focus restoration until after the replacement has mounted.
    onCloseAutoFocus: (event: Event) => {
      if (current.current !== generation) event.preventDefault();
      else onCloseAutoFocus?.(event);
    },
    onExitComplete: () => {
      if (!open && current.current === generation) setMounted(false);
    },
  };
}

// Controlled dialogs launched from a transient menu have no persistent Radix trigger.
export function useModalReturnFocus(fallback: string) {
  const previous = useRef<Element | null>(null);
  const remember = () => {
    previous.current = document.activeElement;
  };
  const restore = (event: Event) => {
    event.preventDefault();
    const current = document.activeElement;
    if (current instanceof HTMLElement && current !== document.body && !current.closest('[inert],[aria-hidden="true"]'))
      return;
    const anchor = previous.current;
    const target =
      anchor instanceof HTMLElement &&
      anchor.isConnected &&
      anchor !== document.body &&
      !anchor.closest('[inert],[aria-hidden="true"],[role="menu"]') &&
      anchor.getClientRects().length
        ? anchor
        : document.querySelector<HTMLElement>(fallback);
    target?.focus({ preventScroll: true });
  };
  return { remember, restore };
}

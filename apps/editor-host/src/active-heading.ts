import type { Editor } from '@tiptap/core';

export function preferredScrollBehavior(): ScrollBehavior {
  return globalThis.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches ? 'auto' : 'smooth';
}

export function isHeadingElement(element: Element): boolean {
  return /^H[1-6]$/.test(element.tagName);
}

function computeActiveHeading(current: Editor): string | null {
  const headings = Array.from(current.view.dom.querySelectorAll<HTMLElement>(':is(h1,h2,h3,h4,h5,h6)[data-blockid]'));
  if (headings.length === 0) return null;
  const threshold = Math.min(160, window.innerHeight / 2);
  let selected = headings[0]!;
  for (const heading of headings) {
    if (heading.getBoundingClientRect().top > threshold) break;
    selected = heading;
  }
  const scrolling = document.scrollingElement;
  if (
    scrolling &&
    scrolling.scrollHeight > window.innerHeight &&
    window.scrollY + window.innerHeight >= scrolling.scrollHeight - 2
  ) {
    selected = headings[headings.length - 1]!;
  }
  return selected.dataset.blockid ?? null;
}

const SCROLL_CANCEL_KEYS = new Set(['ArrowUp', 'ArrowDown', 'PageUp', 'PageDown', 'Home', 'End', ' ']);

export function createActiveHeadingTracker(
  getEditor: () => Editor | undefined,
  onActiveHeading: (blockId: string | null) => void,
) {
  let lastActiveHeading: string | null | undefined;
  let frame = 0;
  let lockTimer: ReturnType<typeof setTimeout> | undefined;
  let lockDeadline = 0;
  let lockedHeading: string | null = null;

  function clearLock(): void {
    lockedHeading = null;
    lockDeadline = 0;
    clearTimeout(lockTimer);
    lockTimer = undefined;
  }

  function extendLock(idleMs = 160): void {
    if (!lockedHeading) return;
    clearTimeout(lockTimer);
    const remaining = lockDeadline - Date.now();
    if (remaining <= 0) {
      clearLock();
      return;
    }
    lockTimer = setTimeout(clearLock, Math.min(idleMs, remaining));
  }

  function schedule(): void {
    if (lockedHeading !== null) {
      if (Date.now() < lockDeadline) {
        extendLock();
        return;
      }
      clearLock();
    }
    const current = getEditor();
    if (frame || !current) return;
    frame = requestAnimationFrame(() => {
      frame = 0;
      const live = getEditor();
      if (!live || live.isDestroyed || lockedHeading !== null) return;
      const next = computeActiveHeading(live);
      if (next !== lastActiveHeading) {
        lastActiveHeading = next;
        onActiveHeading(next);
      }
    });
  }

  function jumpToHeading(blockId: string, smooth: boolean): void {
    cancelAnimationFrame(frame);
    frame = 0;
    if (smooth) {
      clearLock();
      lockedHeading = blockId;
      lockDeadline = Date.now() + 900;
      extendLock(220);
    } else {
      clearLock();
    }
    lastActiveHeading = blockId;
    onActiveHeading(blockId);
  }

  function reset(): void {
    clearLock();
    cancelAnimationFrame(frame);
    frame = 0;
    lastActiveHeading = undefined;
  }

  window.addEventListener('scroll', schedule, { passive: true });
  window.addEventListener('scrollend', clearLock, { passive: true });
  window.addEventListener('wheel', clearLock, { passive: true });
  window.addEventListener('touchstart', clearLock, { passive: true });
  window.addEventListener('pointerdown', clearLock, { passive: true });
  window.addEventListener('keydown', event => {
    if (SCROLL_CANCEL_KEYS.has(event.key)) clearLock();
  });

  return { schedule, jumpToHeading, reset };
}

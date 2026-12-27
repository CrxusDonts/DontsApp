import { prefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { type RefObject, useEffect, useState } from 'react';

type HeadingJumpListener = (documentId: string | undefined, blockId: string) => void;
const jumpListeners = new Set<HeadingJumpListener>();
const SCROLL_CANCEL_KEYS = new Set(['ArrowUp', 'ArrowDown', 'PageUp', 'PageDown', 'Home', 'End', ' ']);

/**
 * Notify active-heading trackers that the user initiated a programmatic jump
 * to a heading block, so outline pills glide immediately without bouncing
 * through intermediate headings while smooth scrolling settles.
 */
export function announceHeadingJump(documentId: string | undefined, blockId: string): void {
  for (const listener of jumpListeners) {
    listener(documentId, blockId);
  }
}

/** Observe only the current writing surface, excluding history previews and dialogs. */
export function useActiveHeading(root: RefObject<HTMLElement | null>, documentId?: string, enabled = true) {
  const [active, setActive] = useState<string>();
  useEffect(() => {
    if (!enabled) return;
    const editor = root.current?.querySelector<HTMLElement>('.editor-slot');
    if (!editor) return;
    const scrollRoot = editor.closest<HTMLElement>('main');
    let frame = 0;
    let headings: HTMLElement[] = [];
    let structureChanged = true;
    let lockedHeading: string | null = null;
    let lockDeadline = 0;
    let lockTimer: ReturnType<typeof setTimeout> | undefined;

    const clearLock = () => {
      lockedHeading = null;
      lockDeadline = 0;
      clearTimeout(lockTimer);
      lockTimer = undefined;
    };

    // A jump can be interrupted by another scroll before the target arrives.
    // Re-read the settled viewport once, without animating through every heading.
    const finishJump = () => {
      if (!lockedHeading) return;
      clearLock();
      if (!frame) frame = requestAnimationFrame(update);
    };

    const extendLock = (idleMs = 160) => {
      if (!lockedHeading) return;
      clearTimeout(lockTimer);
      const remaining = lockDeadline - Date.now();
      if (remaining <= 0) {
        finishJump();
        return;
      }
      lockTimer = setTimeout(finishJump, Math.min(idleMs, remaining));
    };

    const update = () => {
      frame = 0;
      if (lockedHeading !== null) return;
      if (structureChanged) {
        headings = [
          ...editor.querySelectorAll<HTMLElement>('.document-editor-content :is(h1,h2,h3,h4,h5,h6)[data-blockid]'),
        ];
        structureChanged = false;
      }
      const headerBottom = root.current?.querySelector('[data-shell-top-bar]')?.getBoundingClientRect().bottom ?? 0;
      const bounds = scrollRoot?.getBoundingClientRect();
      // Track the section at the reading area's top, even when the next heading is visible below it.
      const readingTop = Math.max(bounds?.top ?? 0, headerBottom);
      const readingThreshold = readingTop + Math.min(160, ((bounds?.bottom ?? window.innerHeight) - readingTop) / 2);
      let selected = headings[0];
      for (const heading of headings) {
        if (heading.getBoundingClientRect().top > readingThreshold) break;
        selected = heading;
      }
      const scrolling = scrollRoot ?? document.scrollingElement;
      const viewportHeight = scrollRoot?.clientHeight ?? window.innerHeight;
      const scrollTop = scrollRoot?.scrollTop ?? window.scrollY;
      if (
        scrolling &&
        scrolling.scrollHeight > viewportHeight &&
        scrollTop + viewportHeight >= scrolling.scrollHeight - 2
      )
        selected = headings.at(-1);
      setActive(selected?.dataset.blockid);
    };
    const schedule = () => {
      if (lockedHeading !== null) {
        if (Date.now() < lockDeadline) {
          extendLock();
          return;
        }
        clearLock();
      }
      if (!frame) frame = requestAnimationFrame(update);
    };
    const onHeadingJump: HeadingJumpListener = (targetDocumentId, blockId) => {
      if (targetDocumentId !== undefined && documentId !== undefined && targetDocumentId !== documentId) return;
      cancelAnimationFrame(frame);
      frame = 0;
      if (!prefersReducedMotion()) {
        clearLock();
        lockedHeading = blockId;
        lockDeadline = Date.now() + 900;
        extendLock(220);
      } else {
        clearLock();
      }
      setActive(blockId);
    };
    const onKeyDown = (event: KeyboardEvent) => {
      if (SCROLL_CANCEL_KEYS.has(event.key)) clearLock();
    };
    const resize = typeof ResizeObserver === 'undefined' ? undefined : new ResizeObserver(schedule);
    const mutation = new MutationObserver(() => {
      structureChanged = true;
      schedule();
    });
    jumpListeners.add(onHeadingJump);
    resize?.observe(editor);
    mutation.observe(editor, { childList: true, subtree: true, attributes: true, attributeFilter: ['data-blockid'] });
    window.addEventListener('scroll', schedule, { passive: true });
    scrollRoot?.addEventListener('scroll', schedule, { passive: true });
    window.addEventListener('scrollend', finishJump, { passive: true });
    scrollRoot?.addEventListener('scrollend', finishJump, { passive: true });
    window.addEventListener('wheel', clearLock, { passive: true });
    window.addEventListener('touchstart', clearLock, { passive: true });
    window.addEventListener('pointerdown', clearLock, { passive: true });
    window.addEventListener('keydown', onKeyDown);
    window.addEventListener('resize', schedule);
    schedule();
    return () => {
      clearLock();
      cancelAnimationFrame(frame);
      jumpListeners.delete(onHeadingJump);
      resize?.disconnect();
      mutation.disconnect();
      window.removeEventListener('scroll', schedule);
      scrollRoot?.removeEventListener('scroll', schedule);
      window.removeEventListener('scrollend', finishJump);
      scrollRoot?.removeEventListener('scrollend', finishJump);
      window.removeEventListener('wheel', clearLock);
      window.removeEventListener('touchstart', clearLock);
      window.removeEventListener('pointerdown', clearLock);
      window.removeEventListener('keydown', onKeyDown);
      window.removeEventListener('resize', schedule);
    };
  }, [root, documentId, enabled]);
  return active;
}

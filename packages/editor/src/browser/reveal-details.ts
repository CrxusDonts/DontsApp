import type { Editor } from '@tiptap/core';

export const detailsOpenClass = 'is-open';

export function renderDetailsToggle({ element, isOpen }: { element: HTMLButtonElement; isOpen: boolean }) {
  element.setAttribute('aria-label', isOpen ? '收起折叠块' : '展开折叠块');
  element.setAttribute('aria-expanded', String(isOpen));
}

// Clicking Tiptap's toggle also schedules editor.focus() for the next frame.
// For navigation only update the non-persisted node view. A user may already
// have moved to the replacement input by the time that frame is painted.
function expandDetails(details: HTMLElement) {
  if (details.classList.contains(detailsOpenClass)) return;
  const element = details.querySelector<HTMLButtonElement>(':scope > button');
  const content = details.querySelector<HTMLElement>(':scope > div > [data-type="detailsContent"]');
  if (!element || !content) return;
  details.classList.add(detailsOpenClass);
  renderDetailsToggle({ element, isOpen: true });
  if (content.hidden) content.dispatchEvent(new Event('toggleDetailsContent'));
}

export function revealDetails(element: Element): void {
  const ancestors: HTMLElement[] = [];
  let current = element.closest<HTMLElement>('[data-type="details"]');
  while (current) {
    ancestors.unshift(current);
    current = current.parentElement?.closest<HTMLElement>('[data-type="details"]') ?? null;
  }
  for (const details of ancestors) expandDetails(details);
}

export function revealDetailsAt(editor: Editor, position: number): void {
  const dom = editor.view.domAtPos(position).node;
  const element = dom instanceof Element ? dom : dom.parentElement;
  if (element) revealDetails(element);
}

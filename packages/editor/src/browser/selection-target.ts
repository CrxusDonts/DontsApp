import { type Editor, isTextSelection } from '@tiptap/core';

const name = 'da-selection-target';

export function selectionTargetRange(editor: Editor) {
  if (editor.isDestroyed) return;
  const selection = editor.state.selection;
  if (!isTextSelection(selection) || selection.empty) return;
  const { view } = editor;
  const start = view.domAtPos(selection.from, 1);
  const end = view.domAtPos(selection.to, -1);
  const range = view.dom.ownerDocument.createRange();
  range.setStart(start.node, start.offset);
  range.setEnd(end.node, end.offset);
  return range;
}

/** Show the text a focused toolbar field will affect without touching the
 * browser selection, the user's document, the input method or undo history. */
export function showSelectionTarget(editor: Editor) {
  if (editor.isDestroyed || typeof Highlight === 'undefined' || !globalThis.CSS?.highlights) return;
  const range = selectionTargetRange(editor);
  if (!range) return;
  const target = new Highlight(range);
  CSS.highlights.set(name, target);
  return () => {
    if (CSS.highlights.get(name) === target) CSS.highlights.delete(name);
  };
}

/** Ignore hits on padding and separators without consuming input or menu scroll events. */
export function keepToolbarSelection(event: Pick<Event, 'target' | 'currentTarget' | 'preventDefault'>) {
  if (
    event.target === event.currentTarget ||
    (event.target instanceof Element && event.target.matches('[role="separator"]'))
  ) {
    event.preventDefault();
  }
}

export function toolbarPanelRect(trigger: HTMLElement, group: HTMLElement, range: Range | Element | undefined) {
  const { left, width } = trigger.getBoundingClientRect();
  const bar = group.getBoundingClientRect();
  const line = range?.getBoundingClientRect();
  // Keep short selections and the active table row outside the menu,
  // even when focus has already moved into an input inside the panel.
  if (line?.height && line.height <= bar.height * 2) {
    const top = Math.min(bar.top, line.top);
    const bottom = Math.max(bar.bottom, line.bottom);
    if (bottom - top <= window.innerHeight - 120) return new DOMRect(left, top, width, bottom - top);
  }
  return new DOMRect(left, bar.top, width, bar.height);
}

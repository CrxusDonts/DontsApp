import { activeTableElements } from '@dontsapp/editor/browser/table-toolbar-anchor';
import { type Editor, isTextSelection } from '@tiptap/core';

// A native window can change width and height together. Only follow a caret
// that was visible before reflow. Scrolling away to read must stay possible.
export function rememberVisibleCaret(editor: () => Editor | undefined, composing: () => boolean) {
  let previous: { editor: Editor; top: number; bottom: number; height: number } | undefined;

  function focused() {
    const current = editor();
    if (!current || current.isDestroyed || !current.isEditable || composing()) return;
    if (!current.view.hasFocus() || current.view.composing || !isTextSelection(current.state.selection)) return;
    return current;
  }

  function remember() {
    const current = focused();
    previous = undefined;
    if (!current) return;
    const { top, bottom } = current.view.coordsAtPos(current.state.selection.head);
    previous = {
      editor: current,
      top: top + window.scrollY,
      bottom: bottom + window.scrollY,
      height: window.innerHeight,
    };
  }

  window.addEventListener('scroll', remember, { passive: true });

  function resize() {
    // WebKit can deliver resize before the pending scroll event. Compare the
    // last document coordinates with the actual scroll offset, even then.
    const current = focused();
    if (
      current &&
      previous?.editor === current &&
      previous.top >= window.scrollY &&
      previous.bottom <= window.scrollY + previous.height
    ) {
      const gap = 16;
      const caret = current.view.coordsAtPos(current.state.selection.head);
      const bar = current.view.dom.parentElement?.querySelector<HTMLElement>('.table-toolbar');
      // Floating UI may already have flipped to the first visible row while
      // the native selection is settling. For a short table, follow the
      // whole table even if the browser reports another cell one frame later.
      const elements = bar && current.state.selection.empty ? activeTableElements(current) : null;
      const below = (bar?.offsetHeight ?? 0) + gap + 8;
      const available = window.innerHeight - gap - below;
      const table = elements?.table.getBoundingClientRect();
      const target = table && table.height <= available ? table : elements?.row.getBoundingClientRect();
      if (target && target.height <= available) {
        if (target.top < 0) window.scrollBy(0, target.top - gap);
        else if (target.bottom + below > window.innerHeight)
          window.scrollBy(0, target.bottom + below - window.innerHeight);
      } else if (caret.top < 0) window.scrollBy(0, caret.top - gap);
      else if (caret.bottom > window.innerHeight) window.scrollBy(0, caret.bottom + gap - window.innerHeight);
    }
    remember();
  }
  return {
    remember,
    resize,
    reset() {
      previous = undefined;
    },
  };
}

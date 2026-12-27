import { type Editor, isTextSelection } from '@tiptap/core';
import { TextSelection } from '@tiptap/pm/state';
import { currentSelectionRange } from './current-selection';

// Keep a temporary selection inside the editor. Only the fact that the
// editor owned focus crosses the macOS window channel.
export function bindPaletteFocus(editor: () => Editor | undefined, composing: () => boolean) {
  let restore: (() => boolean) | undefined;

  function remember(current: Editor) {
    const active = document.activeElement;
    if (active instanceof HTMLTextAreaElement || active instanceof HTMLInputElement) {
      const { selectionStart, selectionEnd, selectionDirection, value } = active;
      if (selectionStart === null || selectionEnd === null) return;
      return () => {
        if (!active.isConnected || active.disabled || !active.getClientRects().length || active.value !== value)
          return false;
        active.focus({ preventScroll: true });
        active.setSelectionRange(selectionStart, selectionEnd, selectionDirection ?? 'none');
        return document.activeElement === active;
      };
    }
    const { view, state } = current;
    if (active !== view.dom || !isTextSelection(state.selection)) return;
    const { from, to } = currentSelectionRange(view);
    const selection =
      from === state.selection.from && to === state.selection.to
        ? state.selection
        : TextSelection.create(state.doc, from, to);
    return () => {
      if (current.state.doc !== state.doc) return false;
      view.dispatch(current.state.tr.setSelection(selection).setMeta('addToHistory', false));
      view.focus();
      return view.hasFocus();
    };
  }

  document.addEventListener('dontsapp-palette-focus', event => {
    const action = (event as CustomEvent).detail;
    const pending = restore;
    restore = undefined;
    const current = editor();
    if (!current?.isEditable || current.isDestroyed || composing() || current.view.composing) return;
    if (action === 'capture' && document.hasFocus()) {
      const resume = remember(current);
      if (!resume) return;
      restore = () => editor() === current && resume();
      event.preventDefault();
    } else if (action === 'restore' && pending?.()) {
      event.preventDefault();
    }
  });
}

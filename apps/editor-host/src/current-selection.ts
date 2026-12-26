import type { EditorView } from '@tiptap/pm/view';

// Host commands can arrive before the browser delivers selectionchange.
export function currentSelectionRange(view: EditorView): { from: number; to: number } {
  const selection = view.dom.ownerDocument.getSelection();
  if (selection?.rangeCount === 1) {
    const range = selection.getRangeAt(0);
    if (view.dom.contains(range.commonAncestorContainer)) {
      try {
        const from = view.posAtDOM(range.startContainer, range.startOffset);
        const to = view.posAtDOM(range.endContainer, range.endOffset);
        if (from >= 0 && from <= to && to <= view.state.doc.content.size) return { from, to };
      } catch {
        // Detached DOM nodes may no longer map to the current document.
      }
    }
  }
  return view.state.selection;
}

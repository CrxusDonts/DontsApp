import type { Editor } from '@tiptap/core';
import { revealDetailsAt } from './reveal-details';

const arrival = new WeakMap<Editor, Animation>();

// WebKit doesn't focus buttons on click. The last replacement can also
// disable the focused button, leaving Escape (and subsequent typing) on body.
export function keepFindPanelFocus(editor: Editor, panel: HTMLElement | null) {
  if (!panel) return;
  const active = panel.ownerDocument.activeElement;
  if (!panel.contains(active) || (active?.matches('button') && !editor.storage.findAndReplace.results.length)) {
    panel.focus({ preventScroll: true });
  }
}

export function placeCaretAfterFindResult(editor: Editor): boolean {
  if (editor.isDestroyed || !editor.isEditable || editor.view.composing) return false;
  const search = editor.storage.findAndReplace;
  const result = search.results[search.currentIndex ?? 0];
  if (!result) return false;
  revealDetailsAt(editor, result.from);
  return editor.commands.setTextSelection(result.to);
}

export function revealFindResult(editor: Editor, panel: HTMLElement, emphasize = false) {
  arrival.get(editor)?.cancel();
  const search = editor.storage.findAndReplace;
  const result = search.results[search.currentIndex ?? 0];
  if (!result) return;
  revealDetailsAt(editor, result.from);
  if (editor.state.selection.from !== result.from || editor.state.selection.to !== result.to)
    editor.commands.setTextSelection({ from: result.from, to: result.to });

  const match = editor.view.dom.querySelector<HTMLElement>('.find-and-replace-result-current');
  if (!match) return;
  // Keep the line below the sticky controls, including when touch targets or text scale make them taller.
  editor.view.dom.parentElement?.style.setProperty('--da-find-inset', `${panel.offsetHeight + 20}px`);
  match.scrollIntoView({ block: 'nearest', inline: 'nearest' });
  if (emphasize && match.animate && !window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
    const animation = match.animate(
      [
        {
          backgroundColor: 'color-mix(in srgb, var(--da-warning) 35%, var(--da-warning-tint))',
          outlineOffset: '3px',
        },
        { backgroundColor: 'var(--da-warning-tint)', outlineOffset: '1px' },
      ],
      { id: 'da-find-arrival', duration: 360, easing: 'ease-out' },
    );
    arrival.set(editor, animation);
    const clear = () => {
      if (arrival.get(editor) === animation) arrival.delete(editor);
    };
    animation.onfinish = animation.oncancel = clear;
  }
}

import { BlockTarget } from '@dontsapp/editor';
import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { revealDetails } from '@dontsapp/editor/browser/reveal-details';
import { preferredScrollBehavior } from '@dontsapp/ui/kit/motion';
import { Plugin, PluginKey } from '@tiptap/pm/state';
import { Decoration, DecorationSet } from '@tiptap/pm/view';
import type { Editor } from '@tiptap/react';
import { type RefObject, useEffect, useRef } from 'react';

export function useEditorFocusOnReady(editor: Editor, editable: boolean, focusOnReady: boolean) {
  const didFocusOnReady = useRef(false);
  useEffect(() => {
    if (!focusOnReady || !editable || didFocusOnReady.current) return;
    const frame = requestAnimationFrame(() => {
      if (editor.isDestroyed || !editor.isEditable || document.querySelector('dialog[open], [aria-modal="true"]'))
        return;
      didFocusOnReady.current = true;
      // The writer may have already placed the cursor or started naming the page.
      if (editor.isFocused || document.activeElement?.matches('input, textarea, [contenteditable="true"]')) return;
      editor.commands.focus('start', { scrollIntoView: false });
    });
    return () => cancelAnimationFrame(frame);
  }, [editor, editable, focusOnReady]);
}

export function useEditorBlockTarget({
  editor,
  targetBlockId,
  blockNavigationToken,
  onBlockTargetMissingRef,
}: {
  editor: Editor;
  targetBlockId?: string | undefined;
  blockNavigationToken?: string | undefined;
  onBlockTargetMissingRef: RefObject<((missing: boolean) => void) | undefined>;
}) {
  useEffect(() => {
    const storage = editor.storage.blockTarget;
    const clearTarget = () => {
      if (storage.targetBlockId === targetBlockId) {
        storage.targetBlockId = null;
        editor.commands.updateDecorations(BlockTarget.name);
      }
    };

    storage.targetBlockId = null;
    editor.commands.updateDecorations(BlockTarget.name);
    if (targetBlockId === undefined) {
      onBlockTargetMissingRef.current?.(false);
      return undefined;
    }

    const target = editor.view.dom.querySelector<HTMLElement>(`[data-blockid="${CSS.escape(targetBlockId)}"]`);
    if (target === null) {
      onBlockTargetMissingRef.current?.(true);
      return clearTarget;
    }

    onBlockTargetMissingRef.current?.(false);
    revealDetails(target);
    // Commit removal before reapplying the same animation during a repeated navigation.
    void target.offsetWidth;
    storage.targetBlockId = targetBlockId;
    editor.commands.updateDecorations(BlockTarget.name);
    target.scrollIntoView({
      behavior: preferredScrollBehavior(),
      block: /^H[1-6]$/.test(target.tagName) ? 'start' : 'center',
    });
    target.addEventListener('animationend', clearTarget, { once: true });
    const fallback = globalThis.setTimeout(clearTarget, 1_600);
    return () => {
      globalThis.clearTimeout(fallback);
      target.removeEventListener('animationend', clearTarget);
      clearTarget();
    };
  }, [editor, targetBlockId, blockNavigationToken, onBlockTargetMissingRef]);
}

const restoredFlashPluginKey = new PluginKey<string | null>('documentRestoredFlash');

function createRestoredFlashPlugin() {
  return new Plugin<string | null>({
    key: restoredFlashPluginKey,
    state: {
      init: () => null,
      apply: (tr, current) => {
        const meta = tr.getMeta(restoredFlashPluginKey) as string | null | undefined;
        return meta !== undefined ? meta : current;
      },
    },
    props: {
      decorations: state => {
        const blockId = restoredFlashPluginKey.getState(state);
        if (!blockId) return null;
        let found: Decoration | null = null;
        state.doc.descendants((node, pos) => {
          if (found) return false;
          if (node.attrs?.blockId === blockId) {
            found = Decoration.node(pos, pos + node.nodeSize, { class: 'document-restored-flash' });
            return false;
          }
          return true;
        });
        return found ? DecorationSet.create(state.doc, [found]) : null;
      },
    },
  });
}

export function useEditorRestoredFlash(editor: Editor, restoredSeq = 0) {
  const lastRestoredSeq = useRef(0);
  useEffect(() => {
    if (editor.isDestroyed) return;
    if (!restoredFlashPluginKey.get(editor.state)) {
      editor.registerPlugin(createRestoredFlashPlugin());
    }
    return () => {
      if (!editor.isDestroyed) editor.unregisterPlugin(restoredFlashPluginKey);
    };
  }, [editor]);

  useEffect(() => {
    if (restoredSeq <= 0 || restoredSeq === lastRestoredSeq.current) return;
    lastRestoredSeq.current = restoredSeq;
    let frame = 0;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const clear = () => {
      if (timer !== undefined) clearTimeout(timer);
      timer = undefined;
      if (!editor.isDestroyed && restoredFlashPluginKey.getState(editor.state)) {
        editor.view.dispatch(editor.state.tr.setMeta(restoredFlashPluginKey, null).setMeta('addToHistory', false));
      }
    };
    frame = requestAnimationFrame(() => {
      if (editor.isDestroyed) return;
      if (editor.view.dom.closest('dialog, [role="dialog"]')) return;
      const scrollRegion = editor.view.dom.closest('.workspace-main');
      const bounds = scrollRegion?.getBoundingClientRect();
      const header = scrollRegion?.querySelector('.workspace-topbar')?.getBoundingClientRect();
      const top = Math.max(0, bounds?.top ?? 0, header?.bottom ?? 0);
      const bottom = Math.min(innerHeight, bounds?.bottom ?? innerHeight);
      const highlighted = Array.from(editor.view.dom.querySelectorAll<HTMLElement>(':scope > [data-blockid]')).find(
        block => {
          const rect = block.getBoundingClientRect();
          return rect.bottom > top && rect.top < bottom;
        },
      );
      const blockId = highlighted?.getAttribute('data-blockid') ?? null;
      if (!blockId) return;
      // Visual feedback only: restoration must retain scroll, focus and editor selection.
      editor.view.dispatch(editor.state.tr.setMeta(restoredFlashPluginKey, blockId).setMeta('addToHistory', false));
      timer = setTimeout(clear, 1500);
    });
    return () => {
      cancelAnimationFrame(frame);
      clear();
    };
  }, [editor, restoredSeq]);
}

export function useEditorFindShortcut(editor: Editor, isComposing: () => boolean, openFind: () => void) {
  useEffect(() => {
    const keydown = (event: KeyboardEvent) => {
      if (!editor?.isEditable || editor.isDestroyed || isImeComposing(event) || isComposing()) return;
      if (
        (event.metaKey || event.ctrlKey) &&
        !event.altKey &&
        event.key.toLowerCase() === 'f' &&
        editor.view.hasFocus()
      ) {
        event.preventDefault();
        openFind();
      }
    };
    document.addEventListener('keydown', keydown);
    return () => document.removeEventListener('keydown', keydown);
  }, [editor, isComposing, openFind]);
}

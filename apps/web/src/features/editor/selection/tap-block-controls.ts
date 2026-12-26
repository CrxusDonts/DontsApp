import { isNodeRangeSelection } from '@dontsapp/editor';
import { autoUpdate, computePosition, flip, offset, shift } from '@floating-ui/dom';
import type { Editor } from '@tiptap/react';
import { type RefObject, useEffect, useLayoutEffect, useRef, useState } from 'react';

export function blockAtPosition($from: Editor['state']['selection']['$from']) {
  for (let depth = $from.depth; depth > 0; depth -= 1) {
    const node = $from.node(depth);
    if (node.attrs.blockId !== undefined) {
      return { node, pos: $from.before(depth) };
    }
  }
  return null;
}

export function useTapBlockControls({
  editor,
  enabled,
  isComposing,
  menuOpen,
  closeMenu,
  targetRef,
}: {
  editor: Editor;
  enabled: boolean;
  isComposing: () => boolean;
  menuOpen: boolean;
  closeMenu: () => void;
  targetRef: RefObject<ReturnType<typeof blockAtPosition>>;
}) {
  const [anchor, setAnchor] = useState<HTMLElement | null>(null);
  const floating = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!enabled) {
      setAnchor(null);
      return;
    }
    const dom = editor.view.dom;
    const clear = () => {
      setAnchor(null);
      closeMenu();
    };
    let down: PointerEvent | undefined;
    const outside = (event: PointerEvent) => {
      down = event;
      if (event.target instanceof Element && !event.target.closest('.block-controls, .block-menu')) clear();
    };
    const tap = (event: MouseEvent) => {
      if (event.target instanceof Element && event.target.closest('a,button,input,textarea,[contenteditable=false]'))
        return;
      if (
        !editor.isEditable ||
        isComposing() ||
        !(event.target instanceof Node) ||
        event.detail > 1 ||
        event.shiftKey ||
        event.defaultPrevented ||
        !down ||
        Math.hypot(event.clientX - down.clientX, event.clientY - down.clientY) > 6
      )
        return;
      // Undo may restore a block range. A single click places the caret as
      // usual and dismisses the selection toolbar before exposing the grip.
      if (!document.getSelection()?.isCollapsed) {
        const point = editor.view.posAtCoords({ left: event.clientX, top: event.clientY });
        if (!point || (down.pointerType === 'touch' && !isNodeRangeSelection(editor.state.selection))) return;
        editor.commands.setTextSelection(point.pos);
      }
      const target = blockAtPosition(editor.state.doc.resolve(editor.view.posAtDOM(event.target, 0)));
      const block = target && editor.view.nodeDOM(target.pos);
      if (!(block instanceof HTMLElement) || !block.contains(event.target)) return;
      targetRef.current = target;
      setAnchor(block);
    };
    dom.addEventListener('click', tap);
    dom.addEventListener('compositionstart', clear);
    document.addEventListener('pointerdown', outside, true);
    const onScroll = () => {
      if (!menuOpen) setAnchor(null);
    };
    document.addEventListener('scroll', onScroll, true);
    dom.addEventListener('keydown', clear);
    editor.on('update', clear);
    return () => {
      dom.removeEventListener('click', tap);
      dom.removeEventListener('compositionstart', clear);
      document.removeEventListener('pointerdown', outside, true);
      document.removeEventListener('scroll', onScroll, true);
      dom.removeEventListener('keydown', clear);
      editor.off('update', clear);
    };
  }, [enabled, editor, closeMenu, isComposing, menuOpen]);
  useLayoutEffect(() => {
    const trigger = floating.current;
    if (!enabled || !anchor || !trigger) return;
    return autoUpdate(anchor, trigger, () => {
      void computePosition(anchor, trigger, {
        placement: 'top-end',
        strategy: 'fixed',
        middleware: [offset(4), flip(), shift({ padding: 8 })],
      }).then(({ x, y }) => {
        Object.assign(trigger.style, { left: x + 'px', top: y + 'px', visibility: 'visible' });
      });
    });
  }, [anchor, enabled]);

  return { anchor, floating };
}

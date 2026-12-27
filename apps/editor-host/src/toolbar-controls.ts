import { trackEditorPanel } from '@dontsapp/editor/browser/anchored-panel';
import { isImeComposing } from '@dontsapp/editor/browser/ime';
import {
  keepToolbarSelection,
  selectionTargetRange,
  showSelectionTarget,
  toolbarPanelRect,
} from '@dontsapp/editor/browser/selection-target';
import { activeTableElements } from '@dontsapp/editor/browser/table-toolbar-anchor';
import type { Editor } from '@tiptap/core';
import type { BubbleMenuPluginProps } from '@tiptap/extension-bubble-menu';
import { createElement, type IconNode } from 'lucide';

export function editorIcon(icon: IconNode, size = 16) {
  return createElement(icon, { 'aria-hidden': 'true', width: size, height: size, 'stroke-width': 1.8 });
}

export function toolbarPlacement(placement: 'top' | 'bottom'): BubbleMenuPluginProps['options'] {
  return {
    strategy: 'fixed',
    placement,
    offset: 8,
    flip: { padding: 16 },
    shift: { padding: 8 },
    hide: { strategy: 'referenceHidden' },
  };
}

/** A wrapped row still anchors the popup outside the entire toolbar. */
export function toolbarPanels(group: HTMLElement, editor: () => Editor | undefined) {
  let dismiss: (() => void) | undefined;

  // BubbleMenu is focusable. A miss on its padding must leave selection
  // in the document, while fields and scrollable menus handle their own input.
  group.addEventListener('pointerdown', keepToolbarSelection);

  function close() {
    dismiss?.();
    dismiss = undefined;
  }

  function open(trigger: HTMLElement, panel: HTMLElement, hide: () => void) {
    close();
    const current = editor();
    const range = current && (selectionTargetRange(current) ?? activeTableElements(current)?.row);
    const clearTarget = current && panel.querySelector('input') ? showSelectionTarget(current) : undefined;
    const stop = trackEditorPanel(
      {
        contextElement: trigger,
        getBoundingClientRect() {
          return toolbarPanelRect(trigger, group, range);
        },
      },
      panel,
    );
    const outside = (event: PointerEvent) => {
      if (event.target instanceof Node && !panel.contains(event.target) && !trigger.contains(event.target)) close();
    };
    const escape = (event: KeyboardEvent) => {
      if (event.key !== 'Escape' || isImeComposing(event)) return;
      const current = editor();
      if (!current || current.isDestroyed || current.view.composing) return;
      if (!current.view.hasFocus() && !group.contains(document.activeElement)) return;
      event.preventDefault();
      event.stopPropagation();
      close();
      current.view.focus();
    };
    document.addEventListener('pointerdown', outside, true);
    document.addEventListener('keydown', escape, true);
    dismiss = () => {
      document.removeEventListener('pointerdown', outside, true);
      document.removeEventListener('keydown', escape, true);
      stop();
      clearTarget?.();
      hide();
    };
  }

  function bind(details: HTMLDetailsElement, trigger: HTMLElement, panel: HTMLElement) {
    panel.setAttribute('data-menu-rows', '');
    trigger.addEventListener('pointerdown', event => event.preventDefault());
    trigger.addEventListener('click', event => {
      // The native toggle event is queued. Escape can arrive first and
      // change the editor selection if its listener is not installed yet.
      event.preventDefault();
      if (details.open) {
        close();
        return;
      }
      details.open = true;
      panel.scrollTop = 0;
      open(trigger, panel, () => {
        details.open = false;
        panel.style.removeProperty('height');
      });
    });
  }

  return { bind, open, close };
}

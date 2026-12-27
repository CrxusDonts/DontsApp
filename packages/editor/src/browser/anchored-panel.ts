import { autoUpdate, computePosition, flip, offset, shift, size, type VirtualElement } from '@floating-ui/dom';
import { fitMenuRows } from './fit-menu-rows';

const padding = 8;
export const panelMiddleware = [
  offset(6),
  flip({ padding }),
  // Use the full viewport width even when a short link sits in the middle of a line.
  shift({ padding }),
  size({
    padding,
    apply({ elements, availableHeight, availableWidth }) {
      const style = elements.floating.style;
      style.setProperty('--available-height', `${Math.max(0, availableHeight)}px`);
      style.maxWidth = `${Math.max(0, availableWidth)}px`;
      if (elements.floating.hasAttribute('data-menu-rows')) fitMenuRows(elements.floating, ':scope > button');
    },
  }),
  // Keep an open edit form reachable when the keyboard scrolls the anchor offscreen.
  shift({ padding, mainAxis: false, crossAxis: true }),
];

export function trackEditorPanel(anchor: HTMLElement | VirtualElement, panel: HTMLElement) {
  let revision = 0;
  const stop = autoUpdate(anchor, panel, () => {
    const current = ++revision;
    void computePosition(anchor, panel, {
      placement: 'bottom-start',
      strategy: 'fixed',
      middleware: panelMiddleware,
    }).then(({ x, y }) => {
      if (revision !== current) return;
      Object.assign(panel.style, { left: x + 'px', top: y + 'px' });
    });
  });
  return () => {
    revision++;
    stop();
  };
}

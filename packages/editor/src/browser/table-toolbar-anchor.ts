import type { VirtualElement } from '@floating-ui/dom';
import type { Editor } from '@tiptap/core';
import { CellSelection } from '@tiptap/pm/tables';

type Insets = { top: number; bottom: number };

export function activeTableElements(editor: Editor) {
  const {
    view,
    state: { selection },
  } = editor;
  const pos = selection instanceof CellSelection ? selection.$headCell.pos + 1 : selection.head;
  const { node } = view.domAtPos(pos);
  const row = (node instanceof Element ? node : node.parentElement)?.closest('tr');
  const table = row?.closest('.tableWrapper') ?? row?.closest('table');
  if (!row || !table) return null;
  return { row, table };
}

/** Keep actions outside a visible table. If neither edge can host them,
 * use the active row so typing and tabbing never put a bar over that row. */
export function tableToolbarAnchor(editor?: Editor, insets?: Insets): VirtualElement | null {
  if (!editor || editor.isDestroyed) return null;
  const elements = activeTableElements(editor);
  if (!elements) return null;
  const { row, table } = elements;
  const { view } = editor;
  return {
    contextElement: view.dom,
    getBoundingClientRect() {
      const bounds = table.getBoundingClientRect();
      const active = row.getBoundingClientRect();
      const top = insets?.top ?? 8;
      const bottom = window.innerHeight - (insets?.bottom ?? 8);
      const bar = view.dom.parentElement?.querySelector<HTMLElement>('.table-toolbar');
      const clearance = (bar?.offsetHeight || 54) + 12;
      if (active.bottom <= top || active.top >= bottom) return active;
      if (bounds.top - top >= clearance || bottom - bounds.bottom >= clearance) return bounds;
      return new DOMRect(bounds.x, active.y, bounds.width, active.height);
    },
  };
}

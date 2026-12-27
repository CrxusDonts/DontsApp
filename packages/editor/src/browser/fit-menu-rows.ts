// Include complete rows on first open. Group labels, wrapped text and touch
// targets have different heights, so the CSS viewport cap alone can split a label.
export function fitMenuRows(menu: HTMLElement, selector: string) {
  const cap = Number.parseFloat(getComputedStyle(menu).maxHeight);
  if (!Number.isFinite(cap)) return;
  // The entrance animation scales the visible rect, but max-height and
  // scrollTop are in layout pixels. Measure every item in the same space.
  const bounds = menu.getBoundingClientRect();
  if (!bounds.height || !menu.offsetHeight) return;
  const scale = bounds.height / menu.offsetHeight;
  let bottom = 0;
  for (const item of menu.querySelectorAll<HTMLElement>(selector)) {
    if (!item.getClientRects().length) continue;
    // Offset geometry stays stable while a transform animates, even if
    // a fractional available height is right on the boundary of two rows.
    const edge =
      item.offsetParent === menu
        ? item.offsetTop + item.offsetHeight + 2 * menu.clientTop
        : Math.ceil((item.getBoundingClientRect().bottom - bounds.top) / scale + menu.scrollTop + menu.clientTop);
    if (edge > cap) {
      menu.style.height = bottom ? String(bottom) + 'px' : '';
      return;
    }
    bottom = edge;
  }
  menu.style.removeProperty('height');
}

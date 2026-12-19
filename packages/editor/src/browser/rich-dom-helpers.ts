const SVG_NS = 'http://www.w3.org/2000/svg';

export function el<K extends keyof HTMLElementTagNameMap>(
  tag: K,
  className?: string,
  text?: string,
): HTMLElementTagNameMap[K] {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

export function svgEl<K extends keyof SVGElementTagNameMap>(
  tag: K,
  attrs: Record<string, string | number> = {},
  text?: string,
): SVGElementTagNameMap[K] {
  const node = document.createElementNS(SVG_NS, tag);
  for (const [key, value] of Object.entries(attrs)) {
    node.setAttribute(key, String(value));
  }
  if (text !== undefined) node.textContent = text;
  return node;
}

export function buildRichBlockHeader(kindLabel: string, title?: string, subtitle?: string): HTMLElement {
  const header = el('div', 'rich-block-header');
  const titleWrap = el('div', 'rich-block-title-wrap');
  titleWrap.append(el('span', 'rich-block-badge', kindLabel));
  if (title) titleWrap.append(el('h3', 'rich-block-title', title));
  header.append(titleWrap);
  if (subtitle) header.append(el('p', 'rich-block-subtitle', subtitle));
  return header;
}

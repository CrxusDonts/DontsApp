export interface DialogOrigin {
  anchor: 'top' | 'center';
  x: number;
  y: number;
  width: number;
  height: number;
  radius: string;
}

/** Read only at a navigation boundary. Never fly back to a stale or offscreen rectangle. */
export function measureDialogOrigin(
  source: HTMLElement | null,
  anchor: DialogOrigin['anchor'] = 'center',
): DialogOrigin | undefined {
  if (!source?.isConnected || source.checkVisibility?.({ visibilityProperty: true }) === false) return;
  const rect = source.getBoundingClientRect();
  const left = Math.max(0, rect.left);
  const top = Math.max(0, rect.top);
  const right = Math.min(document.documentElement.clientWidth, rect.right);
  const bottom = Math.min(document.documentElement.clientHeight, rect.bottom);
  if (right <= left || bottom <= top) return;
  const style = getComputedStyle(source);
  return {
    anchor,
    x: (left + right - document.documentElement.clientWidth) / 2,
    y: (top + bottom - document.documentElement.clientHeight) / 2,
    width: right - left,
    height: bottom - top,
    radius: [
      style.borderTopLeftRadius,
      style.borderTopRightRadius,
      style.borderBottomRightRadius,
      style.borderBottomLeftRadius,
    ].join(' '),
  };
}

export function dialogOriginStyle(origin: DialogOrigin) {
  // Clip the destination-sized text instead of scaling or reflowing it.
  const t = 'clamp(0, var(--da-closed, 0), 1)';
  const x = `max(0px, calc((50% - ${origin.width / 2}px) * ${t}))`;
  const y = `max(0px, calc((50% - ${origin.height / 2}px) * ${t}))`;
  const top = origin.anchor === 'top';
  const dest = 'var(--da-destination-radius, var(--da-radius-hero-panel))';
  const radius = origin.radius
    .split(' ')
    .map(r => `calc(${dest} + (${r} - ${dest}) * ${t})`)
    .join(' ');
  return {
    translate: top ? `0 ${y}` : 'none',
    clipPath: `inset(${top ? '0px' : y} ${x} ${top ? `calc(2 * ${y})` : y} ${x} round ${radius})`,
  };
}

// The mobile navigation rail is a sibling of the reading pane. Its height
// changes with the safe area and falls to zero while the keyboard is open.
export function editorOverlayPadding(boundary: HTMLElement | null) {
  return {
    get top() {
      const header = boundary?.querySelector('[data-shell-top-bar]');
      return Math.ceil(header?.getBoundingClientRect().height ?? 0) + 8;
    },
    get bottom() {
      const nav = boundary?.ownerDocument.querySelector('[data-slot="mobile-nav"]');
      return Math.ceil(nav?.getBoundingClientRect().height ?? 0) + 8;
    },
    left: 8,
    right: 8,
  };
}

import { type RefObject, useLayoutEffect, useRef } from 'react';
import { readingWidthWillChangeEvent } from '../../app/reading-preference';

export function useSubscriptionReaderPosition(
  viewRef: RefObject<HTMLDivElement | null>,
  font: string,
  width: string,
  hasArticle: boolean,
  articleId?: string,
) {
  const lastAnchor = useRef<{ node: Element; offset: number } | undefined>(undefined);
  useLayoutEffect(() => {
    lastAnchor.current = undefined;
    if (viewRef.current) viewRef.current.scrollTop = 0;
  }, [articleId, viewRef]);
  const remember = () => {
    const view = viewRef.current;
    if (!view?.clientHeight) return;
    const top = view.getBoundingClientRect().top;
    const node = Array.from(
      view.querySelectorAll('[data-subscription-reading-anchor], [data-subscription-markdown] > *'),
    ).find(item => item.getBoundingClientRect().bottom > top);
    lastAnchor.current = node ? { node, offset: node.getBoundingClientRect().top - top } : undefined;
  };
  const restore = () => {
    const view = viewRef.current;
    const anchor = lastAnchor.current;
    if (!view || !anchor || !view.contains(anchor.node) || !view.clientHeight) return;
    const delta = anchor.node.getBoundingClientRect().top - view.getBoundingClientRect().top - anchor.offset;
    if (Math.abs(delta) > 1) view.scrollTop += delta;
  };

  useLayoutEffect(() => {
    const view = viewRef.current;
    if (!view) return;
    const observer = new ResizeObserver(restore);
    observer.observe(view);
    window.addEventListener(readingWidthWillChangeEvent, remember);
    return () => {
      observer.disconnect();
      window.removeEventListener(readingWidthWillChangeEvent, remember);
    };
  }, [viewRef, hasArticle]);
  useLayoutEffect(restore, [font, width]);
  return remember;
}

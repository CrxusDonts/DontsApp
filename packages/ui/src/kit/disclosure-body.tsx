import { type ReactNode, useLayoutEffect, useRef, useState } from 'react';
import { usePrefersReducedMotion } from './motion';

/** The trigger owns expansion and labeling. Keep children only until the visual exit ends. */
export function DisclosureBody({
  open,
  id,
  children,
}: {
  open: boolean;
  id?: string | undefined;
  children: ReactNode;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const content = useRef<HTMLDivElement>(null);
  const motion = useRef<Animation | null>(null);
  const previous = useRef(open);
  const [present, setPresent] = useState(open);
  const reduced = usePrefersReducedMotion();

  useLayoutEffect(() => {
    const el = ref.current;
    const changed = previous.current !== open;
    previous.current = open;
    if (!el?.animate || reduced) {
      motion.current?.cancel();
      motion.current = null;
      setPresent(open);
      return;
    }
    if (!changed) return;

    // Capture the interrupted frame before measuring the unconstrained body.
    const active = motion.current;
    const from = open && !active ? 0 : el.getBoundingClientRect().height;
    const opacity = active ? Number(getComputedStyle(el).opacity) : open ? 0 : 1;
    active?.cancel();
    const height = el.getBoundingClientRect().height;
    if (!height) {
      setPresent(open);
      motion.current = null;
      return;
    }
    if (open) setPresent(true);
    const to = open ? height : 0;
    const frame = (size: number, opacity: number) => ({ height: size + 'px', opacity, overflow: 'clip' });
    const start = frame(from, opacity);
    const animation = el.animate([start, frame(to, open ? 1 : 0)], {
      duration: (open ? 300 : 140) * Math.min(1, Math.abs(to - from) / height),
      easing: open ? 'cubic-bezier(0.22, 1, 0.36, 1)' : 'ease-in',
      fill: 'both',
    });
    motion.current = animation;

    // Async content can replace a short loading row during the opening animation.
    // Preserve the visible frame and original deadline when its height changes.
    const effect = animation.effect;
    let observer: ResizeObserver | undefined;
    if (
      open &&
      content.current &&
      typeof ResizeObserver !== 'undefined' &&
      typeof KeyframeEffect !== 'undefined' &&
      effect instanceof KeyframeEffect
    ) {
      let target = height;
      observer = new ResizeObserver(([entry]) => {
        if (!entry || motion.current !== animation) return;
        const next = entry.contentRect.height;
        const progress = effect.getComputedTiming().progress ?? 0;
        if (progress >= 1 || Math.abs(next - target) < 0.5) return;
        target = next;
        const current = { height: el.getBoundingClientRect().height + 'px', offset: progress };
        effect.setKeyframes([start, ...(progress > 0 ? [current] : []), frame(next, 1)]);
      });
      observer.observe(content.current);
    }
    animation.onfinish = () => {
      observer?.disconnect();
      if (motion.current !== animation) return;
      motion.current = null;
      animation.cancel();
      setPresent(open);
    };
    return () => observer?.disconnect();
  }, [open, reduced]);

  useLayoutEffect(() => () => motion.current?.cancel(), []);
  return (
    <div
      ref={ref}
      id={id}
      data-slot="disclosure-body"
      data-state={open ? 'open' : 'closed'}
      hidden={!open && !present}
      inert={!open}
      aria-hidden={!open || undefined}
    >
      {(open || present) && (
        <div ref={content} style={{ display: 'flow-root' }}>
          {children}
        </div>
      )}
    </div>
  );
}

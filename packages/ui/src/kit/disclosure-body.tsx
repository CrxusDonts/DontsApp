import { motion } from 'motion/react';
import { type ReactNode, useEffect, useLayoutEffect, useRef, useState } from 'react';
import {
  DA_DURATIONS,
  DA_SPRINGS,
  prefersReducedMotion,
  REDUCED_MOTION_QUERY,
  subscribeMediaQuery,
  usePrefersReducedMotion,
} from './motion';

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
  const reduced = usePrefersReducedMotion();
  const [present, setPresent] = useState(open);
  const [measuredHeight, setMeasuredHeight] = useState<number | 'auto'>('auto');
  const [settled, setSettled] = useState(open);
  const contentRef = useRef<HTMLDivElement>(null);
  const initialOpen = useRef(open);
  const prevOpen = useRef(open);

  if (prevOpen.current !== open) {
    prevOpen.current = open;
    setSettled(false);
    if (open) setPresent(true);
    else if (reduced) setPresent(false);
  }
  if (!open && reduced && present) setPresent(false);

  useEffect(() => {
    return subscribeMediaQuery(REDUCED_MOTION_QUERY, () => {
      if (prefersReducedMotion()) {
        setPresent(open);
        setSettled(open);
      }
    });
  }, [open]);

  useLayoutEffect(() => {
    if (!open || reduced || !contentRef.current || typeof ResizeObserver === 'undefined') return;
    const node = contentRef.current;
    const syncHeight = () => {
      const next = node.getBoundingClientRect().height;
      if (next > 0) setMeasuredHeight(next);
    };
    syncHeight();
    const observer = new ResizeObserver(syncHeight);
    observer.observe(node);
    return () => observer.disconnect();
  }, [open, reduced]);

  const show = open || present;
  const targetHeight = open ? measuredHeight : 0;

  return (
    <motion.div
      id={id}
      data-slot="disclosure-body"
      data-state={open ? 'open' : 'closed'}
      hidden={!show}
      inert={!open}
      aria-hidden={!open || undefined}
      initial={initialOpen.current ? false : { height: 0, opacity: 0 }}
      animate={
        reduced ? { height: open ? 'auto' : 0, opacity: open ? 1 : 0 } : { height: targetHeight, opacity: open ? 1 : 0 }
      }
      transition={
        reduced
          ? { duration: 0 }
          : {
              height: DA_SPRINGS.fluid,
              opacity: { duration: open ? DA_DURATIONS.overlay : DA_DURATIONS.fast, ease: 'easeOut' },
            }
      }
      style={{ overflow: open && settled ? undefined : 'clip' }}
      onAnimationComplete={() => {
        if (!open) {
          setPresent(false);
          setSettled(false);
        } else {
          setMeasuredHeight('auto');
          setSettled(true);
        }
      }}
    >
      {show ? (
        <div ref={contentRef} style={{ display: 'flow-root' }}>
          {children}
        </div>
      ) : null}
    </motion.div>
  );
}

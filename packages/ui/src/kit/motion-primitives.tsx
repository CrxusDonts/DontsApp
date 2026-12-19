import { animate, MotionConfig, motion, useMotionValue } from 'motion/react';
import { type JSX, type ReactNode, useLayoutEffect, useRef } from 'react';
import { DA_DURATIONS, prefersReducedMotion, REDUCED_MOTION_QUERY, subscribeMediaQuery } from './motion';

const ACTIVE_ARRIVAL_SELECTOR = '[data-content-arrival]';

/** 根级动效配置：统一尊重系统减少动态效果，不启用 LazyMotion strict 以确保独立单测零依赖运行。 */
export function MotionRoot({ children }: { children: ReactNode }): JSX.Element {
  return <MotionConfig reducedMotion="user">{children}</MotionConfig>;
}

/** 高频切页内容到达：仅走纯合成层 opacity (0.92 -> 1, 140ms)，绝不施加 transform 以保住编辑器坐标上下文。 */
export function ContentArrival({
  identity,
  className,
  children,
}: {
  identity: string | null;
  className?: string;
  children: ReactNode;
}): JSX.Element {
  const ref = useRef<HTMLDivElement>(null);
  const opacity = useMotionValue(1);
  const lastChange = useRef(-Infinity);
  const active = useRef<{ element: HTMLDivElement; stop: () => void } | null>(null);

  useLayoutEffect(
    () => () => {
      active.current?.stop();
      lastChange.current = -Infinity;
    },
    [],
  );

  useLayoutEffect(() => {
    const element = ref.current;
    if (active.current && active.current.element !== element) active.current.stop();
    if (!identity || !element || prefersReducedMotion()) {
      opacity.set(1);
      return;
    }
    if (element.parentElement?.closest(ACTIVE_ARRIVAL_SELECTOR) || element.querySelector(ACTIVE_ARRIVAL_SELECTOR)) {
      return;
    }
    const durationMs = DA_DURATIONS.overlay * 1000;
    const now = performance.now();
    const rapid = now - lastChange.current < durationMs;
    lastChange.current = now;
    if (rapid || active.current) return;

    opacity.set(0.92);
    element.dataset.contentArrival = '';
    const controls = animate(opacity, 1, { duration: DA_DURATIONS.overlay, ease: 'easeOut' });

    const clear = () => {
      if (active.current?.stop !== stop) return;
      active.current = null;
      delete element.dataset.contentArrival;
      unsubscribe();
    };
    const stop = () => {
      clear();
      controls.stop();
      opacity.set(1);
    };
    const unsubscribe = subscribeMediaQuery(REDUCED_MOTION_QUERY, stop);
    active.current = { element, stop };
    void controls.finished.then(clear, clear);
  }, [identity, opacity]);

  return (
    <motion.div ref={ref} data-slot="content-arrival" className={className} style={{ opacity }}>
      {children}
    </motion.div>
  );
}

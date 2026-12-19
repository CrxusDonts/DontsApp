import { type RefObject, useCallback, useLayoutEffect, useRef, useState, useSyncExternalStore } from 'react';

export { ContentArrival, MotionRoot } from './motion-primitives';

export const DA_SPRINGS = {
  tactile: { type: 'spring', stiffness: 520, damping: 34, mass: 0.8 },
  snappy: { type: 'spring', stiffness: 420, damping: 32, mass: 0.9 },
  fluid: { type: 'spring', stiffness: 300, damping: 30, mass: 1.0 },
  bouncy: { type: 'spring', stiffness: 380, damping: 22, mass: 0.9 },
} as const;

export const DA_DURATIONS = {
  fast: 0.11,
  overlay: 0.14,
  skeleton: 1.9,
  ambient: 2.0,
} as const;

export const DA_SPRING_CSS = {
  tactile: {
    duration: 220,
    easing:
      'linear(0, 0.0522, 0.1711, 0.3048, 0.45, 0.5823, 0.695, 0.7803, 0.8523, 0.906, 0.9446, 0.9696, 0.9875, 0.9986, 1.0048, 1.0077, 1)',
  },
  snappy: {
    duration: 280,
    easing:
      'linear(0, 0.061, 0.1882, 0.3479, 0.4958, 0.6341, 0.7418, 0.8308, 0.8933, 0.9402, 0.9702, 0.9904, 1.0017, 1.0079, 1.0102, 1.0104, 1)',
  },
  fluid: {
    duration: 420,
    easing:
      'linear(0, 0.0782, 0.2486, 0.4284, 0.5899, 0.7208, 0.8226, 0.8918, 0.9386, 0.9685, 0.9871, 0.997, 1.0019, 1.004, 1.0043, 1.0039, 1)',
  },
  bouncy: {
    duration: 460,
    easing:
      'linear(0, 0.1381, 0.419, 0.6919, 0.9074, 1.0364, 1.0908, 1.0956, 1.0748, 1.0461, 1.0206, 1.0034, 0.9937, 0.9905, 0.9913, 0.9937, 1)',
  },
} as const;

export const REDUCED_MOTION_QUERY = '(prefers-reduced-motion: reduce)';

export function matchesMediaQuery(query: string, defaultValue = false): boolean {
  return globalThis.matchMedia?.(query)?.matches ?? defaultValue;
}

export function prefersReducedMotion(): boolean {
  return matchesMediaQuery(REDUCED_MOTION_QUERY, false);
}

export function preferredScrollBehavior(): ScrollBehavior {
  return prefersReducedMotion() ? 'instant' : 'smooth';
}

export function subscribeMediaQuery(query: string, listen: () => void): () => void {
  const media = globalThis.matchMedia?.(query);
  media?.addEventListener?.('change', listen);
  return () => media?.removeEventListener?.('change', listen);
}

export function useMediaQuery(query: string | undefined, defaultValue = false): boolean {
  const subscribe = useCallback(
    (listen: () => void) => (query ? subscribeMediaQuery(query, listen) : () => {}),
    [query],
  );
  const getSnapshot = useCallback(
    () => (query ? matchesMediaQuery(query, defaultValue) : defaultValue),
    [query, defaultValue],
  );
  return useSyncExternalStore(subscribe, getSnapshot, () => defaultValue);
}

export function usePrefersReducedMotion(): boolean {
  return useMediaQuery(REDUCED_MOTION_QUERY, false);
}

/** 统一管理 Radix 浮层受控/非受控 open 状态，供 AnimatePresence + forceMount 同步退场。 */
export function useControllableOpen({
  open,
  defaultOpen = false,
  onOpenChange,
}: {
  open?: boolean | undefined;
  defaultOpen?: boolean | undefined;
  onOpenChange?: ((open: boolean) => void) | undefined;
}): [boolean, (next: boolean) => void] {
  const [uncontrolled, setUncontrolled] = useState(defaultOpen);
  const isControlled = open !== undefined;
  const current = isControlled ? open : uncontrolled;
  const handleChange = useCallback(
    (next: boolean) => {
      if (!isControlled) setUncontrolled(next);
      onOpenChange?.(next);
    },
    [isControlled, onOpenChange],
  );
  return [current, handleChange];
}

/** 阅读器切篇轻滑入场：仅在已开启阅读器且条目/模式切换时以 snappy 弹簧轻移 10px。 */
export function useReaderTurn<T extends HTMLElement = HTMLDivElement>(
  id: string | null,
  index: number,
  ready: boolean,
  secondary = false,
): RefObject<T | null> {
  const ref = useRef<T | null>(null);
  const previous = useRef({ id, index, secondary });
  const reduced = usePrefersReducedMotion();
  const active = useRef<Animation | null>(null);

  useLayoutEffect(() => {
    const last = previous.current;
    if (!id || reduced) {
      active.current?.cancel();
      active.current = null;
    }
    if (!ready && id && last.id) return;
    previous.current = { id, index, secondary };
    const el = ref.current;
    if (!el?.animate || !id || !last.id || reduced || (last.id === id && last.secondary === secondary)) return;
    if (active.current?.playState === 'running' && (active.current.effect as KeyframeEffect | null)?.target === el) {
      return;
    }
    active.current?.cancel();
    const x = last.id === id ? 0 : last.index >= 0 && index >= 0 && index < last.index ? -10 : 10;
    active.current = el.animate(
      [
        { opacity: 0.72, translate: `${x}px` },
        { opacity: 1, translate: '0px' },
      ],
      {
        duration: DA_SPRING_CSS.snappy.duration,
        easing: DA_SPRING_CSS.snappy.easing,
      },
    );
  }, [id, index, ready, secondary, reduced]);

  useLayoutEffect(() => () => active.current?.cancel(), []);
  return ref;
}

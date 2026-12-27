import { useDrag } from '@use-gesture/react';
import { useCallback, useEffect, useRef, useState } from 'react';
import { clamp } from './format-utils';

interface PanelOptions {
  enabled: boolean;
  label: string;
  storageKey: string;
  min: number;
  max: number;
  initial: () => number;
  defaultWidth: () => number;
  className: string;
}

/** Keep the reading frame mounted and the editor focused. Only a completed drag changes the preference. */
export function useRightPanelResize({
  enabled,
  label,
  storageKey,
  min,
  max,
  initial,
  defaultWidth,
  className,
}: PanelOptions) {
  const [preference, setPreference] = useState(initial);
  const [preview, setPreview] = useState<number | null>(null);
  const drag = useRef<{ start: number; cancel: () => void } | null>(null);
  const bound = (value: number) => Math.round(clamp(value, min, max));
  const width = bound(preview ?? preference);
  const reset = useCallback(() => {
    const current = drag.current;
    drag.current = null;
    current?.cancel();
    setPreview(null);
  }, []);
  const save = (value: number | null) => {
    const next = value === null ? defaultWidth() : bound(value);
    setPreference(next);
    try {
      if (value === null) localStorage.removeItem(storageKey);
      else localStorage.setItem(storageKey, String(next));
    } catch {
      /* Storage can be disabled. */
    }
  };
  const bind = useDrag(
    ({ first, last, event, movement: [dx], cancel, canceled }) => {
      if (canceled) return;
      if (first) drag.current = { start: width, cancel };
      if (!drag.current) return;
      const next = bound(drag.current.start - dx);
      if (!last) {
        setPreview(next);
        return;
      }
      if (event.type !== 'pointercancel' && next !== drag.current.start) save(next);
      drag.current = null;
      setPreview(null);
    },
    { enabled, pointer: { capture: false, keys: false }, preventDefault: true, eventOptions: { passive: false } },
  );
  useEffect(() => {
    if (!enabled) reset();
    if (preview === null) return;
    const escape = (event: KeyboardEvent) => {
      if (event.key !== 'Escape' || !drag.current) return;
      event.preventDefault();
      event.stopPropagation();
      reset();
    };
    window.addEventListener('keydown', escape, true);
    window.addEventListener('blur', reset);
    window.addEventListener('resize', reset);
    return () => {
      window.removeEventListener('keydown', escape, true);
      window.removeEventListener('blur', reset);
      window.removeEventListener('resize', reset);
    };
  }, [enabled, preview !== null, reset]);
  const handle = !enabled ? null : (
    <div
      {...bind()}
      role="separator"
      aria-orientation="vertical"
      aria-label={label}
      aria-valuemin={min}
      aria-valuemax={max}
      aria-valuenow={width}
      aria-valuetext={width + ' 像素'}
      tabIndex={0}
      title="拖动或按方向键调宽，双击恢复默认，Esc 取消拖动"
      onDoubleClick={() => {
        reset();
        save(null);
      }}
      onKeyDown={event => {
        if (drag.current || event.nativeEvent.isComposing || event.altKey || event.ctrlKey || event.metaKey) return;
        const next =
          event.key === 'ArrowLeft'
            ? width + 16
            : event.key === 'ArrowRight'
              ? width - 16
              : event.key === 'Home'
                ? max
                : event.key === 'End'
                  ? min
                  : null;
        if (next === null) return;
        event.preventDefault();
        event.stopPropagation();
        save(next);
      }}
      className={
        className +
        ' z-10 w-2 cursor-col-resize touch-none select-none after:absolute after:inset-y-0 after:inset-x-[3px] after:transition-colors hover:after:bg-da-accent-fg focus-visible:outline-none focus-visible:after:bg-da-accent-fg' +
        (preview !== null ? ' after:bg-da-accent-fg' : '')
      }
    />
  );
  return { width, handle, resizing: preview !== null };
}

import { useCallback, useEffect, useRef, useState } from 'react';

export async function copyText(text: string): Promise<boolean> {
  if (!navigator.clipboard?.writeText) return false;
  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    return false;
  }
}

export function useCopyState(resetMs = 2000) {
  const [state, setState] = useState<'idle' | 'copied' | 'error'>('idle');
  const request = useRef(0);
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);

  useEffect(
    () => () => {
      request.current++;
      if (timer.current !== undefined) clearTimeout(timer.current);
    },
    [],
  );

  const reset = useCallback(() => {
    request.current++;
    if (timer.current !== undefined) clearTimeout(timer.current);
    timer.current = undefined;
    setState('idle');
  }, []);

  const copy = useCallback(
    async (text: string): Promise<boolean> => {
      const id = ++request.current;
      if (timer.current !== undefined) clearTimeout(timer.current);
      const ok = await copyText(text);
      if (request.current !== id) return ok;
      if (ok) {
        setState('copied');
        timer.current = setTimeout(() => {
          timer.current = undefined;
          setState('idle');
        }, resetMs);
      } else {
        setState('error');
      }
      return ok;
    },
    [resetMs],
  );

  return { state, copied: state === 'copied', copy, reset };
}

import { useEffect, useRef, useState } from 'react';

export function useCopy() {
  const [state, setState] = useState<'idle' | 'copied' | 'error'>('idle');
  const request = useRef(0);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(
    () => () => {
      request.current++;
      clearTimeout(timer.current);
    },
    [],
  );

  async function copy(text: string) {
    const id = ++request.current;
    clearTimeout(timer.current);
    try {
      await navigator.clipboard.writeText(text);
      if (request.current !== id) return;
      setState('copied');
      timer.current = setTimeout(() => setState('idle'), 2000);
    } catch {
      if (request.current === id) setState('error');
    }
  }
  return { state, copy };
}

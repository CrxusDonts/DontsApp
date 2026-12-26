import { useFloatingRootContext, useListNavigation } from '@floating-ui/react';
import { useLayoutEffect, useRef, useState } from 'react';

/** Navigation only. The parent owns positioning, DOM focus, opening and confirmation. */
export function useVirtualOptions(
  open: boolean,
  count: number,
  activeIndex: number,
  onChange: (index: number) => void,
) {
  const [floating, setList] = useState<HTMLDivElement | null>(null);
  const listRef = useRef<(HTMLButtonElement | null)[]>([]);
  useLayoutEffect(() => {
    listRef.current.length = count;
  }, [count]);
  const context = useFloatingRootContext({ open, elements: { reference: null, floating } });
  const navigation = useListNavigation(context, {
    enabled: open && activeIndex >= 0,
    listRef,
    virtual: true,
    loop: true,
    activeIndex: activeIndex < 0 ? null : activeIndex,
    onNavigate: index => {
      if (index !== null) onChange(index);
    },
    scrollItemIntoView: { block: 'nearest' },
  });
  return {
    setList,
    optionRef: (index: number) => (node: HTMLButtonElement | null) => {
      listRef.current[index] = node;
    },
    onKeyDown: navigation.reference?.onKeyDown,
  };
}

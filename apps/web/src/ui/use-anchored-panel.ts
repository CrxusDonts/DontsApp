import { panelMiddleware } from '@dontsapp/editor/browser/anchored-panel';
import { autoUpdate, useFloating } from '@floating-ui/react';

/** Measure the actual contents again when a preview loads or a validation message appears. */
export function useAnchoredPanel(
  open: boolean,
  reference?: HTMLElement | null,
  onOpenChange?: (open: boolean) => void,
) {
  return useFloating<HTMLElement>({
    open,
    ...(reference !== undefined && { elements: { reference } }),
    ...(onOpenChange && { onOpenChange }),
    strategy: 'fixed',
    placement: 'bottom-start',
    transform: false,
    middleware: panelMiddleware,
    whileElementsMounted: autoUpdate,
  });
}

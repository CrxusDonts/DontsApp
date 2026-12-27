import { selectionTargetRange, toolbarPanelRect } from '@dontsapp/editor/browser/selection-target';
import { PopoverAnchor, PopoverTrigger } from '@dontsapp/ui/kit/popover';
import { Tooltip } from '@dontsapp/ui/kit/tooltip';
import type { Editor } from '@tiptap/react';
import { type ReactNode, useMemo, useState } from 'react';

/** Keep the trigger and the selected line clear when Radix flips the panel. */
export function SelectionPopoverTrigger({
  editor,
  label,
  children,
}: {
  editor: Editor;
  label: string;
  children: ReactNode;
}) {
  // Radix replaces its implicit trigger anchor when the custom anchor
  // mounts. Re-register the reference with the live button after that swap.
  const [button, setButton] = useState<HTMLButtonElement | null>(null);
  const anchor = useMemo(
    () => ({
      current: button && {
        contextElement: button,
        getBoundingClientRect() {
          const bar = button.closest<HTMLElement>('.selection-toolbar');
          return bar ? toolbarPanelRect(button, bar, selectionTargetRange(editor)) : button.getBoundingClientRect();
        },
      },
    }),
    [button, editor],
  );
  return (
    <>
      <PopoverAnchor virtualRef={anchor} />
      <Tooltip content={label}>
        <PopoverTrigger asChild ref={setButton}>
          {children}
        </PopoverTrigger>
      </Tooltip>
    </>
  );
}

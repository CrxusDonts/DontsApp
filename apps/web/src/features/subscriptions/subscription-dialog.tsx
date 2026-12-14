import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@dontsapp/ui/kit/dialog';
import { Sheet, SheetContent, SheetDescription, SheetTitle } from '@dontsapp/ui/kit/sheet';
import { type ReactNode, useRef } from 'react';
import { useMediaQuery } from '../../ui/use-media-query';

export const UNGROUPED_OPTION = '__ungrouped__';

export function SubscriptionDialog({
  title,
  description,
  children,
  footer,
  onClose,
  busy = false,
}: {
  title: string;
  description?: string | undefined;
  children: ReactNode;
  footer?: ReactNode;
  onClose: () => void;
  busy?: boolean;
}) {
  const desktop = useMediaQuery('(min-width: 768px)', true);
  const previousFocus = useRef(globalThis.document?.activeElement);
  const restoreFocus = (event: Event) => {
    if (previousFocus.current instanceof HTMLElement && previousFocus.current.isConnected) {
      event.preventDefault();
      previousFocus.current.focus({ preventScroll: true });
    }
  };
  const sharedProps = {
    ...(description ? {} : { 'aria-describedby': undefined }),
    showCloseButton: !busy,
    onInteractOutside: (event: Event) => {
      if (busy) event.preventDefault();
    },
    onEscapeKeyDown: (event: KeyboardEvent) => {
      if (busy) event.preventDefault();
    },
    onCloseAutoFocus: restoreFocus,
  };

  if (!desktop) {
    return (
      <Sheet
        open
        onOpenChange={open => {
          if (!open && !busy) onClose();
        }}
      >
        <SheetContent
          side="bottom"
          className="max-h-[min(85dvh,46rem)] pb-[max(1.5rem,env(safe-area-inset-bottom))]"
          {...sharedProps}
        >
          <div className="flex flex-col gap-1.5 pr-10 text-left">
            <SheetTitle>{title}</SheetTitle>
            {description && <SheetDescription>{description}</SheetDescription>}
          </div>
          {children}
          {footer && <DialogFooter>{footer}</DialogFooter>}
        </SheetContent>
      </Sheet>
    );
  }

  return (
    <Dialog
      open
      onOpenChange={open => {
        if (!open && !busy) onClose();
      }}
    >
      <DialogContent {...sharedProps}>
        <DialogHeader>
          <DialogTitle>{title}</DialogTitle>
          {description && <DialogDescription>{description}</DialogDescription>}
        </DialogHeader>
        {children}
        {footer && <DialogFooter>{footer}</DialogFooter>}
      </DialogContent>
    </Dialog>
  );
}

import {
  Dialog,
  useModalReturnFocus,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@dontsapp/ui/kit/dialog';
import { Sheet, SheetContent, SheetDescription, SheetTitle } from '@dontsapp/ui/kit/sheet';
import { type ReactNode, useRef, useState } from 'react';
import { useMediaQuery } from '@dontsapp/ui/kit/motion';

export const UNGROUPED_OPTION = '__ungrouped__';

export function SubscriptionDialog({
  title,
  description,
  children,
  footer,
  onClose,
  onBack,
  busy = false,
}: {
  title: string;
  description?: string | undefined;
  children: ReactNode;
  footer?: ReactNode;
  onClose: () => void;
  onBack?: (() => void) | undefined;
  busy?: boolean;
}) {
  const desktop = useMediaQuery('(min-width: 768px)', true);
  const focus = useModalReturnFocus('[data-subscription-menu]');
  const [open, setOpen] = useState(true);
  const closing = useRef(false);
  const changeOpen = (next: boolean) => {
    if (next || busy || closing.current) return;
    if (onBack) return onBack();
    closing.current = true;
    setOpen(false);
  };
  const restoreFocus = (event: Event) => {
    focus.restore(event);
    if (closing.current) {
      closing.current = false;
      onClose();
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
    onOpenAutoFocus: focus.remember,
    onCloseAutoFocus: restoreFocus,
  };

  if (!desktop) {
    return (
      <Sheet open={open} onOpenChange={changeOpen}>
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
    <Dialog open={open} onOpenChange={changeOpen}>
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

import { Dialog, DialogContent, DialogDescription, DialogTitle } from '@dontsapp/ui/kit/dialog';
import { type ReactNode, useRef } from 'react';

export const subscriptionFieldClass =
  'min-h-10 min-w-0 w-full box-border rounded-da-ribbon border border-da-hairline bg-da-canvas px-3 py-2 font-inherit text-sm text-da-ink focus-visible:outline-2 focus-visible:outline-da-amber';

export function SubscriptionDialog({
  title,
  description,
  children,
  onClose,
  busy = false,
}: {
  title: string;
  description?: string | undefined;
  children: ReactNode;
  onClose: () => void;
  busy?: boolean;
}) {
  const previousFocus = useRef(globalThis.document?.activeElement);
  return (
    <Dialog
      open
      onOpenChange={open => {
        if (!open && !busy) onClose();
      }}
    >
      <DialogContent
        {...(description ? {} : { 'aria-describedby': undefined })}
        className="max-md:inset-x-0 max-md:top-auto max-md:bottom-0 max-md:max-h-[min(85dvh,46rem)] max-md:w-full max-md:max-w-none max-md:translate-x-0 max-md:translate-y-0 max-md:rounded-b-none max-md:pb-[max(1.5rem,env(safe-area-inset-bottom))]"
        showCloseButton={!busy}
        onInteractOutside={event => {
          if (busy) event.preventDefault();
        }}
        onEscapeKeyDown={event => {
          if (busy) event.preventDefault();
        }}
        onCloseAutoFocus={event => {
          if (previousFocus.current instanceof HTMLElement && previousFocus.current.isConnected) {
            event.preventDefault();
            previousFocus.current.focus({ preventScroll: true });
          }
        }}
      >
        <DialogTitle>{title}</DialogTitle>
        {description && <DialogDescription>{description}</DialogDescription>}
        {children}
      </DialogContent>
    </Dialog>
  );
}

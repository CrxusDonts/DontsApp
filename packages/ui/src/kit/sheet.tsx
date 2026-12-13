import { X } from 'lucide-react';
import { Dialog as SheetPrimitive } from 'radix-ui';
import type * as React from 'react';
import { IconButton } from './button';
import { cn } from './cn';
import { DialogOverlay } from './dialog';

export function Sheet(props: React.ComponentProps<typeof SheetPrimitive.Root>) {
  return <SheetPrimitive.Root data-slot="sheet" {...props} />;
}

export function SheetTrigger({ className, asChild, ...props }: React.ComponentProps<typeof SheetPrimitive.Trigger>) {
  return (
    <SheetPrimitive.Trigger
      data-slot="sheet-trigger"
      asChild={asChild}
      className={cn(!asChild && 'pointer-coarse:min-h-11', className)}
      {...props}
    />
  );
}

export function SheetClose({ className, asChild, ...props }: React.ComponentProps<typeof SheetPrimitive.Close>) {
  return (
    <SheetPrimitive.Close
      data-slot="sheet-close"
      asChild={asChild}
      className={cn(!asChild && 'pointer-coarse:min-h-11', className)}
      {...props}
    />
  );
}

const sides = {
  left: 'inset-y-0 left-0 w-[min(86vw,320px)] rounded-r-da-hero-panel border-l-0',
  right: 'inset-y-0 right-0 w-[min(92vw,380px)] rounded-l-da-hero-panel border-r-0',
  bottom: 'inset-x-0 bottom-0 max-h-[85dvh] rounded-t-da-hero-panel border-b-0 pt-3',
} as const;

export function SheetContent({
  className,
  children,
  side,
  showCloseButton = true,
  ...props
}: React.ComponentProps<typeof SheetPrimitive.Content> & {
  side: keyof typeof sides;
  showCloseButton?: boolean;
}) {
  return (
    <SheetPrimitive.Portal>
      <DialogOverlay data-slot="sheet-overlay" />
      <SheetPrimitive.Content
        data-slot="sheet-content"
        data-side={side}
        className={cn(
          'da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] fixed z-50 flex flex-col gap-4 overflow-y-auto p-6 font-da-ui text-[13px] text-da-ink outline-none',
          sides[side],
          className,
        )}
        {...props}
      >
        {side === 'bottom' ? (
          <span
            aria-hidden="true"
            data-slot="sheet-grabber"
            className="mx-auto -mt-0.5 mb-0.5 block h-[5px] w-9 shrink-0 rounded-full bg-da-ink-3/70"
          />
        ) : null}
        {children}
        {showCloseButton && (
          <SheetClose asChild>
            <IconButton
              label="关闭"
              variant="glass"
              size="md"
              icon={<X aria-hidden="true" />}
              className="absolute right-3.5 top-3.5"
            />
          </SheetClose>
        )}
      </SheetPrimitive.Content>
    </SheetPrimitive.Portal>
  );
}

export function SheetTitle({ className, ...props }: React.ComponentProps<typeof SheetPrimitive.Title>) {
  return (
    <SheetPrimitive.Title
      data-slot="sheet-title"
      className={cn('m-0 pr-10 text-[17px] font-semibold tracking-[-0.01em] text-da-ink', className)}
      {...props}
    />
  );
}

export function SheetDescription({ className, ...props }: React.ComponentProps<typeof SheetPrimitive.Description>) {
  return (
    <SheetPrimitive.Description
      data-slot="sheet-description"
      className={cn('m-0 text-da-ink-2', className)}
      {...props}
    />
  );
}

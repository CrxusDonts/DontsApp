import { Popover as PopoverPrimitive } from 'radix-ui';
import type * as React from 'react';
import { cn } from './cn';

export function Popover(props: React.ComponentProps<typeof PopoverPrimitive.Root>) {
  return <PopoverPrimitive.Root data-slot="popover" {...props} />;
}

export function PopoverTrigger({
  className,
  asChild,
  ...props
}: React.ComponentProps<typeof PopoverPrimitive.Trigger>) {
  return (
    <PopoverPrimitive.Trigger
      data-slot="popover-trigger"
      asChild={asChild}
      className={cn(!asChild && 'pointer-coarse:min-h-11', className)}
      {...props}
    />
  );
}

export function PopoverContent({
  className,
  align = 'center',
  sideOffset = 6,
  portalContainer,
  onKeyDownCapture,
  onEscapeKeyDown,
  ...props
}: React.ComponentProps<typeof PopoverPrimitive.Content> & {
  portalContainer?: HTMLElement | null | undefined;
}) {
  return (
    <PopoverPrimitive.Portal container={portalContainer ?? undefined}>
      <PopoverPrimitive.Content
        data-slot="popover-content"
        align={align}
        sideOffset={sideOffset}
        onKeyDownCapture={event => {
          if (event.nativeEvent.isComposing) {
            event.stopPropagation();
            return;
          }
          onKeyDownCapture?.(event);
        }}
        onEscapeKeyDown={event => {
          if (event.isComposing) event.preventDefault();
          onEscapeKeyDown?.(event);
        }}
        className={cn(
          'da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] z-50 w-72 max-w-[calc(100vw-2rem)] max-h-(--radix-popover-content-available-height) overflow-y-auto rounded-da-panel p-2 font-da-ui text-[13px] text-da-ink outline-none',
          'data-[state=open]:animate-[da-overlay-in_var(--da-dur-overlay)_var(--da-ease-out)]',
          className,
        )}
        {...props}
      />
    </PopoverPrimitive.Portal>
  );
}

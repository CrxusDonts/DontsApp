import { cn } from '@dontsapp/ui/kit/cn';
import { HoverCard as HoverCardPrimitive } from 'radix-ui';
import type * as React from 'react';

function HoverCard({
  openDelay = 200,
  closeDelay = 120,
  ...props
}: React.ComponentProps<typeof HoverCardPrimitive.Root>) {
  return <HoverCardPrimitive.Root data-slot="hover-card" openDelay={openDelay} closeDelay={closeDelay} {...props} />;
}

function HoverCardTrigger(props: React.ComponentProps<typeof HoverCardPrimitive.Trigger>) {
  return <HoverCardPrimitive.Trigger data-slot="hover-card-trigger" {...props} />;
}

function HoverCardContent({
  className,
  align = 'center',
  sideOffset = 6,
  ...props
}: React.ComponentProps<typeof HoverCardPrimitive.Content>) {
  return (
    <HoverCardPrimitive.Portal>
      <HoverCardPrimitive.Content
        data-slot="hover-card-content"
        align={align}
        sideOffset={sideOffset}
        className={cn(
          'designme-agent da-glass-chrome [--da-elevation:var(--da-shadow-overlay)]',
          'z-50 w-72 origin-(--radix-hover-card-content-transform-origin) rounded-da-panel p-4 font-da-ui text-da-ink outline-none motion-safe:data-[state=open]:animate-[da-overlay-in_var(--da-dur-overlay)_var(--da-ease-out)]',
          className,
        )}
        {...props}
      />
    </HoverCardPrimitive.Portal>
  );
}

export { HoverCard, HoverCardContent, HoverCardTrigger };

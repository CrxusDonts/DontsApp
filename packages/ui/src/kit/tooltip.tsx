import { Tooltip as TooltipPrimitive } from 'radix-ui';
import type * as React from 'react';
import { useRef, useState } from 'react';
import { cn } from './cn';
import { Kbd } from './kbd';

export function TooltipProvider({
  delayDuration = 400,
  ...props
}: React.ComponentProps<typeof TooltipPrimitive.Provider>) {
  return <TooltipPrimitive.Provider data-slot="tooltip-provider" delayDuration={delayDuration} {...props} />;
}

export function Tooltip({
  content,
  shortcut,
  children,
  side = 'top',
  delay,
  disabled = false,
  shouldOpen,
  className,
}: {
  content: React.ReactNode;
  shortcut?: string;
  children: React.ReactElement;
  side?: 'top' | 'right' | 'bottom' | 'left';
  delay?: number;
  disabled?: boolean;
  shouldOpen?: () => boolean;
  className?: string;
}) {
  const [open, setOpen] = useState(false);
  const predicate = useRef(shouldOpen);
  predicate.current = shouldOpen;
  return (
    <TooltipPrimitive.Root
      data-slot="tooltip"
      delayDuration={delay}
      open={open && !disabled}
      onOpenChange={next => setOpen(next && !disabled && (predicate.current?.() ?? true))}
    >
      <TooltipPrimitive.Trigger asChild data-slot="tooltip-trigger">
        {children}
      </TooltipPrimitive.Trigger>
      <TooltipPrimitive.Portal>
        <TooltipPrimitive.Content
          data-slot="tooltip-content"
          side={side}
          sideOffset={6}
          className={cn(
            'z-50 flex max-w-[calc(100vw-2rem)] items-center gap-2 rounded-full border border-transparent bg-da-float-bg px-3 py-1 font-da-ui text-[12px] font-medium text-da-float-fg shadow-da-overlay dark:border-da-rim-flat forced-colors:border-current data-[state=delayed-open]:animate-[da-overlay-in_var(--da-dur-overlay)_var(--da-ease-out)]',
            className,
          )}
        >
          {content}
          {shortcut && <Kbd className="border-0 bg-da-float-fg/15 text-da-float-fg/90">{shortcut}</Kbd>}
        </TooltipPrimitive.Content>
      </TooltipPrimitive.Portal>
    </TooltipPrimitive.Root>
  );
}

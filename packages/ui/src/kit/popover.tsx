import { AnimatePresence, motion } from 'motion/react';
import { Popover as PopoverPrimitive } from 'radix-ui';
import * as React from 'react';
import { cn } from './cn';
import { DA_DURATIONS, DA_SPRINGS, useControllableOpen, usePrefersReducedMotion } from './motion';

type PopoverContextValue = { open: boolean };
const PopoverContext = React.createContext<PopoverContextValue>({ open: false });

export function Popover({
  open: openProp,
  defaultOpen,
  onOpenChange,
  ...props
}: React.ComponentProps<typeof PopoverPrimitive.Root>) {
  const [open, handleOpenChange] = useControllableOpen({ open: openProp, defaultOpen, onOpenChange });
  return (
    <PopoverContext.Provider value={{ open }}>
      <PopoverPrimitive.Root data-slot="popover" open={open} onOpenChange={handleOpenChange} {...props} />
    </PopoverContext.Provider>
  );
}

export const PopoverAnchor = PopoverPrimitive.Anchor;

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

const PopoverContentSurface = React.forwardRef<
  HTMLDivElement,
  { className?: string | undefined; children: React.ReactNode }
>(function PopoverContentSurface({ className, children, ...radixProps }, ref) {
  const { open } = React.useContext(PopoverContext);
  const reduced = usePrefersReducedMotion();
  return (
    <motion.div
      ref={ref}
      {...radixProps}
      data-slot="popover-content"
      inert={!open || undefined}
      aria-hidden={!open || undefined}
      initial={reduced ? false : { opacity: 0, scale: 0.97, y: 4 }}
      animate={{ opacity: 1, scale: 1, y: 0 }}
      {...(reduced
        ? {}
        : { exit: { opacity: 0, scale: 0.98, y: 2, transition: { duration: DA_DURATIONS.fast, ease: 'easeIn' } } })}
      transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
      className={cn(
        'da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] z-50 w-72 max-w-[calc(100vw-2rem)] max-h-(--radix-popover-content-available-height) origin-(--radix-popover-content-transform-origin) overflow-y-auto rounded-da-panel p-2 font-da-ui text-[13px] text-da-ink outline-none',
        !open && 'pointer-events-none',
        className,
      )}
    >
      {children}
    </motion.div>
  );
});

export function PopoverContent({
  className,
  align = 'center',
  sideOffset = 6,
  portalContainer,
  onKeyDownCapture,
  onEscapeKeyDown,
  children,
  ...props
}: React.ComponentProps<typeof PopoverPrimitive.Content> & {
  portalContainer?: HTMLElement | null | undefined;
}) {
  const { open } = React.useContext(PopoverContext);
  const reduced = usePrefersReducedMotion();

  if (reduced && !open) return null;

  return (
    <AnimatePresence>
      {open ? (
        <PopoverPrimitive.Portal forceMount container={portalContainer ?? undefined}>
          <PopoverPrimitive.Content
            forceMount
            asChild
            align={align}
            collisionPadding={12}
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
            {...props}
          >
            <PopoverContentSurface className={className}>{children}</PopoverContentSurface>
          </PopoverPrimitive.Content>
        </PopoverPrimitive.Portal>
      ) : null}
    </AnimatePresence>
  );
}

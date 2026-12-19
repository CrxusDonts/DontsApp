import { cn } from '@dontsapp/ui/kit/cn';
import { DA_DURATIONS, DA_SPRINGS, useControllableOpen, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { AnimatePresence, motion } from 'motion/react';
import { HoverCard as HoverCardPrimitive } from 'radix-ui';
import * as React from 'react';

const HoverCardContext = React.createContext<{ open: boolean }>({ open: false });

function HoverCard({
  open: openProp,
  defaultOpen,
  onOpenChange,
  openDelay = 200,
  closeDelay = 120,
  ...props
}: React.ComponentProps<typeof HoverCardPrimitive.Root>) {
  const [open, handleOpenChange] = useControllableOpen({ open: openProp, defaultOpen, onOpenChange });
  return (
    <HoverCardContext.Provider value={{ open }}>
      <HoverCardPrimitive.Root
        data-slot="hover-card"
        open={open}
        onOpenChange={handleOpenChange}
        openDelay={openDelay}
        closeDelay={closeDelay}
        {...props}
      />
    </HoverCardContext.Provider>
  );
}

function HoverCardTrigger(props: React.ComponentProps<typeof HoverCardPrimitive.Trigger>) {
  return <HoverCardPrimitive.Trigger data-slot="hover-card-trigger" {...props} />;
}

const HoverCardSurface = React.forwardRef<
  HTMLDivElement,
  { className?: string | undefined; children: React.ReactNode }
>(function HoverCardSurface({ className, children, ...radixProps }, ref) {
  const { open } = React.useContext(HoverCardContext);
  const reduced = usePrefersReducedMotion();
  return (
    <motion.div
      ref={ref}
      {...radixProps}
      data-slot="hover-card-content"
      inert={!open || undefined}
      aria-hidden={!open || undefined}
      initial={reduced ? false : { opacity: 0, scale: 0.97, y: 4 }}
      animate={{ opacity: 1, scale: 1, y: 0 }}
      {...(reduced
        ? {}
        : { exit: { opacity: 0, scale: 0.98, y: 2, transition: { duration: DA_DURATIONS.fast, ease: 'easeIn' } } })}
      transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
      className={cn(
        'designme-agent da-glass-chrome [--da-elevation:var(--da-shadow-overlay)]',
        'z-50 w-72 origin-(--radix-hover-card-content-transform-origin) rounded-da-panel p-4 font-da-ui text-da-ink outline-none',
        !open && 'pointer-events-none',
        className,
      )}
    >
      {children}
    </motion.div>
  );
});

function HoverCardContent({
  className,
  align = 'center',
  sideOffset = 6,
  children,
  ...props
}: React.ComponentProps<typeof HoverCardPrimitive.Content>) {
  const { open } = React.useContext(HoverCardContext);
  const reduced = usePrefersReducedMotion();
  if (reduced && !open) return null;

  return (
    <AnimatePresence>
      {open ? (
        <HoverCardPrimitive.Portal forceMount>
          <HoverCardPrimitive.Content forceMount asChild align={align} sideOffset={sideOffset} {...props}>
            <HoverCardSurface className={className}>{children}</HoverCardSurface>
          </HoverCardPrimitive.Content>
        </HoverCardPrimitive.Portal>
      ) : null}
    </AnimatePresence>
  );
}

export { HoverCard, HoverCardContent, HoverCardTrigger };

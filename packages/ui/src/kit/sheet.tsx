import { X } from 'lucide-react';
import { AnimatePresence, motion, type PanInfo, useDragControls, useMotionValue } from 'motion/react';
import { Dialog as SheetPrimitive } from 'radix-ui';
import * as React from 'react';
import { IconButton } from './button';
import { cn } from './cn';
import { DialogOverlay } from './dialog';
import { useModalPresence } from './modal-presence';
import { DA_DURATIONS, DA_SPRINGS, useControllableOpen, usePrefersReducedMotion } from './motion';

type SheetContextValue = { open: boolean; close: () => void };
const SheetContext = React.createContext<SheetContextValue>({ open: false, close: () => {} });

export function Sheet({
  open: openProp,
  defaultOpen,
  onOpenChange,
  ...props
}: React.ComponentProps<typeof SheetPrimitive.Root>) {
  const [open, handleOpenChange] = useControllableOpen({ open: openProp, defaultOpen, onOpenChange });
  const close = React.useCallback(() => handleOpenChange(false), [handleOpenChange]);

  return (
    <SheetContext.Provider value={{ open, close }}>
      <SheetPrimitive.Root data-slot="sheet" open={open} onOpenChange={handleOpenChange} {...props} />
    </SheetContext.Provider>
  );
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

const hiddenOffsets = {
  left: { x: '-100%', y: 0 },
  right: { x: '100%', y: 0 },
  bottom: { x: 0, y: '100%' },
} as const;

function SheetPortalBody({
  className,
  children,
  side,
  showCloseButton = true,
  inert,
  ...props
}: React.ComponentProps<typeof SheetPrimitive.Content> & {
  side: keyof typeof sides;
  showCloseButton?: boolean;
}) {
  const { open, close } = React.useContext(SheetContext);
  const reduced = usePrefersReducedMotion();
  const contentRef = React.useRef<HTMLDivElement>(null);

  const dragControls = useDragControls();
  const dragY = useMotionValue(0);
  const hidden = hiddenOffsets[side];

  const handleDragEnd = (event: MouseEvent | TouchEvent | PointerEvent, info: PanInfo) => {
    // Preserve direct manipulation when motion is reduced, without inertia.
    if (reduced) dragY.jump(0);
    if (event.type === 'pointercancel') return;
    const height = contentRef.current?.getBoundingClientRect().height ?? 0;
    if (info.offset.y > 96 || (height > 0 && info.offset.y > height * 0.35) || info.velocity.y > 400) {
      close();
    }
  };

  return (
    <SheetPrimitive.Portal forceMount>
      <DialogOverlay data-slot="sheet-overlay" />
      <SheetPrimitive.Content forceMount asChild {...props}>
        <motion.div
          ref={contentRef}
          data-slot="sheet-content"
          data-side={side}
          inert={!open || inert || undefined}
          initial={reduced ? false : hidden}
          animate={{ x: 0, y: 0 }}
          {...(reduced
            ? {}
            : {
                exit: {
                  ...hidden,
                  transition: { ...DA_SPRINGS.fluid, opacity: { duration: DA_DURATIONS.overlay } },
                },
              })}
          transition={reduced ? { duration: 0 } : DA_SPRINGS.fluid}
          {...(side === 'bottom'
            ? {
                drag: 'y' as const,
                dragControls,
                dragListener: false,
                style: { y: dragY },
                dragConstraints: { top: 0 },
                dragElastic: { top: 0.08, bottom: 0.4 },
                dragSnapToOrigin: true,
                onDragEnd: handleDragEnd,
              }
            : {})}
          className={cn(
            'da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] fixed z-50 flex flex-col gap-4 overflow-y-auto p-6 font-da-ui text-[13px] text-da-ink outline-none',
            sides[side],
            !open && 'pointer-events-none',
            className,
          )}
        >
          {side === 'bottom' ? (
            <span
              aria-hidden="true"
              data-slot="sheet-grabber"
              onPointerDown={event => {
                if (event.isPrimary && event.button === 0) dragControls.start(event);
              }}
              className="relative mx-auto -mt-0.5 mb-0.5 block h-[5px] w-9 shrink-0 touch-none rounded-full bg-da-ink-3/70 after:absolute after:-inset-x-6 after:-inset-y-3 after:touch-none"
            />
          ) : null}
          {children}
          {showCloseButton && (
            <SheetClose asChild>
              <IconButton
                label="关闭"
                size="md"
                icon={<X aria-hidden="true" />}
                className="absolute right-3.5 top-3.5"
              />
            </SheetClose>
          )}
        </motion.div>
      </SheetPrimitive.Content>
    </SheetPrimitive.Portal>
  );
}

export function SheetContent(
  props: React.ComponentProps<typeof SheetPrimitive.Content> & {
    side: keyof typeof sides;
    showCloseButton?: boolean;
  },
) {
  const { open } = React.useContext(SheetContext);
  const { mounted, generation, onCloseAutoFocus, onExitComplete } = useModalPresence(open, props.onCloseAutoFocus);
  if (!mounted) return null;

  return (
    <AnimatePresence key={generation} onExitComplete={onExitComplete}>
      {open ? <SheetPortalBody {...props} onCloseAutoFocus={onCloseAutoFocus} /> : null}
    </AnimatePresence>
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

import { CheckIcon, ChevronDownIcon, ChevronUpIcon } from 'lucide-react';
import { AnimatePresence, motion } from 'motion/react';
import { Select as SelectPrimitive } from 'radix-ui';
import * as React from 'react';
import { cn } from './cn';
import { DA_DURATIONS, DA_SPRINGS, useControllableOpen, usePrefersReducedMotion } from './motion';

type SelectContextValue = { open: boolean };
const SelectContext = React.createContext<SelectContextValue>({ open: false });

function Select({
  open: openProp,
  defaultOpen,
  onOpenChange,
  ...props
}: React.ComponentProps<typeof SelectPrimitive.Root>) {
  const [open, handleOpenChange] = useControllableOpen({ open: openProp, defaultOpen, onOpenChange });
  return (
    <SelectContext.Provider value={{ open }}>
      <SelectPrimitive.Root data-slot="select" open={open} onOpenChange={handleOpenChange} {...props} />
    </SelectContext.Provider>
  );
}

function SelectGroup({ ...props }: React.ComponentProps<typeof SelectPrimitive.Group>) {
  return <SelectPrimitive.Group data-slot="select-group" {...props} />;
}

function SelectValue({ ...props }: React.ComponentProps<typeof SelectPrimitive.Value>) {
  return <SelectPrimitive.Value data-slot="select-value" {...props} />;
}

function SelectTrigger({
  className,
  size = 'default',
  children,
  onKeyDownCapture,
  ...props
}: React.ComponentProps<typeof SelectPrimitive.Trigger> & {
  size?: 'sm' | 'default';
}) {
  return (
    <SelectPrimitive.Trigger
      data-slot="select-trigger"
      onKeyDownCapture={event => {
        if (event.nativeEvent.isComposing) {
          event.stopPropagation();
          return;
        }
        onKeyDownCapture?.(event);
      }}
      data-size={size}
      className={cn(
        'flex h-9 w-fit items-center justify-between gap-2 whitespace-nowrap rounded-full border border-da-field-border bg-da-field-bg px-3.5 text-[13px] text-da-ink outline-none focus-visible:outline-hidden data-[size=sm]:h-7 data-[size=sm]:px-3 data-[size=sm]:text-[12px]',
        'transition-[color,background-color,box-shadow,border-color] duration-(--da-dur-fast) hover:border-da-line-strong focus-visible:border-da-amber focus-visible:bg-da-glass-solid focus-visible:ring-[3px] focus-visible:ring-da-ring aria-invalid:border-da-danger',
        'disabled:cursor-not-allowed disabled:opacity-50 data-[placeholder]:text-da-ink-2 pointer-coarse:min-h-11',
        "*:data-[slot=select-value]:line-clamp-1 *:data-[slot=select-value]:flex *:data-[slot=select-value]:items-center *:data-[slot=select-value]:gap-2 [&_svg]:pointer-events-none [&_svg]:shrink-0 [&_svg:not([class*='size-'])]:size-4 [&_svg:not([class*='text-'])]:text-da-ink-2",
        className,
      )}
      {...props}
    >
      {children}
      <SelectPrimitive.Icon asChild>
        <ChevronDownIcon className="size-4 text-da-ink-3" aria-hidden="true" />
      </SelectPrimitive.Icon>
    </SelectPrimitive.Trigger>
  );
}

const SelectContentSurface = React.forwardRef<
  HTMLDivElement,
  {
    position: 'item-aligned' | 'popper';
    className?: string | undefined;
    children: React.ReactNode;
  }
>(function SelectContentSurface({ position, className, children, ...radixProps }, ref) {
  const { open } = React.useContext(SelectContext);
  const reduced = usePrefersReducedMotion();
  return (
    <motion.div
      ref={ref}
      {...radixProps}
      data-slot="select-content"
      inert={!open || undefined}
      aria-hidden={!open || undefined}
      initial={reduced ? false : { opacity: 0, scale: 0.97, y: 4 }}
      animate={{ opacity: 1, scale: 1, y: 0 }}
      {...(reduced
        ? {}
        : { exit: { opacity: 0, scale: 0.98, y: 2, transition: { duration: DA_DURATIONS.fast, ease: 'easeIn' } } })}
      transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
      className={cn(
        'da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] relative z-50 max-h-(--radix-select-content-available-height) min-w-[8rem] max-w-[calc(100vw-1rem)] origin-(--radix-select-content-transform-origin) overflow-x-hidden overflow-y-auto rounded-da-panel p-1.5 text-da-ink',
        position === 'popper' &&
          'data-[side=bottom]:translate-y-1 data-[side=left]:-translate-x-1 data-[side=right]:translate-x-1 data-[side=top]:-translate-y-1',
        !open && 'pointer-events-none',
        className,
      )}
    >
      {children}
    </motion.div>
  );
});

function SelectContent({
  className,
  children,
  position = 'popper',
  align = 'center',
  collisionPadding = 8,
  sticky = 'always',
  container,
  onKeyDownCapture,
  onEscapeKeyDown,
  ...props
}: React.ComponentProps<typeof SelectPrimitive.Content> & {
  container?: React.ComponentProps<typeof SelectPrimitive.Portal>['container'];
}) {
  const { open } = React.useContext(SelectContext);
  const reduced = usePrefersReducedMotion();
  const [exiting, setExiting] = React.useState(false);
  const prevOpen = React.useRef(open);

  if (prevOpen.current !== open) {
    prevOpen.current = open;
    if (!open && !reduced) setExiting(true);
    else if (open) setExiting(false);
  }
  if (reduced && exiting) setExiting(false);

  const viewportContent = (
    <>
      <SelectScrollUpButton />
      <SelectPrimitive.Viewport
        data-slot="select-viewport"
        className={cn(
          'max-w-full p-0',
          position === 'popper' &&
            'h-[var(--radix-select-trigger-height)] w-full min-w-[var(--radix-select-trigger-width)] scroll-my-1',
        )}
      >
        {children}
      </SelectPrimitive.Viewport>
      <SelectScrollDownButton />
    </>
  );

  return (
    <SelectPrimitive.Portal container={container}>
      {open || exiting ? (
        <AnimatePresence onExitComplete={() => setExiting(false)}>
          {open ? (
            <SelectPrimitive.Content
              forceMount
              asChild
              position={position}
              align={align}
              collisionPadding={collisionPadding}
              sticky={sticky}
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
              <SelectContentSurface position={position} className={className}>
                {viewportContent}
              </SelectContentSurface>
            </SelectPrimitive.Content>
          ) : null}
        </AnimatePresence>
      ) : (
        <SelectPrimitive.Content
          data-slot="select-content"
          position={position}
          align={align}
          collisionPadding={collisionPadding}
          sticky={sticky}
          className={cn(
            'da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] relative z-50 max-h-(--radix-select-content-available-height) min-w-[8rem] max-w-[calc(100vw-1rem)] origin-(--radix-select-content-transform-origin) overflow-x-hidden overflow-y-auto rounded-da-panel p-1.5 text-da-ink',
            className,
          )}
          {...props}
        >
          {viewportContent}
        </SelectPrimitive.Content>
      )}
    </SelectPrimitive.Portal>
  );
}

function SelectLabel({ className, ...props }: React.ComponentProps<typeof SelectPrimitive.Label>) {
  return (
    <SelectPrimitive.Label
      data-slot="select-label"
      className={cn('px-2.5 py-1.5 text-xs font-semibold text-da-ink-2', className)}
      {...props}
    />
  );
}

function SelectItem({ className, children, ...props }: React.ComponentProps<typeof SelectPrimitive.Item>) {
  return (
    <SelectPrimitive.Item
      data-slot="select-item"
      className={cn(
        "relative flex w-full min-w-0 cursor-default items-center gap-2 rounded-da-ribbon py-1.5 pr-8 pl-2.5 text-[13px] [overflow-wrap:anywhere] pointer-coarse:min-h-11 outline-none focus:outline-hidden select-none focus:bg-da-well focus:text-da-ink data-[highlighted]:bg-da-well data-[highlighted]:text-da-ink data-[disabled]:pointer-events-none data-[disabled]:opacity-50 [&_svg]:pointer-events-none [&_svg]:shrink-0 [&_svg:not([class*='size-'])]:size-4 [&_svg:not([class*='text-'])]:text-da-ink-2 *:[span]:last:flex *:[span]:last:items-center *:[span]:last:gap-2",
        className,
      )}
      {...props}
    >
      <span data-slot="select-item-indicator" className="absolute right-2 flex size-3.5 items-center justify-center">
        <SelectPrimitive.ItemIndicator>
          <CheckIcon className="size-4 text-da-amber" aria-hidden="true" />
        </SelectPrimitive.ItemIndicator>
      </span>
      <SelectPrimitive.ItemText>{children}</SelectPrimitive.ItemText>
    </SelectPrimitive.Item>
  );
}

function SelectSeparator({ className, ...props }: React.ComponentProps<typeof SelectPrimitive.Separator>) {
  return (
    <SelectPrimitive.Separator
      data-slot="select-separator"
      className={cn('pointer-events-none -mx-1 my-1 h-[0.5px] bg-da-hairline', className)}
      {...props}
    />
  );
}

function SelectScrollUpButton({ className, ...props }: React.ComponentProps<typeof SelectPrimitive.ScrollUpButton>) {
  return (
    <SelectPrimitive.ScrollUpButton
      data-slot="select-scroll-up-button"
      className={cn('flex cursor-default items-center justify-center py-1 pointer-coarse:min-h-11', className)}
      {...props}
    >
      <ChevronUpIcon className="size-4 text-da-ink-2" aria-hidden="true" />
    </SelectPrimitive.ScrollUpButton>
  );
}

function SelectScrollDownButton({
  className,
  ...props
}: React.ComponentProps<typeof SelectPrimitive.ScrollDownButton>) {
  return (
    <SelectPrimitive.ScrollDownButton
      data-slot="select-scroll-down-button"
      className={cn('flex cursor-default items-center justify-center py-1 pointer-coarse:min-h-11', className)}
      {...props}
    >
      <ChevronDownIcon className="size-4 text-da-ink-2" aria-hidden="true" />
    </SelectPrimitive.ScrollDownButton>
  );
}

export {
  Select,
  SelectContent,
  SelectGroup,
  SelectItem,
  SelectLabel,
  SelectScrollDownButton,
  SelectScrollUpButton,
  SelectSeparator,
  SelectTrigger,
  SelectValue,
};

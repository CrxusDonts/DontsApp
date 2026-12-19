import { AnimatePresence, motion } from 'motion/react';
import { ContextMenu as MenuPrimitive } from 'radix-ui';
import * as React from 'react';
import { cn } from './cn';
import { DA_DURATIONS, DA_SPRINGS, useControllableOpen, usePrefersReducedMotion } from './motion';

type ContextMenuContextValue = { open: boolean };
const ContextMenuContext = React.createContext<ContextMenuContextValue>({ open: false });

export function ContextMenu({ onOpenChange, ...props }: React.ComponentProps<typeof MenuPrimitive.Root>) {
  const [open, handleOpenChange] = useControllableOpen({ onOpenChange });
  return (
    <ContextMenuContext.Provider value={{ open }}>
      <MenuPrimitive.Root data-slot="context-menu" onOpenChange={handleOpenChange} {...props} />
    </ContextMenuContext.Provider>
  );
}

export function ContextMenuTrigger({
  className,
  asChild,
  ...props
}: React.ComponentProps<typeof MenuPrimitive.Trigger>) {
  return (
    <MenuPrimitive.Trigger
      data-slot="context-menu-trigger"
      asChild={asChild}
      className={cn(!asChild && 'pointer-coarse:min-h-11', className)}
      {...props}
    />
  );
}

const ContextMenuSurface = React.forwardRef<
  HTMLDivElement,
  { className?: string | undefined; children: React.ReactNode }
>(function ContextMenuSurface({ className, children, ...radixProps }, ref) {
  const { open } = React.useContext(ContextMenuContext);
  const reduced = usePrefersReducedMotion();
  return (
    <motion.div
      ref={ref}
      {...radixProps}
      data-slot="context-menu-content"
      inert={!open || undefined}
      aria-hidden={!open || undefined}
      initial={reduced ? false : { opacity: 0, scale: 0.97, y: 4 }}
      animate={{ opacity: 1, scale: 1, y: 0 }}
      {...(reduced
        ? {}
        : { exit: { opacity: 0, scale: 0.98, y: 2, transition: { duration: DA_DURATIONS.fast, ease: 'easeIn' } } })}
      transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
      className={cn(
        'da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] z-50 min-w-[190px] max-h-(--radix-context-menu-content-available-height) origin-(--radix-context-menu-content-transform-origin) overflow-y-auto rounded-da-panel p-1.5 font-da-ui text-da-ink outline-none',
        !open && 'pointer-events-none',
        className,
      )}
    >
      {children}
    </motion.div>
  );
});

export function ContextMenuContent({
  className,
  onEscapeKeyDown,
  onFocusCapture,
  onKeyDownCapture,
  children,
  ...props
}: React.ComponentProps<typeof MenuPrimitive.Content>) {
  const { open } = React.useContext(ContextMenuContext);
  const reduced = usePrefersReducedMotion();

  if (reduced && !open) return null;

  return (
    <AnimatePresence>
      {open ? (
        <MenuPrimitive.Portal forceMount>
          <MenuPrimitive.Content
            forceMount
            asChild
            onKeyDownCapture={event => {
              if (event.nativeEvent.isComposing) {
                event.stopPropagation();
                return;
              }
              onKeyDownCapture?.(event);
            }}
            onFocusCapture={event => {
              onFocusCapture?.(event);
              if (!event.defaultPrevented && event.target === event.currentTarget)
                event.currentTarget.querySelector<HTMLElement>('[role="menuitem"]:not([data-disabled])')?.focus();
            }}
            onEscapeKeyDown={event => {
              if (event.isComposing) event.preventDefault();
              onEscapeKeyDown?.(event);
            }}
            {...props}
          >
            <ContextMenuSurface className={className}>{children}</ContextMenuSurface>
          </MenuPrimitive.Content>
        </MenuPrimitive.Portal>
      ) : null}
    </AnimatePresence>
  );
}

export function ContextMenuItem({
  className,
  children,
  shortcut,
  tone = 'default',
  ...props
}: React.ComponentProps<typeof MenuPrimitive.Item> & { shortcut?: string; tone?: 'default' | 'danger' }) {
  return (
    <MenuPrimitive.Item
      data-slot="context-menu-item"
      data-tone={tone}
      className={cn(
        'relative flex cursor-default select-none items-center gap-2 rounded-da-ribbon px-2.5 py-1.5 text-[13px] outline-none transition-colors duration-(--da-dur-fast) data-[disabled]:pointer-events-none data-[disabled]:opacity-50 pointer-coarse:min-h-11 [&_svg]:size-4 [&_svg]:shrink-0',
        tone === 'danger'
          ? 'text-da-danger data-[highlighted]:bg-da-danger-tint data-[highlighted]:text-da-danger'
          : 'data-[highlighted]:bg-da-well data-[highlighted]:text-da-ink',
        className,
      )}
      {...props}
    >
      {children}
      {shortcut && (
        <span data-slot="context-menu-shortcut" className="ml-auto font-da-mono text-[11px] text-da-ink-2">
          {shortcut}
        </span>
      )}
    </MenuPrimitive.Item>
  );
}

export function ContextMenuSeparator({ className, ...props }: React.ComponentProps<typeof MenuPrimitive.Separator>) {
  return (
    <MenuPrimitive.Separator
      data-slot="context-menu-separator"
      className={cn('my-1 h-[0.5px] bg-da-hairline', className)}
      {...props}
    />
  );
}

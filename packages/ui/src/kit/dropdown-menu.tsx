import { DropdownMenu as MenuPrimitive } from 'radix-ui';
import type * as React from 'react';
import { cn } from './cn';

export function DropdownMenu(props: React.ComponentProps<typeof MenuPrimitive.Root>) {
  return <MenuPrimitive.Root data-slot="dropdown-menu" {...props} />;
}

export function DropdownMenuTrigger({
  className,
  asChild,
  ...props
}: React.ComponentProps<typeof MenuPrimitive.Trigger>) {
  return (
    <MenuPrimitive.Trigger
      data-slot="dropdown-menu-trigger"
      asChild={asChild}
      className={cn(!asChild && 'pointer-coarse:min-h-11', className)}
      {...props}
    />
  );
}

export function DropdownMenuContent({
  className,
  sideOffset = 6,
  portalContainer,
  onEscapeKeyDown,
  onFocusCapture,
  onKeyDownCapture,
  ...props
}: React.ComponentProps<typeof MenuPrimitive.Content> & {
  portalContainer?: HTMLElement | null | undefined;
}) {
  return (
    <MenuPrimitive.Portal container={portalContainer ?? undefined}>
      <MenuPrimitive.Content
        data-slot="dropdown-menu-content"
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
        onFocusCapture={event => {
          onFocusCapture?.(event);
          if (!event.defaultPrevented && event.target === event.currentTarget)
            event.currentTarget.querySelector<HTMLElement>('[role="menuitem"]:not([data-disabled])')?.focus();
        }}
        sideOffset={sideOffset}
        className={cn(
          'da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] z-50 min-w-[190px] max-h-(--radix-dropdown-menu-content-available-height) overflow-y-auto rounded-da-panel p-1.5 font-da-ui text-da-ink outline-none',
          'data-[state=open]:animate-[da-overlay-in_var(--da-dur-overlay)_var(--da-ease-out)]',
          className,
        )}
        {...props}
      />
    </MenuPrimitive.Portal>
  );
}

export function DropdownMenuItem({
  className,
  children,
  shortcut,
  tone = 'default',
  ...props
}: React.ComponentProps<typeof MenuPrimitive.Item> & { shortcut?: string; tone?: 'default' | 'danger' }) {
  return (
    <MenuPrimitive.Item
      data-slot="dropdown-menu-item"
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
        <span data-slot="dropdown-menu-shortcut" className="ml-auto font-da-mono text-[11px] text-da-ink-2">
          {shortcut}
        </span>
      )}
    </MenuPrimitive.Item>
  );
}

export function DropdownMenuSeparator({ className, ...props }: React.ComponentProps<typeof MenuPrimitive.Separator>) {
  return (
    <MenuPrimitive.Separator
      data-slot="dropdown-menu-separator"
      className={cn('my-1 h-[0.5px] bg-da-hairline', className)}
      {...props}
    />
  );
}

export function DropdownMenuLabel({ className, ...props }: React.ComponentProps<typeof MenuPrimitive.Label>) {
  return (
    <MenuPrimitive.Label
      data-slot="dropdown-menu-label"
      className={cn('px-2.5 py-1.5 text-[12px] font-semibold text-da-ink-2', className)}
      {...props}
    />
  );
}

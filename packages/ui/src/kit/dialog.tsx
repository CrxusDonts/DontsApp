import { X } from 'lucide-react';
import { AnimatePresence, motion } from 'motion/react';
import { Dialog as DialogPrimitive } from 'radix-ui';
import * as React from 'react';
import { IconButton } from './button';
import { cn } from './cn';
import { type DialogOrigin, dialogOriginStyle } from './dialog-origin';
import { DA_DURATIONS, DA_SPRINGS, useControllableOpen, usePrefersReducedMotion } from './motion';

export { type DialogOrigin, measureDialogOrigin } from './dialog-origin';

type DialogContextValue = { open: boolean };
const DialogContext = React.createContext<DialogContextValue>({ open: false });

export function Dialog({
  open: openProp,
  defaultOpen,
  onOpenChange,
  ...props
}: React.ComponentProps<typeof DialogPrimitive.Root>) {
  const [open, handleOpenChange] = useControllableOpen({ open: openProp, defaultOpen, onOpenChange });
  return (
    <DialogContext.Provider value={{ open }}>
      <DialogPrimitive.Root data-slot="dialog" open={open} onOpenChange={handleOpenChange} {...props} />
    </DialogContext.Provider>
  );
}

export function DialogTrigger({ className, asChild, ...props }: React.ComponentProps<typeof DialogPrimitive.Trigger>) {
  return (
    <DialogPrimitive.Trigger
      data-slot="dialog-trigger"
      asChild={asChild}
      className={cn(!asChild && 'pointer-coarse:min-h-11', className)}
      {...props}
    />
  );
}

export function DialogClose({ className, asChild, ...props }: React.ComponentProps<typeof DialogPrimitive.Close>) {
  return (
    <DialogPrimitive.Close
      data-slot="dialog-close"
      asChild={asChild}
      className={cn(!asChild && 'pointer-coarse:min-h-11', className)}
      {...props}
    />
  );
}

export function DialogOverlay({
  className,
  forceMount,
  ...props
}: React.ComponentProps<typeof DialogPrimitive.Overlay>) {
  const reduced = usePrefersReducedMotion();
  return (
    <DialogPrimitive.Overlay forceMount={forceMount ?? true} asChild {...props}>
      <motion.div
        data-slot={((props as Record<string, unknown>)['data-slot'] as string | undefined) ?? 'dialog-overlay'}
        initial={reduced ? false : { opacity: 0 }}
        animate={{ opacity: 1 }}
        {...(reduced ? {} : { exit: { opacity: 0 } })}
        transition={reduced ? { duration: 0 } : { duration: DA_DURATIONS.overlay, ease: 'easeOut' }}
        className={cn('da-modal-scrim fixed inset-0 z-50 bg-(--da-scrim) backdrop-blur-(--da-blur-scrim)', className)}
      />
    </DialogPrimitive.Overlay>
  );
}

const sizes = { sm: 'max-w-[400px]', md: 'max-w-[560px]', lg: 'max-w-[760px]', xl: 'max-w-[1100px]' } as const;

const OUTER_POSITION_TOKEN =
  /^(?:[a-z0-9-]+:)*(?:-?translate-[xy]-|top-|left-|right-|bottom-|inset(?:-[xy])?-|(?:max-|min-)?w-)/;
const OUTER_HEIGHT_TOKEN = /^(?:[a-z0-9-]+:)*(?:max-|min-)?h-/;

function splitDialogClassName(className: string | undefined) {
  if (!className) return { outer: '', surface: '' };
  const outer: string[] = [];
  const surface: string[] = [];
  for (const token of className.trim().split(/\s+/)) {
    if (!token) continue;
    if (OUTER_POSITION_TOKEN.test(token)) {
      outer.push(token);
    } else if (OUTER_HEIGHT_TOKEN.test(token)) {
      outer.push(token);
      surface.push(
        token.replace(/(^|:)h-/, '$1h-full ').includes('h-full ') ? token.replace(/(^|:)h-[^\s]+/, '$1h-full') : token,
      );
    } else {
      surface.push(token);
    }
  }
  return { outer: outer.join(' '), surface: surface.join(' ') };
}

function DialogPortalBody({
  className,
  children,
  size = 'md',
  showCloseButton = true,
  sharedOrigin,
  style,
  inert,
  ...props
}: React.ComponentProps<typeof DialogPrimitive.Content> & {
  size?: keyof typeof sizes;
  showCloseButton?: boolean;
  sharedOrigin?: DialogOrigin | undefined;
}) {
  const { open } = React.useContext(DialogContext);
  const reduced = usePrefersReducedMotion();
  const { outer, surface } = splitDialogClassName(className);
  const viewportWidth = typeof window !== 'undefined' && window.innerWidth > 0 ? window.innerWidth : 1024;
  const sharedScale = sharedOrigin
    ? Math.min(0.95, Math.max(0.25, sharedOrigin.width / Math.min(viewportWidth * 0.8, 760)))
    : 0.96;

  const surfaceMotionProps = reduced
    ? {
        initial: false as const,
        animate: { opacity: 1 },
        transition: { duration: 0 },
      }
    : sharedOrigin
      ? {
          initial: {
            x: sharedOrigin.x,
            y: sharedOrigin.y,
            scale: sharedScale,
            opacity: sharedOrigin.anchor === 'top' ? 0 : 0.85,
          },
          animate: { x: 0, y: 0, scale: 1, opacity: 1 },
          exit: {
            x: sharedOrigin.x,
            y: sharedOrigin.y,
            scale: sharedScale,
            opacity: sharedOrigin.anchor === 'top' ? 0 : 0.85,
          },
          transition: DA_SPRINGS.fluid,
        }
      : {
          initial: { opacity: 0, scale: 0.96, y: 6 },
          animate: { opacity: 1, scale: 1, y: 0 },
          exit: {
            opacity: 0,
            scale: 0.97,
            y: 4,
            transition: { duration: DA_DURATIONS.overlay, ease: 'easeIn' as const },
          },
          transition: DA_SPRINGS.snappy,
        };

  return (
    <DialogPrimitive.Portal forceMount>
      <DialogOverlay data-shared-surface={sharedOrigin ? true : undefined} />
      {/* 外层定位壳保留居中 translate(-50%, -50%)，仅在内层表面 motion.div 施加 scale/y/opacity，避免覆盖居中定位。 */}
      <DialogPrimitive.Content
        forceMount
        data-slot="dialog-content"
        data-shared-surface={sharedOrigin ? true : undefined}
        inert={!open || inert || undefined}
        style={sharedOrigin ? { ...style, ...dialogOriginStyle(sharedOrigin) } : style}
        className={cn(
          'fixed left-1/2 top-1/2 z-50 grid w-[calc(100%-2rem)] max-h-[calc(100dvh-2rem)] -translate-x-1/2 -translate-y-1/2 outline-none',
          sizes[size],
          !open && 'pointer-events-none',
          outer,
        )}
        {...props}
      >
        <motion.div
          data-slot="dialog-surface"
          {...surfaceMotionProps}
          className={cn(
            'da-reading-sheet [--da-elevation:var(--da-shadow-overlay)] relative grid w-full max-h-[calc(100dvh-2rem)] gap-4 overflow-y-auto rounded-da-hero-panel p-6 font-da-ui text-[13px] text-da-ink outline-none',
            surface,
          )}
        >
          {children}
          {showCloseButton && (
            <DialogClose asChild>
              <IconButton
                label="关闭"
                variant="glass"
                size="md"
                icon={<X aria-hidden="true" />}
                className="absolute right-3.5 top-3.5"
              />
            </DialogClose>
          )}
        </motion.div>
      </DialogPrimitive.Content>
    </DialogPrimitive.Portal>
  );
}

export function DialogContent(
  props: React.ComponentProps<typeof DialogPrimitive.Content> & {
    size?: keyof typeof sizes;
    showCloseButton?: boolean;
    sharedOrigin?: DialogOrigin | undefined;
  },
) {
  const { open } = React.useContext(DialogContext);
  const reduced = usePrefersReducedMotion();

  if (reduced && !open) return null;

  return <AnimatePresence>{open ? <DialogPortalBody {...props} /> : null}</AnimatePresence>;
}

export function DialogHeader({ className, ...props }: React.ComponentProps<'div'>) {
  return <div data-slot="dialog-header" className={cn('flex flex-col gap-2 pr-10 text-left', className)} {...props} />;
}

export function DialogTitle({ className, ...props }: React.ComponentProps<typeof DialogPrimitive.Title>) {
  return (
    <DialogPrimitive.Title
      data-slot="dialog-title"
      className={cn('m-0 pr-10 text-[17px] font-semibold tracking-[-0.01em] text-da-ink', className)}
      {...props}
    />
  );
}

export function DialogDescription({ className, ...props }: React.ComponentProps<typeof DialogPrimitive.Description>) {
  return (
    <DialogPrimitive.Description
      data-slot="dialog-description"
      className={cn('m-0 text-[13px] text-da-ink-2', className)}
      {...props}
    />
  );
}

export function DialogFooter({ className, ...props }: React.ComponentProps<'div'>) {
  return (
    <div
      data-slot="dialog-footer"
      className={cn('flex flex-col-reverse gap-2 sm:flex-row sm:justify-end', className)}
      {...props}
    />
  );
}

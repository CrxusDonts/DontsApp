import { AnimatePresence, motion } from 'motion/react';
import { Tooltip as TooltipPrimitive } from 'radix-ui';
import * as React from 'react';
import { useEffect, useRef, useState } from 'react';
import { cn } from './cn';
import { Kbd } from './kbd';
import { DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from './motion';

let escapeDismissedAt = 0;
let lastKeyboardKeyAt = 0;
let listenersInstalled = false;

function ensureTooltipGlobalListeners() {
  if (listenersInstalled || typeof document === 'undefined') return;
  listenersInstalled = true;
  document.addEventListener(
    'keydown',
    event => {
      if (event.key === 'Escape') {
        escapeDismissedAt = performance.now();
      } else if (!['Shift', 'Control', 'Alt', 'Meta'].includes(event.key)) {
        escapeDismissedAt = 0;
        lastKeyboardKeyAt = performance.now();
      }
    },
    true,
  );
  document.addEventListener(
    'pointerdown',
    () => {
      escapeDismissedAt = 0;
    },
    true,
  );
}

export function TooltipProvider({
  delayDuration = 400,
  skipDelayDuration = 300,
  ...props
}: React.ComponentProps<typeof TooltipPrimitive.Provider>) {
  return (
    <TooltipPrimitive.Provider
      data-slot="tooltip-provider"
      delayDuration={delayDuration}
      skipDelayDuration={skipDelayDuration}
      {...props}
    />
  );
}

const sideOffsetInitial = {
  top: { x: 0, y: 2 },
  bottom: { x: 0, y: -2 },
  left: { x: 2, y: 0 },
  right: { x: -2, y: 0 },
} as const;

const TooltipVisibleContext = React.createContext(false);

const TooltipSurface = React.forwardRef<
  HTMLDivElement,
  {
    side: 'top' | 'right' | 'bottom' | 'left';
    className?: string | undefined;
    children: React.ReactNode;
  }
>(function TooltipSurface({ side, className, children, ...radixProps }, ref) {
  const isVisible = React.useContext(TooltipVisibleContext);
  const reduced = usePrefersReducedMotion();
  const offset = sideOffsetInitial[side];
  return (
    <motion.div
      ref={ref}
      {...radixProps}
      data-slot="tooltip-content"
      inert={!isVisible || undefined}
      aria-hidden={!isVisible || undefined}
      initial={reduced ? false : { opacity: 0, scale: 0.95, ...offset }}
      animate={{ opacity: 1, scale: 1, x: 0, y: 0 }}
      {...(reduced
        ? {}
        : { exit: { opacity: 0, scale: 0.96, transition: { duration: DA_DURATIONS.fast, ease: 'easeIn' } } })}
      transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
      className={cn(
        'z-50 flex max-w-[calc(100vw-2rem)] items-center gap-2 rounded-da-ribbon border border-transparent bg-da-float-bg px-3 py-1 font-da-ui text-[12px] font-medium text-da-float-fg shadow-da-overlay dark:border-da-rim-flat forced-colors:border-current',
        !isVisible && 'pointer-events-none',
        className,
      )}
    >
      {children}
    </motion.div>
  );
});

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
  ensureTooltipGlobalListeners();
  const [open, setOpen] = useState(false);
  const reduced = usePrefersReducedMotion();
  const predicate = useRef(shouldOpen);
  predicate.current = shouldOpen;
  const mountedAtRef = useRef(typeof performance !== 'undefined' ? performance.now() : 0);
  const hoveringRef = useRef(false);
  const touchRef = useRef(false);
  const lastPointerDownAtRef = useRef(0);
  const triggerRef = useRef<HTMLElement | null>(null);
  const contentRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    if (!open || disabled) return;
    const openedHref = typeof window !== 'undefined' ? window.location.href : '';
    const close = () => setOpen(false);
    const onScroll = (event: Event) => {
      if (event.target instanceof Node && contentRef.current?.contains(event.target)) return;
      close();
    };
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') close();
    };
    const onPointerDown = (event: PointerEvent) => {
      if (event.target instanceof Node && contentRef.current?.contains(event.target)) return;
      close();
    };
    const onClick = () => {
      queueMicrotask(() => {
        if (typeof window !== 'undefined' && window.location.href !== openedHref) close();
      });
    };
    const onVisibilityChange = () => {
      if (document.hidden) close();
    };
    window.addEventListener('blur', close);
    window.addEventListener('popstate', close);
    window.addEventListener('scroll', onScroll, true);
    document.addEventListener('keydown', onKeyDown, true);
    document.addEventListener('pointerdown', onPointerDown, true);
    document.addEventListener('click', onClick, true);
    document.addEventListener('visibilitychange', onVisibilityChange);
    let observer: MutationObserver | undefined;
    if (typeof MutationObserver !== 'undefined' && document.body) {
      observer = new MutationObserver(() => {
        const trigger = triggerRef.current;
        if (!trigger || !trigger.isConnected || trigger.closest('[inert], [aria-hidden="true"]')) {
          close();
        }
      });
      observer.observe(document.body, {
        attributes: true,
        attributeFilter: ['inert', 'aria-hidden'],
        subtree: true,
      });
    }
    return () => {
      window.removeEventListener('blur', close);
      window.removeEventListener('popstate', close);
      window.removeEventListener('scroll', onScroll, true);
      document.removeEventListener('keydown', onKeyDown, true);
      document.removeEventListener('pointerdown', onPointerDown, true);
      document.removeEventListener('click', onClick, true);
      document.removeEventListener('visibilitychange', onVisibilityChange);
      observer?.disconnect();
    };
  }, [open, disabled]);

  const isVisible = open && !disabled;

  return (
    <TooltipVisibleContext.Provider value={isVisible}>
      <TooltipPrimitive.Root
        data-slot="tooltip"
        delayDuration={delay}
        open={isVisible}
        onOpenChange={next => {
          if (!next || disabled) {
            setOpen(false);
            return;
          }
          const now = typeof performance !== 'undefined' ? performance.now() : 0;
          if (touchRef.current && !hoveringRef.current) {
            setOpen(false);
            return;
          }
          if (!hoveringRef.current) {
            const escapedRecently = escapeDismissedAt >= mountedAtRef.current && now - escapeDismissedAt < 350;
            const clickedWithoutLaterKey =
              lastPointerDownAtRef.current > 0 &&
              lastKeyboardKeyAt < lastPointerDownAtRef.current &&
              now - lastPointerDownAtRef.current < 400;
            if (clickedWithoutLaterKey || escapedRecently) {
              setOpen(false);
              return;
            }
          }
          if (triggerRef.current?.closest('[inert], [aria-hidden="true"]')) {
            setOpen(false);
            return;
          }
          setOpen(predicate.current?.() ?? true);
        }}
      >
        <TooltipPrimitive.Trigger
          asChild
          data-slot="tooltip-trigger"
          onPointerEnter={event => {
            triggerRef.current = event.currentTarget;
            if (event.pointerType === 'touch') {
              touchRef.current = true;
              hoveringRef.current = false;
            } else {
              touchRef.current = false;
              hoveringRef.current = true;
            }
          }}
          onPointerLeave={() => {
            hoveringRef.current = false;
          }}
          onPointerDownCapture={event => {
            triggerRef.current = event.currentTarget;
            hoveringRef.current = false;
            touchRef.current = event.pointerType === 'touch';
            lastPointerDownAtRef.current = typeof performance !== 'undefined' ? performance.now() : 0;
            setOpen(false);
          }}
          onClickCapture={event => {
            triggerRef.current = event.currentTarget;
            hoveringRef.current = false;
            setOpen(false);
          }}
          onFocusCapture={event => {
            triggerRef.current = event.currentTarget;
          }}
        >
          {children}
        </TooltipPrimitive.Trigger>
        {reduced && !isVisible ? null : (
          <AnimatePresence>
            {isVisible ? (
              <TooltipPrimitive.Portal forceMount>
                <TooltipPrimitive.Content ref={contentRef} forceMount asChild side={side} sideOffset={6}>
                  <TooltipSurface side={side} className={className}>
                    {content}
                    {shortcut && <Kbd className="border-0 bg-da-float-fg/15 text-da-float-fg/90">{shortcut}</Kbd>}
                  </TooltipSurface>
                </TooltipPrimitive.Content>
              </TooltipPrimitive.Portal>
            ) : null}
          </AnimatePresence>
        )}
      </TooltipPrimitive.Root>
    </TooltipVisibleContext.Provider>
  );
}

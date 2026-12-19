import { cn } from '@dontsapp/ui/kit/cn';
import {
  DA_SPRINGS,
  prefersReducedMotion,
  REDUCED_MOTION_QUERY,
  subscribeMediaQuery,
  usePrefersReducedMotion,
} from '@dontsapp/ui/kit/motion';
import { motion } from 'motion/react';
import { type ReactNode, useEffect, useRef, useState } from 'react';

export interface InlineSidePanelProps {
  open: boolean;
  keepMounted?: boolean;
  width: number | string;
  resizing?: boolean;
  label?: string;
  className?: string;
  panelClassName?: string;
  onExitComplete?: (() => void) | undefined;
  children: ReactNode;
}

/** Reserve the final width once. Only the panel slides, so nearby text and grids reflow once. */
export function InlineSidePanel({
  open,
  keepMounted = false,
  width,
  resizing = false,
  label,
  className,
  panelClassName,
  onExitComplete,
  children,
}: InlineSidePanelProps) {
  const reduced = usePrefersReducedMotion();
  const [surfaceVisible, setSurfaceVisible] = useState(open);
  const wasOpenRef = useRef(open);
  const exitPendingRef = useRef(false);
  const onExitCompleteRef = useRef(onExitComplete);
  onExitCompleteRef.current = onExitComplete;

  const prevOpen = useRef(open);
  if (prevOpen.current !== open) {
    prevOpen.current = open;
    if (open) setSurfaceVisible(true);
    else if (resizing || reduced) setSurfaceVisible(false);
  }
  if (open && !surfaceVisible) {
    setSurfaceVisible(true);
  }
  if (!open && (resizing || reduced) && surfaceVisible) {
    setSurfaceVisible(false);
  }

  useEffect(() => {
    if (open) {
      wasOpenRef.current = true;
      exitPendingRef.current = false;
      return;
    }
    if (wasOpenRef.current) {
      wasOpenRef.current = false;
      exitPendingRef.current = true;
    }
    if (exitPendingRef.current && (resizing || reduced)) {
      exitPendingRef.current = false;
      setSurfaceVisible(false);
      onExitCompleteRef.current?.();
    }
  }, [open, resizing, reduced]);

  useEffect(() => {
    return subscribeMediaQuery(REDUCED_MOTION_QUERY, () => {
      if (prefersReducedMotion() && !open && exitPendingRef.current) {
        exitPendingRef.current = false;
        setSurfaceVisible(false);
        onExitCompleteRef.current?.();
      }
    });
  }, [open]);

  const Container = label ? 'aside' : 'div';
  const instant = resizing || reduced;

  return (
    <Container
      data-shell-layout-transition
      data-resizing={resizing || undefined}
      aria-label={label}
      aria-hidden={!open || undefined}
      inert={!open}
      className={cn('relative min-h-0 shrink-0 bg-transparent', !open && 'pointer-events-none', className)}
      style={{ width: open ? width : 0 }}
    >
      <div className="relative h-full">
        <motion.div
          data-slot="inline-side-panel-surface"
          initial={false}
          animate={{ x: open ? '0%' : '108%' }}
          transition={instant ? { duration: 0 } : DA_SPRINGS.fluid}
          onAnimationComplete={() => {
            if (!open && exitPendingRef.current) {
              exitPendingRef.current = false;
              setSurfaceVisible(false);
              onExitCompleteRef.current?.();
            }
          }}
          className={cn(
            'da-glass-panel absolute inset-y-0 right-0 box-border flex h-full min-h-0 flex-col overflow-hidden rounded-da-panel text-da-ink',
            open || surfaceVisible ? 'visible' : 'invisible',
            panelClassName,
          )}
          style={{ width }}
        >
          {(open || keepMounted) && children}
        </motion.div>
      </div>
    </Container>
  );
}

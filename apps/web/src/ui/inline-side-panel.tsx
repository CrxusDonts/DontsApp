import { cn } from '@dontsapp/ui/kit/cn';
import type { ReactNode } from 'react';

/** Reserve the final width once. Only the panel slides, so nearby text and grids reflow once. */
export function InlineSidePanel({
  open,
  keepMounted = false,
  width,
  resizing = false,
  label,
  className,
  panelClassName,
  children,
}: {
  open: boolean;
  keepMounted?: boolean;
  width: number | string;
  resizing?: boolean;
  label?: string;
  className?: string;
  panelClassName?: string;
  children: ReactNode;
}) {
  const Container = label ? 'aside' : 'div';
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
        <div
          data-slot="inline-side-panel-surface"
          className={cn(
            'da-glass-panel absolute inset-y-0 right-0 box-border flex h-full min-h-0 flex-col overflow-hidden rounded-da-panel text-da-ink',
            !resizing &&
              'motion-safe:transition-[translate,visibility] motion-safe:duration-(--da-dur-panel) motion-safe:ease-(--da-ease-out)',
            open ? 'visible translate-x-0' : 'invisible translate-x-[calc(100%+16px)]',
            panelClassName,
          )}
          style={{ width }}
        >
          {(open || keepMounted) && children}
        </div>
      </div>
    </Container>
  );
}

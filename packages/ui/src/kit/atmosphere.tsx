import type { ComponentProps } from 'react';
import { cn } from './cn';

export type AtmosphereVariant = 'quiet' | 'scenic' | 'warm-scenic';

export type AtmosphereBackdropProps = ComponentProps<'div'> & {
  variant?: AtmosphereVariant;
  fixed?: boolean;
};

export function AtmosphereBackdrop({ variant = 'quiet', fixed = true, className, ...props }: AtmosphereBackdropProps) {
  return (
    <div
      aria-hidden="true"
      data-slot="atmosphere-backdrop"
      data-variant={variant}
      className={cn(
        'da-atmosphere pointer-events-none overflow-hidden',
        fixed ? 'fixed inset-0 -z-10' : 'absolute inset-0 -z-10',
        className,
      )}
      {...props}
    />
  );
}

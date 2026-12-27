import type { ComponentProps } from 'react';
import { cn } from './cn';

export type InputProps = ComponentProps<'input'> & {
  variant?: 'default' | 'inline';
};

export function Input({ className, type, variant = 'default', ...props }: InputProps) {
  return (
    <input
      type={type}
      data-slot="input"
      data-variant={variant}
      className={cn(
        variant === 'inline'
          ? 'box-border h-9 w-full min-w-0 rounded-none border-0 bg-transparent px-0 py-1 text-right text-[15px] max-md:text-base text-da-ink caret-da-accent outline-none placeholder:text-da-ink-3 selection:bg-da-accent-soft selection:text-da-ink aria-invalid:text-da-danger disabled:pointer-events-none disabled:cursor-not-allowed disabled:opacity-50'
          : [
              'box-border h-9 w-full min-w-0 rounded-da-control border border-da-field-border bg-da-field-bg px-3.5 py-1 text-[13px] max-md:text-base text-da-ink caret-da-accent outline-none focus-visible:outline-hidden',
              'transition-[color,background-color,box-shadow,border-color] duration-(--da-dur-fast) hover:border-da-control selection:bg-da-accent-soft selection:text-da-ink',
              'file:inline-flex file:h-7 file:border-0 file:bg-transparent file:text-[13px] file:font-medium file:text-da-ink placeholder:text-da-ink-3',
              'focus-visible:border-da-accent focus-visible:bg-da-surface focus-visible:ring-[3px] focus-visible:ring-da-ring aria-invalid:border-da-danger aria-invalid:ring-da-danger/20',
              'disabled:pointer-events-none disabled:cursor-not-allowed disabled:opacity-50 pointer-coarse:min-h-11',
            ],
        className,
      )}
      {...props}
    />
  );
}

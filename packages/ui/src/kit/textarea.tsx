import type { ComponentProps } from 'react';
import { cn } from './cn';

export function Textarea({ className, ...props }: ComponentProps<'textarea'>) {
  return (
    <textarea
      data-slot="textarea"
      className={cn(
        'box-border flex resize-none field-sizing-content min-h-20 w-full rounded-da-tile border border-da-field-border bg-da-field-bg px-4 py-3 text-[13px] max-md:text-base leading-relaxed text-da-ink caret-da-accent outline-none focus-visible:outline-hidden',
        'transition-[color,background-color,box-shadow,border-color] duration-(--da-dur-fast) hover:border-da-control placeholder:text-da-ink-3 selection:bg-da-accent-soft selection:text-da-ink',
        'focus-visible:border-da-accent focus-visible:bg-da-surface focus-visible:ring-[3px] focus-visible:ring-da-ring aria-invalid:border-da-danger aria-invalid:ring-da-danger/20',
        'disabled:cursor-not-allowed disabled:opacity-50 pointer-coarse:min-h-11',
        className,
      )}
      {...props}
    />
  );
}

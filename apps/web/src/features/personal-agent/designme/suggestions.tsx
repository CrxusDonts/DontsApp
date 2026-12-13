import { cn } from '@dontsapp/ui/kit/cn';
import type { ComponentProps } from 'react';

export function Suggestion({ className, ...props }: ComponentProps<'button'>) {
  return (
    <button
      type="button"
      data-slot="suggestion"
      className={cn(
        'group da-glass-chrome inline-flex min-h-10 min-w-0 cursor-pointer items-center gap-2 rounded-full border-0 px-3.5 text-left text-[13px] font-medium outline-none transition-colors hover:text-da-accent-fg focus-visible:ring-2 focus-visible:ring-da-ring disabled:cursor-default disabled:opacity-50 pointer-coarse:min-h-11',
        className,
      )}
      {...props}
    />
  );
}

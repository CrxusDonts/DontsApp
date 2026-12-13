import { cn } from '@dontsapp/ui/kit/cn';
import type { ComponentProps } from 'react';

export function TextShimmer({ className, ...props }: ComponentProps<'span'>) {
  return (
    <span
      data-slot="text-shimmer"
      className={cn(
        'text-da-ink-2 motion-safe:bg-[linear-gradient(105deg,var(--da-ink-2)_35%,var(--da-ink)_50%,var(--da-ink-2)_65%)] motion-safe:bg-[length:240%_100%] motion-safe:bg-clip-text motion-safe:text-transparent motion-safe:animate-[dm-text-shimmer_1.8s_linear_infinite] forced-colors:bg-none forced-colors:text-[CanvasText]',
        className,
      )}
      {...props}
    />
  );
}

export function ThinkingMark() {
  return (
    <span
      aria-hidden
      data-testid="agent-activity-indicator"
      className="inline-flex size-[18px] shrink-0 items-center justify-center gap-[2px] text-da-accent-fg"
    >
      {[0, 1, 2].map(index => (
        <span
          key={index}
          className="size-[4px] rounded-full bg-current motion-safe:animate-pulse"
          style={{ animationDelay: `${index * 160}ms` }}
        />
      ))}
    </span>
  );
}

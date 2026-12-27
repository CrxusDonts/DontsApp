import { cva, type VariantProps } from 'class-variance-authority';
import type { ComponentProps } from 'react';
import { cn } from './cn';

const badgeVariants = cva(
  'inline-flex w-fit shrink-0 items-center justify-center gap-1 whitespace-nowrap rounded-da-ribbon border border-transparent px-2.5 py-0.5 text-[12px] font-medium leading-tight [&>svg]:pointer-events-none [&>svg]:size-3',
  {
    variants: {
      tone: {
        neutral: 'bg-da-well text-da-ink-2',
        primary: 'bg-da-accent-soft text-da-accent-fg',
        accent: 'bg-da-accent-soft text-da-accent-fg',
        warning: 'bg-da-warning-tint text-da-warning',
        danger: 'bg-da-danger-tint text-da-danger',
        success: 'bg-da-success-tint text-da-success',
      },
    },
    defaultVariants: { tone: 'neutral' },
  },
);

export function Badge({ className, tone, ...props }: ComponentProps<'span'> & VariantProps<typeof badgeVariants>) {
  return <span data-slot="badge" className={cn(badgeVariants({ tone }), className)} {...props} />;
}

import { Badge as KitBadge } from '@dontsapp/ui/kit/badge';
import { cn } from '@dontsapp/ui/kit/cn';
import type { ComponentProps } from 'react';

const tones = {
  neutral: 'neutral',
  primary: 'primary',
  success: 'success',
  warning: 'warning',
  destructive: 'danger',
  outline: 'neutral',
  signal: 'primary',
} as const;

type StatusTagProps = Omit<ComponentProps<typeof KitBadge>, 'tone'> & {
  variant?: keyof typeof tones;
  size?: 'sm' | 'md';
};

export function Badge({ variant = 'neutral', size = 'md', className, ...props }: StatusTagProps) {
  return (
    <KitBadge
      data-variant={variant}
      tone={tones[variant]}
      className={cn(
        'rounded-kb-ribbon border-0 px-2',
        size === 'sm' ? 'h-5 text-[11px]' : 'h-6 text-xs',
        variant === 'outline' && 'bg-transparent ring-1 ring-inset ring-kb-hairline',
        variant === 'warning' && 'text-kb-warning',
        className,
      )}
      {...props}
    />
  );
}

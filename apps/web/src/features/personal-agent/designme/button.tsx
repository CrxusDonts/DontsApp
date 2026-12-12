import { Button as KitButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import type { ComponentProps } from 'react';

const sizes = {
  xs: 'h-6 px-2.5 text-xs',
  sm: 'h-7 px-3 text-xs',
  md: 'h-8 px-3.5',
  lg: 'h-10 px-5',
  'icon-sm': 'size-7 px-0',
  icon: 'size-8 px-0',
  'icon-lg': 'size-10 px-0',
};

const tones = {
  primary: 'bg-kb-glow font-semibold text-kb-on-glow hover:bg-kb-glow-hover',
  secondary: 'bg-kb-well text-kb-ink hover:bg-kb-hover',
  outline: 'bg-kb-surface text-kb-ink ring-1 ring-inset ring-kb-hairline hover:bg-kb-well',
  ghost: 'text-kb-ink hover:bg-kb-hover',
  destructive: 'bg-kb-danger-solid text-kb-on-danger hover:bg-kb-danger-solid/90',
  link: 'text-kb-accent-fg underline-offset-4 hover:underline',
};

type AgentButtonProps = Omit<ComponentProps<typeof KitButton>, 'variant' | 'size' | 'busy'> & {
  variant?: keyof typeof tones;
  size?: keyof typeof sizes;
  loading?: boolean;
};

export function Button({ variant = 'primary', size = 'md', loading, className, ...props }: AgentButtonProps) {
  return (
    <KitButton
      variant="ghost"
      size={size === 'xs' || size.endsWith('sm') ? 'sm' : size === 'lg' ? 'lg' : 'md'}
      busy={loading ?? false}
      data-variant={variant}
      data-size={size}
      className={cn('relative border-0 font-medium', tones[variant], sizes[size], className)}
      {...props}
    />
  );
}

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
  primary: 'bg-da-glow font-semibold text-da-on-glow hover:bg-da-glow-hover',
  secondary: 'bg-da-well text-da-ink hover:bg-da-hover',
  outline: 'bg-da-surface text-da-ink ring-1 ring-inset ring-da-hairline hover:bg-da-well',
  ghost: 'text-da-ink hover:bg-da-hover',
  destructive: 'bg-da-danger-solid text-da-on-danger hover:bg-da-danger-solid/90',
  link: 'text-da-accent-fg underline-offset-4 hover:underline',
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

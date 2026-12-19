import { cva, type VariantProps } from 'class-variance-authority';
import { type HTMLMotionProps, motion } from 'motion/react';
import { Slot } from 'radix-ui';
import type { ComponentProps, ReactNode } from 'react';
import { cn } from './cn';
import { DA_DURATIONS, DA_SPRINGS } from './motion';
import { Spinner } from './spinner';

const glassChromeVariant = 'da-glass-chrome text-da-ink hover:bg-da-glass-solid/90 dark:hover:bg-da-well/85';

export const buttonVariants = cva(
  [
    'inline-flex shrink-0 items-center justify-center gap-1.5 whitespace-nowrap rounded-full border border-transparent font-medium',
    'transition-[color,background-color,border-color,box-shadow,transform,opacity] duration-(--da-spring-tactile-dur) ease-(--da-spring-tactile) select-none cursor-pointer active:scale-[0.97] active:opacity-70 motion-reduce:active:scale-100 motion-reduce:active:opacity-100',
    'focus-visible:outline-hidden focus-visible:ring-[3px] focus-visible:ring-da-ring',
    'disabled:pointer-events-none disabled:opacity-50',
    '[&_svg]:size-4 [&_svg]:shrink-0',
  ],
  {
    variants: {
      variant: {
        primary:
          'border-[0.5px] border-da-rim-flat bg-da-glow font-semibold text-da-on-glow shadow-[inset_0_0.5px_0_0_var(--da-rim-top),var(--da-shadow-glass-layer)] hover:bg-da-glow-hover forced-colors:border-ButtonText',
        secondary: glassChromeVariant,
        glass: glassChromeVariant,
        ghost: 'bg-transparent text-da-ink hover:bg-da-hover',
        danger:
          'bg-da-danger-solid font-semibold text-da-on-danger hover:bg-da-danger-solid/90 forced-colors:border-ButtonText',
      },
      size: {
        sm: "relative h-7 px-3 text-[12px] pointer-coarse:after:absolute pointer-coarse:after:-inset-1.5 pointer-coarse:after:content-['']",
        md: 'h-8 px-3.5 text-[13px] pointer-coarse:min-h-9',
        lg: 'h-10 px-5 text-[14px]',
        xl: 'h-[50px] px-6 text-[16px] sm:text-[17px]',
      },
    },
    defaultVariants: { variant: 'secondary', size: 'md' },
  },
);

export type ButtonProps = ComponentProps<'button'> &
  VariantProps<typeof buttonVariants> & { asChild?: boolean; busy?: boolean };

const BUTTON_TAP = { scale: 0.97, opacity: 0.7 } as const;

export function Button({
  className,
  variant,
  size,
  asChild = false,
  busy = false,
  disabled,
  type,
  children,
  'aria-busy': ariaBusy,
  ...props
}: ButtonProps) {
  const pending = busy || ariaBusy === true || ariaBusy === 'true';
  const isDisabled = Boolean(disabled || busy);

  if (asChild) {
    return (
      <Slot.Root
        data-slot="button"
        aria-busy={pending || undefined}
        className={cn(buttonVariants({ variant, size }), isDisabled && 'pointer-events-none opacity-50', className)}
        {...props}
      >
        {children}
      </Slot.Root>
    );
  }

  return (
    <motion.button
      data-slot="button"
      disabled={isDisabled}
      aria-busy={pending || undefined}
      type={type ?? 'button'}
      {...(isDisabled ? {} : { whileTap: BUTTON_TAP })}
      transition={DA_SPRINGS.tactile}
      className={cn(
        buttonVariants({ variant, size }),
        // motion.button 由 whileTap 接管弹簧按压，避免叠加 CSS active:scale 造成双倍缩放。
        'active:scale-100 active:opacity-100',
        pending && 'relative',
        className,
      )}
      {...(props as unknown as Omit<HTMLMotionProps<'button'>, 'children'>)}
    >
      {pending ? (
        <>
          <span className="inline-flex items-center justify-center gap-[inherit] opacity-0 transition-opacity duration-(--da-dur-fast)">
            {children}
          </span>
          <motion.span
            initial={{ opacity: 0, scale: 0.9 }}
            animate={{ opacity: 1, scale: 1 }}
            transition={{ duration: DA_DURATIONS.fast, ease: 'easeOut' }}
            className="pointer-events-none absolute inset-0 grid place-items-center"
          >
            <Spinner />
          </motion.span>
        </>
      ) : (
        children
      )}
    </motion.button>
  );
}

const iconSizes = {
  sm: 'size-7 px-0 rounded-full',
  md: 'size-8 px-0 rounded-full',
  lg: 'size-10 max-md:size-11 px-0 rounded-full [&_svg]:size-5',
} as const;

export type IconButtonProps = Omit<ButtonProps, 'size' | 'children' | 'asChild'> & {
  label: string;
  icon: ReactNode;
  size?: keyof typeof iconSizes;
};

export function IconButton({ label, icon, size = 'md', variant = 'ghost', className, ...props }: IconButtonProps) {
  return (
    <Button
      aria-label={label}
      variant={variant}
      size={size === 'lg' ? 'lg' : size}
      className={cn(
        variant === 'ghost' && 'text-da-ink-2 hover:text-da-ink',
        iconSizes[size],
        'pointer-coarse:min-h-11 pointer-coarse:min-w-11',
        className,
      )}
      {...props}
    >
      {icon}
    </Button>
  );
}

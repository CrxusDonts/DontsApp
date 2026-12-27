import { Check, Minus } from 'lucide-react';
import { motion } from 'motion/react';
import { Checkbox as CheckboxPrimitive } from 'radix-ui';
import { type ComponentProps, useLayoutEffect, useRef } from 'react';
import { cn } from './cn';
import { DA_SPRINGS } from './motion';

export function Checkbox({
  className,
  mixed = false,
  ref,
  ...props
}: ComponentProps<typeof CheckboxPrimitive.Root> & { mixed?: boolean }) {
  const partial = mixed || props.checked === 'indeterminate';
  const button = useRef<HTMLButtonElement | null>(null);
  useLayoutEffect(() => {
    const native = button.current?.nextElementSibling;
    if (native instanceof HTMLInputElement) native.indeterminate = partial;
  }, [partial, props.checked]);
  return (
    <CheckboxPrimitive.Root
      data-slot="checkbox"
      ref={node => {
        button.current = node;
        if (typeof ref === 'function') ref(node);
        else if (ref) ref.current = node;
      }}
      className={cn(
        'peer group/checkbox relative inline-flex size-4 shrink-0 cursor-pointer items-center justify-center border-0 bg-transparent p-0 outline-none focus-visible:outline-hidden',
        'disabled:cursor-not-allowed disabled:opacity-50 pointer-coarse:min-h-11 pointer-coarse:min-w-11',
        className,
      )}
      {...props}
      {...(mixed ? { 'aria-checked': 'mixed' as const } : {})}
    >
      <span
        data-slot="checkbox-box"
        className={cn(
          'pointer-events-none grid size-4 place-content-center rounded-[5px] border border-da-control bg-da-surface text-da-ink',
          'transition-[color,background-color,border-color,scale] duration-(--da-spring-tactile-dur) ease-(--da-spring-tactile) motion-safe:group-active/checkbox:scale-95',
          'group-hover/checkbox:border-da-ink-3 group-focus-visible/checkbox:ring-[3px] group-focus-visible/checkbox:ring-da-ring group-aria-invalid/checkbox:border-da-danger',
          partial
            ? 'border-da-action bg-da-action text-da-on-action'
            : 'group-data-[state=checked]/checkbox:border-da-action group-data-[state=checked]/checkbox:bg-da-action group-data-[state=checked]/checkbox:text-da-on-action',
        )}
      >
        <CheckboxPrimitive.Indicator forceMount={mixed ? true : undefined} data-slot="checkbox-indicator" asChild>
          <motion.span
            initial={{ opacity: 0, scale: 0.65 }}
            animate={{ opacity: 1, scale: 1 }}
            transition={DA_SPRINGS.tactile}
            className="grid place-content-center text-current"
          >
            {partial ? (
              <Minus className="size-3.5" aria-hidden="true" />
            ) : (
              <Check className="size-3.5" aria-hidden="true" />
            )}
          </motion.span>
        </CheckboxPrimitive.Indicator>
      </span>
    </CheckboxPrimitive.Root>
  );
}

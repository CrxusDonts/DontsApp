import { Check, Minus } from 'lucide-react';
import { Checkbox as CheckboxPrimitive } from 'radix-ui';
import { type ComponentProps, useLayoutEffect, useRef } from 'react';
import { cn } from './cn';

export function Checkbox({
  className,
  mixed = false,
  ref,
  ...props
}: ComponentProps<typeof CheckboxPrimitive.Root> & { mixed?: boolean }) {
  const button = useRef<HTMLButtonElement | null>(null);
  useLayoutEffect(() => {
    const native = button.current?.nextElementSibling;
    if (native instanceof HTMLInputElement) native.indeterminate = mixed || props.checked === 'indeterminate';
  }, [mixed, props.checked]);
  return (
    <CheckboxPrimitive.Root
      data-slot="checkbox"
      ref={node => {
        button.current = node;
        if (typeof ref === 'function') ref(node);
        else if (ref) ref.current = node;
      }}
      className={cn(
        'peer relative inline-flex size-4 shrink-0 cursor-pointer items-center justify-center rounded-[6px] border border-da-control bg-da-glass-solid/90 p-0 text-da-ink outline-none focus-visible:outline-hidden',
        'transition-[color,background-color,border-color,transform] duration-(--da-dur-fast) ease-(--da-ease-out) hover:border-da-line-strong focus-visible:border-da-amber focus-visible:ring-[3px] focus-visible:ring-da-ring aria-invalid:border-da-danger motion-safe:active:scale-95',
        'disabled:cursor-not-allowed disabled:opacity-50 data-[state=checked]:border-da-primary data-[state=checked]:bg-da-primary data-[state=checked]:text-da-on-primary',
        'data-[state=indeterminate]:border-da-primary data-[state=indeterminate]:bg-da-primary data-[state=indeterminate]:text-da-on-primary',
        // 扩大触控命中区，保留 16px 的视觉尺寸。
        "pointer-coarse:after:absolute pointer-coarse:after:top-1/2 pointer-coarse:after:left-1/2 pointer-coarse:after:min-h-11 pointer-coarse:after:min-w-11 pointer-coarse:after:-translate-x-1/2 pointer-coarse:after:-translate-y-1/2 pointer-coarse:after:content-['']",
        className,
      )}
      {...props}
      {...(mixed ? { 'aria-checked': 'mixed' as const } : {})}
    >
      <CheckboxPrimitive.Indicator
        forceMount={mixed ? true : undefined}
        data-slot="checkbox-indicator"
        className="grid place-content-center text-current motion-safe:animate-[da-check-pop_140ms_var(--da-ease-out)]"
      >
        {mixed ? <Minus className="size-3.5" aria-hidden="true" /> : <Check className="size-3.5" aria-hidden="true" />}
      </CheckboxPrimitive.Indicator>
    </CheckboxPrimitive.Root>
  );
}

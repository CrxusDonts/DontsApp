import { LayoutGroup, motion } from 'motion/react';
import { ToggleGroup } from 'radix-ui';
import { useId } from 'react';
import { cn } from './cn';
import { DA_SPRINGS } from './motion';

export type SegmentedProps<T extends string> = {
  value: T;
  onValueChange: (value: T) => void;
  options: ReadonlyArray<{ value: T; label: string; disabled?: boolean }>;
  'aria-label': string;
  size?: 'sm' | 'md';
  fullWidth?: boolean;
  className?: string;
};

export function Segmented<T extends string>({
  value,
  onValueChange,
  options,
  'aria-label': label,
  size = 'md',
  fullWidth = false,
  className,
}: SegmentedProps<T>) {
  const id = useId();
  const layoutId = `da-segmented-pill-${id}`;

  return (
    <LayoutGroup id={id}>
      <ToggleGroup.Root
        type="single"
        data-slot="segmented"
        aria-label={label}
        value={value}
        onValueChange={next => {
          const option = options.find(option => option.value === next);
          if (option) onValueChange(option.value);
        }}
        className={cn(
          'relative isolate inline-flex w-fit items-center rounded-full border-0 bg-da-well p-0.5',
          fullWidth && 'w-full',
          className,
        )}
      >
        {options.map(option => {
          const selected = option.value === value;
          return (
            <ToggleGroup.Item
              key={option.value}
              value={option.value}
              disabled={option.disabled}
              onKeyDown={event => {
                if (event.nativeEvent.isComposing) {
                  event.stopPropagation();
                  return;
                }
                if (!['ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(event.key)) return;
                event.preventDefault();
                const enabled = options.filter(item => !item.disabled);
                const current = enabled.findIndex(item => item.value === option.value);
                const next =
                  event.key === 'Home'
                    ? enabled[0]
                    : event.key === 'End'
                      ? enabled.at(-1)
                      : enabled[(current + (event.key === 'ArrowRight' ? 1 : -1) + enabled.length) % enabled.length];
                if (next) {
                  const buttons =
                    event.currentTarget.parentElement?.querySelectorAll<HTMLButtonElement>(
                      '[data-slot="segmented-item"]',
                    );
                  buttons?.[options.indexOf(next)]?.focus();
                  onValueChange(next.value);
                }
              }}
              data-slot="segmented-item"
              className={cn(
                'relative inline-flex shrink-0 cursor-pointer items-center justify-center whitespace-nowrap rounded-full border-0 bg-transparent px-3 font-medium text-da-ink-2 outline-none focus-visible:outline-hidden',
                "transition-colors duration-(--da-dur-fast) hover:text-da-ink focus-visible:z-10 focus-visible:ring-[3px] focus-visible:ring-da-ring disabled:cursor-not-allowed disabled:opacity-50 pointer-coarse:after:absolute pointer-coarse:after:-inset-1.5 pointer-coarse:after:content-['']",
                'data-[state=on]:font-semibold data-[state=on]:text-da-ink forced-colors:data-[state=on]:border forced-colors:data-[state=on]:border-current',
                fullWidth && 'flex-1',
                size === 'sm' ? 'h-6 text-[12px] pointer-coarse:h-8' : 'h-7 text-[13px] pointer-coarse:h-8',
              )}
            >
              {selected ? (
                <motion.span
                  aria-hidden="true"
                  data-slot="selection-indicator"
                  layoutId={layoutId}
                  transition={DA_SPRINGS.snappy}
                  className="pointer-events-none absolute inset-0 z-0 rounded-full bg-(--da-segment-thumb) shadow-da-segment"
                />
              ) : null}
              <span className="relative z-1">{option.label}</span>
            </ToggleGroup.Item>
          );
        })}
      </ToggleGroup.Root>
    </LayoutGroup>
  );
}

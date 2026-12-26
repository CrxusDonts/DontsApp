import { LayoutGroup, motion } from 'motion/react';
import { useId } from 'react';
import { cn } from './cn';
import { DA_SPRINGS } from './motion';
import { RadioGroup, RadioItem } from './radio-group';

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
      <RadioGroup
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
            <RadioItem
              key={option.value}
              value={option.value}
              disabled={option.disabled}
              data-slot="segmented-item"
              className={cn(
                'relative inline-flex shrink-0 cursor-pointer items-center justify-center whitespace-nowrap rounded-full border-0 bg-transparent px-3 font-medium text-da-ink-2 outline-none focus-visible:outline-hidden',
                'transition-colors duration-(--da-dur-fast) hover:text-da-ink focus-visible:z-10 focus-visible:ring-[3px] focus-visible:ring-da-ring disabled:cursor-not-allowed disabled:opacity-50 pointer-coarse:min-h-11 pointer-coarse:min-w-11',
                'data-[state=on]:font-semibold data-[state=on]:text-da-ink forced-colors:data-[state=on]:border forced-colors:data-[state=on]:border-current',
                fullWidth && 'flex-1',
                size === 'sm' ? 'h-6 text-[12px]' : 'h-7 text-[13px]',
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
            </RadioItem>
          );
        })}
      </RadioGroup>
    </LayoutGroup>
  );
}

import { ToggleGroup } from 'radix-ui';
import { type ComponentProps, useRef } from 'react';

export function RadioItem(props: ComponentProps<typeof ToggleGroup.Item>) {
  return <ToggleGroup.Item {...props} data-choice={props.value} />;
}

type Props = Omit<ComponentProps<typeof ToggleGroup.Root>, 'type' | 'defaultValue' | 'value' | 'onValueChange'> & {
  value: string;
  onValueChange: (value: string) => void;
};

/** Radix moves focus asynchronously. Select on arrival even when keyup happens first. */
export function RadioGroup({ value, onValueChange, ...props }: Props) {
  const navigatingFrom = useRef<EventTarget | null>(null);
  return (
    <ToggleGroup.Root
      {...props}
      type="single"
      value={value}
      onValueChange={next => {
        if (next) onValueChange(next);
      }}
      onKeyDownCapture={event => {
        navigatingFrom.current = null;
        if (event.nativeEvent.isComposing || event.nativeEvent.keyCode === 229) {
          event.stopPropagation();
          return;
        }
        if (event.altKey || event.metaKey || event.ctrlKey || event.shiftKey) return;
        if (['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', 'Home', 'End'].includes(event.key)) {
          navigatingFrom.current = event.target;
        }
      }}
      onPointerDownCapture={() => {
        navigatingFrom.current = null;
      }}
      onFocusCapture={event => {
        const previous = navigatingFrom.current;
        navigatingFrom.current = null;
        const next = event.target.dataset.choice;
        if (previous && previous === event.relatedTarget && next !== undefined && next !== value) {
          onValueChange(next);
        }
      }}
    />
  );
}

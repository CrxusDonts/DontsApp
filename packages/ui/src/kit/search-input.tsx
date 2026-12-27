import { Search, X } from 'lucide-react';
import { type RefObject, useRef, useState } from 'react';
import { IconButton } from './button';
import { cn } from './cn';
import { Input, type InputProps } from './input';

type SearchInputProps = Pick<
  InputProps,
  'id' | 'aria-describedby' | 'aria-invalid' | 'aria-label' | 'className' | 'disabled' | 'onKeyDown' | 'placeholder'
> & {
  ref?: RefObject<HTMLInputElement | null>;
  clearLabel: string;
  value: string;
  onValueChange: (value: string) => void;
  /** Only run debounced searches after the input method commits the text. */
  onQueryChange?: (value: string) => void;
  onClear?: () => void;
};

/** The same field frame is used by the workspace search trigger and inline filters. */
export function SearchInput({
  ref,
  className,
  clearLabel,
  value,
  disabled,
  onValueChange,
  onQueryChange,
  onClear,
  ...props
}: SearchInputProps) {
  const fallback = useRef<HTMLInputElement>(null);
  const input = ref ?? fallback;
  const [composing, setComposing] = useState(false);
  return (
    <div
      data-slot="search-input"
      className={cn(
        'da-soft-search h-9 min-w-0 cursor-text pointer-coarse:min-h-11',
        disabled && 'pointer-events-none opacity-50',
        className,
      )}
      onPointerDown={event => {
        if (event.target === event.currentTarget && event.button === 0) {
          event.preventDefault();
          input.current?.focus({ preventScroll: true });
        }
      }}
    >
      <Search aria-hidden="true" size={14} className="pointer-events-none shrink-0" />
      <Input
        {...props}
        ref={input}
        variant="inline"
        type="search"
        autoCorrect="off"
        autoCapitalize="none"
        spellCheck={false}
        className="h-full flex-1 text-left text-[13px] disabled:opacity-100 [&::-webkit-search-cancel-button]:appearance-none"
        value={value}
        disabled={disabled}
        onChange={event => {
          const next = event.currentTarget.value;
          onValueChange(next);
          if (!composing) onQueryChange?.(next);
        }}
        onCompositionStart={() => setComposing(true)}
        onCompositionEnd={event => {
          setComposing(false);
          onQueryChange?.(event.currentTarget.value);
        }}
      />
      {value && !composing && (
        <IconButton
          size="sm"
          label={clearLabel}
          icon={<X aria-hidden="true" size={14} />}
          className="-mr-2 shrink-0"
          disabled={disabled}
          onMouseDown={event => event.preventDefault()}
          onClick={() => {
            onValueChange('');
            if (onClear) onClear();
            else onQueryChange?.('');
            input.current?.focus({ preventScroll: true });
          }}
        />
      )}
    </div>
  );
}

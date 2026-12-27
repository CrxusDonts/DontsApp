import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Input } from '@dontsapp/ui/kit/input';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { FloatingPortal, useInteractions, useListNavigation } from '@floating-ui/react';
import { Hash } from 'lucide-react';
import { motion } from 'motion/react';
import { useId, useLayoutEffect, useRef, useState } from 'react';
import { useAnchoredPanel } from './use-anchored-panel';

type TagSuggestionInputProps = {
  value: string;
  suggestions: readonly string[];
  busy: boolean;
  compact?: boolean;
  onChange: (value: string) => void;
  onCommit: (name: string) => void;
  onRemoveLast?: () => void;
};

export function TagSuggestionInput({
  value,
  suggestions,
  busy,
  compact,
  onChange,
  onCommit,
  onRemoveLast,
}: TagSuggestionInputProps) {
  const id = useId();
  const [expanded, setExpanded] = useState(false);
  const [composing, setComposing] = useState(false);
  const [activeIndex, setActiveIndex] = useState<number | null>(null);
  const listRef = useRef<Array<HTMLButtonElement | null>>([]);
  const reduced = usePrefersReducedMotion();
  const open = expanded && !composing && !busy && suggestions.length > 0;
  const { refs, context, floatingStyles, elements } = useAnchoredPanel(open, undefined, setExpanded);
  const navigation = useListNavigation(context, {
    listRef,
    activeIndex,
    onNavigate: setActiveIndex,
    virtual: true,
    loop: true,
    enabled: !composing && !busy && suggestions.length > 0,
  });
  const { getReferenceProps, getFloatingProps } = useInteractions([navigation]);
  const reference = getReferenceProps();
  const key = JSON.stringify(suggestions);
  useLayoutEffect(() => {
    listRef.current.length = suggestions.length;
    setActiveIndex(null);
  }, [key, suggestions.length, value]);

  function close() {
    setActiveIndex(null);
    setExpanded(false);
  }
  function commit(name: string) {
    if (busy || composing) return;
    close();
    onCommit(name);
  }
  const selected = open && activeIndex !== null ? suggestions[activeIndex] : undefined;
  return (
    <div className={compact ? 'relative inline-flex items-center' : 'tag-combobox grid min-w-0 gap-2'}>
      {compact ? (
        <Hash size={11} className="pointer-events-none absolute left-2.5 text-da-ink-3" aria-hidden />
      ) : (
        <label className="text-xs font-medium text-da-fg-muted" htmlFor={id}>
          添加标签
        </label>
      )}
      <Input
        {...reference}
        ref={refs.setReference}
        id={id}
        type="text"
        role="combobox"
        aria-label="添加标签"
        aria-autocomplete="list"
        aria-expanded={open}
        aria-controls={open ? id + '-list' : undefined}
        aria-activedescendant={selected !== undefined ? id + '-' + activeIndex : undefined}
        aria-busy={busy}
        autoComplete="off"
        placeholder={compact ? '添加标签' : '输入标签名，按回车添加…'}
        className={compact ? 'h-7 w-28 border-0 bg-da-well pr-2.5 pl-6 text-[12px]' : undefined}
        disabled={compact && busy}
        value={value}
        onFocus={() => setExpanded(true)}
        onClick={() => setExpanded(true)}
        onBlur={close}
        onChange={event => {
          onChange(event.target.value);
          setExpanded(true);
        }}
        onCompositionStart={() => setComposing(true)}
        onCompositionEnd={() => setComposing(false)}
        onKeyDown={event => {
          if (composing || isImeComposing(event)) {
            event.stopPropagation();
            return;
          }
          if (event.key === 'Escape' && open) {
            event.preventDefault();
            event.stopPropagation();
            close();
          } else if (event.key === 'Enter' || (!compact && event.key === ',')) {
            event.preventDefault();
            commit(event.key === 'Enter' ? (selected ?? value) : value);
          } else if (event.key === 'Backspace' && !value && onRemoveLast && !busy) {
            event.preventDefault();
            onRemoveLast();
          } else if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
            navigation.reference?.onKeyDown?.(event);
          }
        }}
      />
      {open && (
        <FloatingPortal root={elements.domReference?.closest<HTMLElement>('[role="dialog"]') ?? undefined}>
          <div
            {...getFloatingProps()}
            ref={refs.setFloating}
            style={{ ...floatingStyles, width: compact ? 192 : elements.domReference?.clientWidth }}
            role="listbox"
            id={id + '-list'}
            aria-label={compact ? '已有标签建议' : '标签建议'}
            className="tag-suggestions da-glass-chrome z-[95] box-border max-h-[min(15rem,var(--available-height))] overflow-y-auto overscroll-contain rounded-da-panel p-1.5 font-da-ui text-da-ink [--da-elevation:var(--da-shadow-overlay)]"
          >
            <motion.div
              initial={reduced ? false : { opacity: 0, y: 4 }}
              animate={{ opacity: 1, y: 0 }}
              transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
              className="grid min-w-0 gap-0.5"
            >
              {suggestions.map((name, index) => (
                <Button
                  key={name}
                  ref={item => {
                    listRef.current[index] = item;
                  }}
                  id={id + '-' + index}
                  variant="ghost"
                  type="button"
                  role="option"
                  tabIndex={-1}
                  aria-selected={activeIndex === index}
                  className={cn(
                    'h-auto min-h-9 min-w-0 justify-start whitespace-normal rounded-da-ribbon px-2.5 py-2 text-left text-xs font-normal wrap-anywhere aria-selected:bg-da-well aria-selected:text-da-accent-fg',
                    compact && 'gap-1.5',
                  )}
                  onMouseDown={event => event.preventDefault()}
                  onPointerMove={event => {
                    if (event.pointerType !== 'touch') setActiveIndex(index);
                  }}
                  onClick={() => commit(name)}
                >
                  {compact && <Hash size={11} className="shrink-0 text-da-ink-3" aria-hidden />}
                  {name}
                </Button>
              ))}
            </motion.div>
          </div>
        </FloatingPortal>
      )}
    </div>
  );
}

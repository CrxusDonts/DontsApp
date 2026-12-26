import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { cn } from '@dontsapp/ui/kit/cn';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { ArrowUpIcon, ListPlus, SquareIcon } from 'lucide-react';
import { motion } from 'motion/react';
import type * as React from 'react';

type ComposerProps = Omit<React.ComponentProps<'form'>, 'onSubmit'> & {
  textarea: React.ComponentPropsWithRef<'textarea'>;
  onSubmit: (refocus: boolean) => void;
  busy: boolean;
  onStop: (() => void) | undefined;
  stopDisabled: boolean;
  stopLabel: string;
  canSend: boolean;
  showSend: boolean;
  sendLabel: string;
  toolbar: React.ReactNode;
};

function Composer({
  textarea,
  onSubmit,
  busy,
  stopLabel,
  onStop,
  stopDisabled,
  sendLabel,
  showSend,
  canSend,
  toolbar,
  children,
  className,
  ...props
}: ComposerProps) {
  const reduced = usePrefersReducedMotion();
  const SendIcon = busy ? ListPlus : ArrowUpIcon;
  const action =
    'relative grid size-8 shrink-0 cursor-pointer place-items-center rounded-full border-0 outline-none transition-[background-color,color,opacity] duration-(--da-dur-fast) ease-out focus-visible:ring-3 focus-visible:ring-da-ring disabled:cursor-default disabled:bg-da-well disabled:text-da-ink-3 pointer-coarse:min-h-11 pointer-coarse:min-w-11';

  return (
    <form
      data-slot="prompt-input"
      data-busy={busy}
      onSubmit={event => {
        event.preventDefault();
        if (canSend && showSend) onSubmit(!!(event.nativeEvent as SubmitEvent).submitter);
      }}
      className={cn(
        'da-glass-panel relative grid min-w-0 grid-cols-1 gap-1 rounded-da-hero-panel p-2.5 transition-[box-shadow,transform] duration-(--da-spring-snappy-dur) ease-(--da-spring-snappy) focus-within:ring-1 focus-within:ring-da-ring data-[over]:ring-2 data-[over]:ring-da-glow motion-safe:data-[over]:scale-[1.006]',
        className,
      )}
      {...props}
    >
      {children}
      <textarea
        {...textarea}
        className={cn(
          'block max-h-[184px] min-h-11 w-full resize-none border-0 bg-transparent px-1.5 py-1 text-sm leading-relaxed text-da-ink caret-da-glow outline-none placeholder:text-da-fg-muted [field-sizing:content] max-md:text-base',
          textarea.className,
        )}
        onKeyDown={event => {
          textarea.onKeyDown?.(event);
          if (event.defaultPrevented || event.isPropagationStopped() || isImeComposing(event)) return;
          if (event.key === 'Enter' && !event.shiftKey) {
            event.preventDefault();
            if (canSend && showSend) onSubmit(false);
          }
        }}
      />
      <div className="flex min-w-0 flex-wrap items-center justify-end gap-1.5 @max-[380px]:gap-1 pointer-coarse:gap-2">
        {toolbar}
        {busy && onStop && (
          <motion.button
            type="button"
            onClick={onStop}
            aria-label={stopLabel}
            title={stopLabel}
            disabled={stopDisabled}
            {...(stopDisabled || reduced ? {} : { whileTap: { scale: 0.97, opacity: 0.7 } })}
            transition={DA_SPRINGS.tactile}
            className={cn(action, 'bg-da-well text-da-ink hover:bg-da-hover')}
          >
            <SquareIcon aria-hidden className="size-3 fill-current" />
          </motion.button>
        )}
        {showSend && (
          <motion.button
            type="submit"
            disabled={!canSend}
            aria-label={sendLabel}
            title={sendLabel}
            {...(!canSend || reduced ? {} : { whileTap: { scale: 0.97, opacity: 0.7 } })}
            transition={DA_SPRINGS.tactile}
            className={cn(action, 'bg-da-glow text-da-on-glow hover:bg-da-glow-hover')}
          >
            <SendIcon aria-hidden className="size-[18px]" />
          </motion.button>
        )}
      </div>
    </form>
  );
}

export { Composer };

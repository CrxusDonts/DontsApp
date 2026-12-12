import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { cn } from '@dontsapp/ui/kit/cn';
import { ArrowUpIcon, ListPlus, SquareIcon } from 'lucide-react';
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
  const SendIcon = busy ? ListPlus : ArrowUpIcon;
  const action =
    "relative grid size-8 shrink-0 cursor-pointer place-items-center rounded-full border-0 bg-kb-glow text-kb-on-glow outline-none transition-[background-color,color,scale] duration-(--kb-dur-fast) ease-dm hover:bg-kb-glow-hover focus-visible:ring-3 focus-visible:ring-kb-ring motion-safe:active:scale-[0.97] disabled:cursor-default disabled:bg-kb-well disabled:text-kb-ink-3 pointer-coarse:after:absolute pointer-coarse:after:-inset-1.5 pointer-coarse:after:content-['']";

  return (
    <form
      data-slot="prompt-input"
      data-busy={busy}
      onSubmit={event => {
        event.preventDefault();
        if (canSend && showSend) onSubmit(!!(event.nativeEvent as SubmitEvent).submitter);
      }}
      className={cn(
        'kb-glass-panel relative grid min-w-0 grid-cols-1 gap-1 rounded-kb-hero-panel p-2.5 transition-shadow duration-200 ease-dm focus-within:ring-1 focus-within:ring-kb-ring data-[over]:ring-2 data-[over]:ring-kb-glow',
        className,
      )}
      {...props}
    >
      {children}
      <textarea
        {...textarea}
        className={cn(
          'block max-h-[184px] min-h-11 w-full resize-none border-0 bg-transparent px-1.5 py-1 text-sm leading-relaxed text-kb-ink caret-kb-glow outline-none placeholder:text-kb-fg-muted [field-sizing:content] max-md:text-base',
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
      <div className="flex min-w-0 items-center gap-1.5 @max-[380px]:gap-1">
        {toolbar}
        {busy && onStop && (
          <button
            type="button"
            onClick={onStop}
            aria-label={stopLabel}
            title={stopLabel}
            disabled={stopDisabled}
            className={action}
          >
            <SquareIcon aria-hidden className="size-3 fill-current" />
          </button>
        )}
        {showSend && (
          <button type="submit" disabled={!canSend} aria-label={sendLabel} title={sendLabel} className={action}>
            <SendIcon aria-hidden className="size-[18px]" />
          </button>
        )}
      </div>
    </form>
  );
}

export { Composer };

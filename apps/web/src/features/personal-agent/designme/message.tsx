import { cn } from '@dontsapp/ui/kit/cn';
import { type ComponentProps, createContext, useContext } from 'react';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';

type From = 'user' | 'assistant' | 'task' | 'system';
const MessageContext = createContext<From>('assistant');

export function Message({ className, from = 'assistant', ...props }: ComponentProps<'div'> & { from?: From }) {
  return (
    <MessageContext.Provider value={from}>
      <div
        data-slot="message"
        data-from={from}
        className={cn('group/message flex w-full min-w-0 gap-3', from === 'user' && 'flex-row-reverse', className)}
        {...props}
      />
    </MessageContext.Provider>
  );
}

export function MessageContent({ className, ...props }: ComponentProps<'div'>) {
  const from = useContext(MessageContext);
  return (
    <div
      data-slot="message-content"
      className={cn(
        'grid min-w-0 grid-cols-1 gap-3 text-[15px] leading-relaxed text-da-ink',
        from === 'user' ? 'max-w-[86%] rounded-(--dm-r-card) bg-da-well px-4 py-2.5' : 'flex-1',
        className,
      )}
      {...props}
    />
  );
}

export function LiveAnswer({ className, ...props }: ComponentProps<'div'>) {
  return (
    <div
      aria-label="Agent 回答"
      data-dm="live-answer"
      className={cn(
        'w-full min-w-0 text-[15px] leading-[1.8] text-da-ink [overflow-wrap:anywhere] sm:text-[16px]',
        '[&>*:first-child]:mt-0 [&>*:last-child]:mb-0 [&_p]:my-3 [&_h1]:mb-4 [&_h1]:text-xl [&_h1]:font-semibold [&_h1]:text-balance [&_h2]:mt-6 [&_h2]:text-lg [&_h2]:font-semibold [&_h2]:text-balance [&_h3]:mt-5 [&_h3]:font-semibold [&_h3]:text-balance',
        '[&_ul]:my-3 [&_ul]:list-disc [&_ul]:space-y-1.5 [&_ul]:ps-5 [&_ol]:my-3 [&_ol]:list-decimal [&_ol]:space-y-1.5 [&_ol]:ps-5',
        '[&_:not(pre)>code]:rounded-md [&_:not(pre)>code]:bg-da-well [&_:not(pre)>code]:px-1.5 [&_:not(pre)>code]:py-0.5 [&_:not(pre)>code]:font-mono [&_:not(pre)>code]:text-[0.88em] [&_a]:text-da-accent-fg [&_a]:underline-offset-2',
        className,
      )}
      {...props}
    />
  );
}

export function MessageActions({ className, children, ...props }: ComponentProps<'div'>) {
  const answer = useContext(MessageContext) === 'assistant';
  return (
    <div
      data-slot="message-actions"
      data-dm={answer ? 'answer-action-bar' : undefined}
      className={cn(
        'flex w-fit min-w-0 max-w-full flex-wrap items-center transition-opacity duration-(--da-dur-fast) empty:hidden',
        answer
          ? 'gap-1 data-[latest=false]:opacity-75 group-hover/message:data-[latest=false]:opacity-100 group-focus-within/message:data-[latest=false]:opacity-100'
          : 'gap-px opacity-0 group-hover/message:opacity-100 group-focus-within/message:opacity-100 [@media(hover:none)]:opacity-100',
        className,
      )}
      {...props}
    >
      <TooltipProvider delayDuration={150} skipDelayDuration={300}>
        {children}
      </TooltipProvider>
    </div>
  );
}

export function MessageAction({ label, className, children, ...props }: ComponentProps<'button'> & { label: string }) {
  return (
    <Tooltip content={label}>
      <button
        type="button"
        aria-label={label}
        className={cn(
          'grid size-7 cursor-pointer place-items-center rounded-da-ribbon text-da-fg-muted transition-colors duration-(--da-dur-fast) hover:bg-da-hover hover:text-da-fg focus-visible:ring-2 focus-visible:ring-da-ring pointer-coarse:min-h-10 pointer-coarse:min-w-10 [&_svg]:size-3.5',
          className,
        )}
        {...props}
      >
        {children}
      </button>
    </Tooltip>
  );
}

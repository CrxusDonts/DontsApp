import { cn } from '@dontsapp/ui/kit/cn';
import { DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { ArrowDownIcon } from 'lucide-react';
import { AnimatePresence, motion } from 'motion/react';
import type * as React from 'react';

// Only newly displayed controls and staged messages enter. Changing the preference cannot replay a mounted item.
export const conversationArrival =
  'motion-safe:starting:opacity-60 motion-safe:transition-opacity motion-safe:duration-(--da-dur-overlay) motion-safe:ease-out';

type ConversationProps = React.ComponentProps<'div'> & {
  viewport: React.ComponentPropsWithRef<'div'>;
  atBottom: boolean;
  scrollToBottom: () => void;
};

function Conversation({ viewport, atBottom, scrollToBottom, className, children, ...props }: ConversationProps) {
  const reduced = usePrefersReducedMotion();
  return (
    <div data-slot="conversation" className={cn('relative flex min-h-0 min-w-0 flex-col', className)}>
      <div
        {...viewport}
        role="log"
        aria-live="polite"
        className={cn(
          // Keep absolutely positioned message content inside this scroll container.
          'relative min-h-0 min-w-0 w-full flex-1 overflow-x-hidden overflow-y-auto scroll-pb-4',
          atBottom && '[mask-image:linear-gradient(transparent,black_16px)]',
        )}
        {...props}
      >
        {children}
      </div>
      <AnimatePresence>
        {!atBottom && (
          <motion.div
            key="scroll-dock"
            data-slot="conversation-scroll-dock"
            initial={reduced ? false : { opacity: 0, y: 8, scale: 0.92 }}
            animate={{ opacity: 1, y: 0, scale: 1 }}
            {...(reduced
              ? {}
              : {
                  exit: { opacity: 0, y: 8, scale: 0.92, transition: { duration: DA_DURATIONS.fast, ease: 'easeIn' } },
                })}
            transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
            className="pointer-events-none absolute inset-x-0 bottom-0 flex h-11 items-center justify-end px-4 sm:px-6"
          >
            <ConversationScrollButton scrollToBottom={scrollToBottom} />
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}

function ConversationContent({ className, ...props }: React.ComponentProps<'div'>) {
  return (
    <div data-slot="conversation-content" className={cn('grid min-w-0 grid-cols-1 gap-6 p-4', className)} {...props} />
  );
}

function ConversationScrollButton({ scrollToBottom }: { scrollToBottom: () => void }) {
  const reduced = usePrefersReducedMotion();
  return (
    <motion.button
      type="button"
      onClick={scrollToBottom}
      {...(reduced ? {} : { whileTap: { scale: 0.97, opacity: 0.7 } })}
      transition={DA_SPRINGS.tactile}
      className="dm-panel pointer-events-auto relative flex h-8 shrink-0 cursor-pointer self-center items-center justify-center gap-1 rounded-da-ribbon px-3 text-xs font-medium text-da-ink outline-none hover:bg-da-hover focus-visible:ring-[3px] focus-visible:ring-da-ring pointer-coarse:after:absolute pointer-coarse:after:-inset-1.5 pointer-coarse:after:content-['']"
    >
      <ArrowDownIcon className="size-3.5" /> 回到最新
    </motion.button>
  );
}

export { Conversation, ConversationContent };

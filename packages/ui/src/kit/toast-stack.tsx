import { AlertCircle, CheckCircle2, X } from 'lucide-react';
import { AnimatePresence, motion } from 'motion/react';
import type { ReactNode } from 'react';
import { IconButton } from './button';
import { DA_DURATIONS, DA_SPRINGS, usePrefersReducedMotion } from './motion';

/** Controlled receipts: callers own expiry and retry; every persistent error remains visible. */
export function ToastStack({
  items,
  onDismiss,
}: {
  items: readonly { id: string; tone: 'success' | 'error'; content: ReactNode; action?: ReactNode | undefined }[];
  onDismiss: (id: string) => void;
}) {
  const reduced = usePrefersReducedMotion();

  return (
    <ul aria-label="通知" className="m-0 flex w-full list-none flex-col items-center gap-2 p-0">
      <AnimatePresence mode="popLayout" initial={false}>
        {items.map(item => (
          <motion.li
            key={item.id}
            layout="position"
            initial={reduced ? false : { opacity: 0, scale: 0.96, y: -8 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={
              reduced
                ? { opacity: 0, transition: { duration: 0 } }
                : { opacity: 0, scale: 0.96, y: -6, transition: { duration: DA_DURATIONS.fast, ease: 'easeIn' } }
            }
            transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
            className="da-glass-chrome da-tabular [--da-elevation:var(--da-shadow-overlay)] pointer-events-auto flex max-w-full shrink-0 items-center gap-2.5 rounded-full px-4 py-2 text-[13px] text-da-ink data-[tone=error]:border-da-danger/40 data-[tone=error]:text-da-danger"
            data-tone={item.tone}
            role={item.tone === 'error' ? 'alert' : 'status'}
          >
            {item.tone === 'error' ? (
              <AlertCircle aria-hidden="true" className="size-4 shrink-0 text-da-danger" />
            ) : (
              <CheckCircle2 aria-hidden="true" className="size-4 shrink-0 text-da-success" />
            )}
            <div className="min-w-0 flex-1 [overflow-wrap:anywhere]">{item.content}</div>
            {item.action}
            <IconButton
              label="关闭通知"
              size="sm"
              icon={<X aria-hidden="true" />}
              className="text-inherit hover:bg-da-hover hover:text-inherit"
              onClick={() => onDismiss(item.id)}
            />
          </motion.li>
        ))}
      </AnimatePresence>
    </ul>
  );
}

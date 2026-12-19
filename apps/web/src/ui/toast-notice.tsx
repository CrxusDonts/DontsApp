import { IconButton } from '@dontsapp/ui/kit/button';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { AlertCircle, Info, X as XIcon } from 'lucide-react';
import { motion } from 'motion/react';
import type { ReactNode } from 'react';
import { createPortal } from 'react-dom';

export function toastViewport(): HTMLElement {
  const existing = document.getElementById('dontsapp-toast-viewport');
  if (existing) return existing;
  const viewport = document.createElement('div');
  viewport.id = 'dontsapp-toast-viewport';
  viewport.className =
    'fixed inset-x-4 max-md:top-[calc(3.5rem+max(env(safe-area-inset-top,0px),var(--mobile-safe-top,0px)))] md:bottom-[max(1.25rem,env(safe-area-inset-bottom,0px),var(--mobile-safe-bottom,0px))] z-[90] mx-auto flex max-h-[calc(100dvh-2rem)] flex-col items-center gap-2 overflow-y-auto pointer-events-none font-da-ui';
  document.body.append(viewport);
  return viewport;
}

/** Presentation only: callers own expiry, retry and operation identity. Never moves focus. */
export function ToastNotice({
  children,
  action,
  onDismiss,
  tone = 'info',
}: {
  children: ReactNode;
  action?: ReactNode;
  onDismiss?: () => void;
  tone?: 'info' | 'error';
}) {
  const reduced = usePrefersReducedMotion();
  return createPortal(
    <motion.div
      initial={reduced ? false : { opacity: 0, y: 4, scale: 0.985 }}
      animate={{ opacity: 1, y: 0, scale: 1 }}
      transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
      className="da-glass-chrome da-tabular [--da-elevation:var(--da-shadow-overlay)] pointer-events-auto flex max-w-full shrink-0 items-center gap-2.5 rounded-full px-4 py-2 text-[13px] leading-relaxed text-da-ink data-[tone=error]:border-da-danger/40 data-[tone=error]:text-da-danger"
      data-tone={tone}
      role={tone === 'error' ? 'alert' : 'status'}
    >
      {tone === 'error' ? (
        <AlertCircle aria-hidden="true" className="size-4 shrink-0 text-da-danger" />
      ) : (
        <Info aria-hidden="true" className="size-4 shrink-0 text-da-ink-2" />
      )}
      <div className="min-w-0 [overflow-wrap:anywhere] [&_.text-da-fg-muted]:text-inherit [&_.text-da-fg-muted]:opacity-80">
        {children}
      </div>
      {action && (
        <span className="shrink-0 [&_button]:rounded-full [&_button]:border-transparent [&_button]:bg-transparent [&_button]:text-inherit [&_button]:underline [&_button]:hover:bg-da-hover">
          {action}
        </span>
      )}
      {onDismiss === undefined ? null : (
        <IconButton
          label="关闭通知"
          size="sm"
          className="text-inherit hover:bg-da-hover hover:text-inherit"
          icon={<XIcon size={16} aria-hidden="true" />}
          onClick={onDismiss}
        />
      )}
    </motion.div>,
    toastViewport(),
  );
}

import { cn as twMerge } from '@dontsapp/ui/kit/cn';
import type { ReactNode } from 'react';

export function InlineNotice({
  tone = 'info',
  children,
  action,
  className,
}: {
  tone?: 'info' | 'error' | 'success';
  children: ReactNode;
  action?: ReactNode;
  className?: string;
}) {
  return (
    <div
      role={tone === 'error' ? 'alert' : 'status'}
      className={twMerge(
        'flex flex-wrap items-start gap-3 rounded-da-tile px-4 py-3 text-[13px] leading-6 text-da-ink',
        tone === 'info' && 'da-glass-panel',
        tone === 'error' && 'border-[0.5px] border-solid border-da-danger/30 bg-da-danger-tint text-da-danger',
        tone === 'success' && 'border-[0.5px] border-solid border-da-success/30 bg-da-success-tint text-da-success',
        className,
      )}
    >
      <div className="min-w-0 flex-1">{children}</div>
      {action}
    </div>
  );
}

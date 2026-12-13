import { cn } from '@dontsapp/ui/kit/cn';
import { MessagesSquare, ShieldAlertIcon, ShieldQuestionIcon } from 'lucide-react';
import type * as React from 'react';

type ConfirmationProps = Omit<React.ComponentProps<'div'>, 'title'> & {
  title: React.ReactNode;
  description?: React.ReactNode;
  indicator?: React.ReactNode;
  risk?: 'low' | 'high';
  decision?: boolean;
};

/** Business actions and their durable receipts come from the owning proposal. */
function Confirmation({
  title,
  description,
  indicator,
  risk = 'low',
  decision = false,
  className,
  children,
  ...props
}: ConfirmationProps) {
  const Icon = risk === 'high' ? ShieldAlertIcon : decision ? MessagesSquare : ShieldQuestionIcon;
  return (
    <div
      role="group"
      aria-label="待处理事项"
      data-slot="confirmation"
      data-risk={risk}
      className={cn(
        'dm-panel @container/decision grid w-full min-w-0 grid-cols-1 gap-3 p-4 text-da-ink data-[risk=high]:ring-1 data-[risk=high]:ring-da-danger/35',
        className,
      )}
      {...props}
    >
      <div className="flex min-w-0 flex-wrap items-center gap-2.5">
        <span
          aria-hidden="true"
          className={cn(
            'grid size-8 shrink-0 place-items-center rounded-da-ribbon',
            risk === 'high' ? 'bg-da-danger-tint text-da-danger' : 'bg-da-accent-soft text-da-accent-fg',
          )}
        >
          <Icon className="size-[18px]" />
        </span>
        <div className="grid min-w-0 basis-36 grow grid-cols-1 gap-1">
          <h3 className="m-0 break-words [overflow-wrap:anywhere] text-[15px] font-semibold text-da-ink">{title}</h3>
          {description && (
            <p className="m-0 break-words [overflow-wrap:anywhere] text-[13.5px] text-da-ink-2">{description}</p>
          )}
        </div>
        {indicator}
      </div>
      {children}
    </div>
  );
}

export type { ConfirmationProps };
export { Confirmation };

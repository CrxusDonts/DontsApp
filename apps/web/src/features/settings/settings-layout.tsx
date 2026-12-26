import { cn } from '@dontsapp/ui/kit/cn';
import { type ReactNode, useId } from 'react';

export function SettingsSectionHeader({
  title,
  description,
  badge,
  actions,
}: {
  title: string;
  description: string;
  badge?: ReactNode | undefined;
  actions?: ReactNode | undefined;
}) {
  return (
    <header className="mb-6 flex flex-wrap items-start justify-between gap-3 pb-1">
      <div className="min-w-0 flex-[1_1_14rem]">
        <div className="flex flex-wrap items-center gap-2.5">
          <h1 className="m-0 font-da-ui text-[28px] font-bold tracking-[-0.02em] leading-[1.15] text-balance text-da-ink max-md:text-[34px]">
            {title}
          </h1>
          {badge}
        </div>
        <p className="mt-1.5 mb-0 text-[13.5px] leading-relaxed text-pretty text-da-ink-2">{description}</p>
      </div>
      {actions && <div className="flex shrink-0 flex-wrap items-center gap-2">{actions}</div>}
    </header>
  );
}

export function SettingsGroup({
  title,
  subtitle,
  description,
  icon,
  badge,
  actions,
  footer,
  className,
  children,
}: {
  title?: string | undefined;
  subtitle?: string | undefined;
  description?: string | undefined;
  icon?: ReactNode | undefined;
  badge?: ReactNode | undefined;
  actions?: ReactNode | undefined;
  footer?: ReactNode | undefined;
  className?: string | undefined;
  children: ReactNode;
}) {
  const id = useId();
  const descId = useId();
  return (
    <div
      className={cn('@container/settings mb-6 min-w-0', className)}
      role={title ? 'group' : undefined}
      aria-labelledby={title ? id : undefined}
      aria-describedby={description ? descId : undefined}
    >
      {(title || description || actions || badge) && (
        <div className="mb-2.5 flex min-h-7 flex-wrap items-start justify-between gap-x-3 gap-y-1.5 px-[18px]">
          <div className="min-w-0 flex-[1_1_14rem]">
            {(title || icon || badge) && (
              <div className="flex flex-wrap items-center gap-2">
                {icon && (
                  <span className="inline-flex shrink-0 items-center justify-center text-da-ink-2" aria-hidden="true">
                    {icon}
                  </span>
                )}
                {title && (
                  <h2
                    id={id}
                    aria-label={subtitle ? `${title} · ${subtitle}` : undefined}
                    className="m-0 [overflow-wrap:anywhere] text-[15px] font-semibold leading-5 text-balance text-da-ink-2"
                  >
                    {title}
                    {subtitle && <span className="block text-[12.5px] font-normal">{subtitle}</span>}
                  </h2>
                )}
                {badge}
              </div>
            )}
            {description && (
              <p
                id={descId}
                className="mt-1 mb-0 [overflow-wrap:anywhere] text-[12.5px] leading-relaxed text-pretty text-da-ink-2"
              >
                {description}
              </p>
            )}
          </div>
          {actions && (
            <div className="flex max-w-full flex-wrap items-center gap-1.5 @max-[30rem]/settings:basis-full">
              {actions}
            </div>
          )}
        </div>
      )}
      <div className="da-glass-panel flex flex-1 flex-col overflow-hidden rounded-da-panel">
        <div className="flex-1">{children}</div>
        {footer && (
          <div className="mt-auto border-0 border-t-[0.5px] border-solid border-da-hairline bg-da-well/35 px-[18px] py-2.5 text-[12px] leading-relaxed text-da-ink-2">
            {footer}
          </div>
        )}
      </div>
    </div>
  );
}

export function SettingsRow({
  label,
  description,
  control,
  children,
  htmlFor,
}: {
  label: string;
  description?: ReactNode;
  control?: ReactNode;
  children?: ReactNode;
  htmlFor?: string;
}) {
  return (
    <div
      data-settings-row=""
      className="relative min-h-[54px] px-[18px] py-3.5 after:pointer-events-none after:absolute after:right-0 after:bottom-0 after:left-[18px] after:h-[0.5px] after:bg-da-hairline last:after:hidden"
    >
      <div className={cn('flex flex-wrap justify-between gap-3', description ? 'items-start' : 'items-center')}>
        <div className="min-w-0 flex-[1_1_14rem]">
          {htmlFor ? (
            <label
              htmlFor={htmlFor}
              className="block break-words text-[14px] font-medium text-da-ink [overflow-wrap:anywhere]"
            >
              {label}
            </label>
          ) : (
            <div className="break-words text-[14px] font-medium text-da-ink [overflow-wrap:anywhere]">{label}</div>
          )}
          {description && (
            <p className="mt-1 mb-0 break-words text-[12.5px] leading-relaxed text-pretty text-da-ink-2 [overflow-wrap:anywhere]">
              {description}
            </p>
          )}
        </div>
        {control && <div className="max-w-full shrink-0">{control}</div>}
      </div>
      {children && <div className="mt-3 min-w-0 has-[>[hidden]:only-child]:hidden">{children}</div>}
    </div>
  );
}

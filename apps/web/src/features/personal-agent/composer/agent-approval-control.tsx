import { Button } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { CheckIcon, ChevronDownIcon, ShieldCheckIcon, ZapIcon } from 'lucide-react';

export type ApprovalMode = 'default' | 'bypass';

export function AgentApprovalControl({
  mode,
  onChange,
  disabled,
  busy = false,
  error,
  compact = false,
}: {
  mode: ApprovalMode;
  onChange: (next: ApprovalMode) => void | Promise<unknown>;
  disabled?: boolean | undefined;
  busy?: boolean | undefined;
  error?: string | null | undefined;
  compact?: boolean | undefined;
}) {
  const bypass = mode === 'bypass';
  return (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>
        <Button
          type="button"
          variant="ghost"
          size="sm"
          disabled={disabled || busy}
          aria-label={bypass ? '当前为 Bypass 免审批模式，点击切换' : '当前为默认审批模式，点击切换'}
          title={bypass ? 'Bypass 免审批' : '默认审批'}
          data-approval-mode={mode}
          className={cn(
            'designme-agent h-7 shrink-0 gap-1 rounded-da-ribbon px-2 @max-[400px]:px-1.5 text-xs font-medium transition-colors',
            bypass
              ? 'border-[0.5px] border-da-warning/35 bg-da-warning-tint text-da-warning hover:bg-da-warning-tint/80'
              : 'text-muted-foreground hover:bg-muted hover:text-foreground',
          )}
        >
          {bypass ? (
            <ZapIcon aria-hidden="true" className="size-3.5 shrink-0" />
          ) : (
            <ShieldCheckIcon aria-hidden="true" className="size-3.5 shrink-0" />
          )}
          {compact ? (
            <span className="truncate @max-[320px]:sr-only">{bypass ? 'Bypass' : '审批'}</span>
          ) : (
            <>
              <span className="truncate @max-[480px]:hidden">{bypass ? 'Bypass 免审批' : '默认审批'}</span>
              <span className="hidden truncate @max-[480px]:inline">{bypass ? 'Bypass' : '审批'}</span>
            </>
          )}
          <ChevronDownIcon aria-hidden="true" className={'size-3 shrink-0 opacity-60 @max-[380px]:hidden'} />
        </Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="designme-agent w-64 max-w-[calc(100vw-1.5rem)] rounded-da-tile p-1.5">
        <DropdownMenuLabel className="text-[11px] font-normal text-muted-foreground">
          本对话执行与写入审批策略
        </DropdownMenuLabel>
        {error ? (
          <div
            role="alert"
            className="mx-1 mb-1 rounded-da-ribbon bg-da-danger-tint px-2.5 py-1.5 text-xs text-da-danger"
          >
            {error}
          </div>
        ) : null}
        <DropdownMenuSeparator />
        <DropdownMenuItem
          onSelect={() => {
            if (mode !== 'default') void onChange('default');
          }}
        >
          <ShieldCheckIcon aria-hidden="true" className="mt-0.5 size-4 self-start text-muted-foreground" />
          <div className="min-w-0 flex-1">
            <div className="flex items-center justify-between gap-2 font-medium">
              <span>默认审批</span>
              {mode === 'default' ? <CheckIcon aria-hidden="true" className="size-3.5 text-da-accent-fg" /> : null}
            </div>
            <p className="mt-0.5 text-[11px] leading-snug text-muted-foreground">
              新建、修改文章和外部写入前先暂停确认
            </p>
          </div>
        </DropdownMenuItem>
        <DropdownMenuItem
          onSelect={() => {
            if (mode !== 'bypass') void onChange('bypass');
          }}
        >
          <ZapIcon aria-hidden="true" className="mt-0.5 size-4 self-start text-da-warning" />
          <div className="min-w-0 flex-1">
            <div className="flex items-center justify-between gap-2 font-medium">
              <span>Bypass 免审批</span>
              {mode === 'bypass' ? <CheckIcon aria-hidden="true" className="size-3.5 text-da-accent-fg" /> : null}
            </div>
            <p className="mt-0.5 text-[11px] leading-snug text-muted-foreground">
              文章写入、收集和已授权操作自动执行；提问澄清与新授权仍暂停
            </p>
          </div>
        </DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

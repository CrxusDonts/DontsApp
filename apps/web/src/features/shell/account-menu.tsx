import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button } from '@dontsapp/ui/kit/button';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { Spinner } from '@dontsapp/ui/kit/spinner';
import { ChevronsUpDown, CircleUser, Keyboard, LogOut, Settings, Trash2 } from 'lucide-react';
import { useRef } from 'react';
import { AccountAvatar } from '../auth/account-avatar';
import { useLogout } from '../auth/session-boundary';

export function AccountMenu({
  displayName,
  avatarAssetId,
  onOpenProfile,
  onSettings,
  onOpenTrash,
  onOpenShortcuts,
}: {
  displayName: string;
  avatarAssetId?: string | null | undefined;
  onOpenProfile?: (() => void) | undefined;
  onSettings: () => void;
  onOpenTrash: () => void;
  onOpenShortcuts: () => void;
}) {
  const logout = useLogout();
  const trigger = useRef<HTMLButtonElement>(null);
  const pendingAction = useRef<(() => void) | null>(null);
  const activate = (action: () => void) => {
    // Dialogs opened by an action must capture the persistent account trigger.
    pendingAction.current = action;
  };
  return (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>
        <Button
          ref={trigger}
          variant="ghost"
          aria-label="账户与设置"
          className="h-9 w-full justify-start gap-2 rounded-da-ribbon px-2 font-normal text-da-ink hover:bg-da-hover pointer-coarse:min-h-11"
        >
          <AccountAvatar avatarAssetId={avatarAssetId} name={displayName} size="sm" />
          <span className="truncate text-[13px] font-medium text-da-ink">{displayName}</span>
          <ChevronsUpDown size={14} className="ml-auto shrink-0 text-da-ink-3" aria-hidden="true" />
        </Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent
        side="top"
        align="start"
        aria-label="账户菜单"
        onEscapeKeyDown={event => {
          if (isImeComposing(event)) event.preventDefault();
        }}
        onCloseAutoFocus={event => {
          const action = pendingAction.current;
          if (!action) return;
          pendingAction.current = null;
          event.preventDefault();
          trigger.current?.focus();
          action();
        }}
      >
        {onOpenProfile && (
          <DropdownMenuItem onSelect={() => activate(onOpenProfile)}>
            <CircleUser aria-hidden="true" />
            个人资料
          </DropdownMenuItem>
        )}
        <DropdownMenuItem onSelect={() => activate(onSettings)}>
          <Settings aria-hidden="true" />
          设置
        </DropdownMenuItem>
        <DropdownMenuItem onSelect={() => activate(onOpenTrash)}>
          <Trash2 aria-hidden="true" />
          回收站
        </DropdownMenuItem>
        <DropdownMenuItem shortcut="⌘/" onSelect={() => activate(onOpenShortcuts)}>
          <Keyboard aria-hidden="true" />
          键盘快捷键
        </DropdownMenuItem>
        <DropdownMenuSeparator />
        <DropdownMenuItem
          tone="danger"
          disabled={!logout || logout.busy}
          onSelect={() =>
            activate(() => {
              void logout?.logout();
            })
          }
        >
          {logout?.busy ? <Spinner /> : <LogOut aria-hidden="true" />}
          {logout?.busy ? '正在退出…' : '退出登录'}
        </DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

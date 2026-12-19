import type { BackendComponents } from '@dontsapp/api-client';
import { Button } from '@dontsapp/ui/kit/button';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { GitFork, MoreHorizontal } from 'lucide-react';
import { createContext, useContext, useState } from 'react';

type Anchor = BackendComponents['schemas']['AgentConversationForkAnchor'];

export const ConversationForkContext = createContext<{
  fork: (anchor: Anchor) => Promise<void>;
  busy: boolean;
} | null>(null);

export function ConversationForkMenu({ anchor }: { anchor: Anchor }) {
  const context = useContext(ConversationForkContext);
  const [pending, setPending] = useState(false);
  const [error, setError] = useState('');
  const fork = context?.fork;
  if (!fork) return null;

  async function submit() {
    setPending(true);
    setError('');
    try {
      await fork?.(anchor);
    } catch (failure) {
      setError(failure instanceof Error ? failure.message : '未能另开对话，请重试。');
    } finally {
      setPending(false);
    }
  }

  return (
    <>
      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <Button
            type="button"
            size="sm"
            variant="ghost"
            aria-label="消息操作"
            className="size-7 rounded-da-ribbon px-0 text-da-fg-muted transition-colors duration-(--da-dur-fast) hover:bg-da-hover hover:text-da-fg pointer-coarse:min-h-10 pointer-coarse:min-w-10 [&_svg]:size-3.5"
            busy={pending}
            disabled={pending || context?.busy}
          >
            <MoreHorizontal aria-hidden className="size-3.5" />
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="end">
          <DropdownMenuItem onSelect={() => void submit()}>
            <GitFork aria-hidden />
            从这里另开对话
          </DropdownMenuItem>
        </DropdownMenuContent>
      </DropdownMenu>
      {error && (
        <span role="alert" className="text-xs text-da-danger">
          {error}
        </span>
      )}
    </>
  );
}

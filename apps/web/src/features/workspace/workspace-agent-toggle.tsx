import { IconButton } from '@dontsapp/ui/kit/button';
import { cn } from '@dontsapp/ui/kit/cn';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { Sparkles } from 'lucide-react';
import { createContext, useContext } from 'react';

export const WorkspaceAgentToggleContext = createContext<{ open: boolean; toggle: () => void } | null>(null);

/** 在统一工作区外壳内提供一致的 Agent 面板切换按钮 (`⌘J`)。 */
export function WorkspaceAgentTrigger({ className }: { className?: string }) {
  const agent = useContext(WorkspaceAgentToggleContext);
  if (!agent) return null;
  return (
    <TooltipProvider>
      <Tooltip content="Agent" shortcut="⌘J">
        <IconButton
          variant="ghost"
          size="lg"
          label="打开 Agent 面板"
          icon={<Sparkles size={18} aria-hidden="true" />}
          aria-expanded={agent.open}
          className={cn('size-9 max-md:size-11', agent.open && 'text-da-accent-fg', className)}
          onClick={agent.toggle}
        />
      </Tooltip>
    </TooltipProvider>
  );
}

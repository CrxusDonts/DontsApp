import { cn } from '@dontskb/ui/kit/cn';
import { PopoverContent as Content } from '@dontskb/ui/kit/popover';
import type { ComponentProps } from 'react';

export { Popover, PopoverTrigger } from '@dontskb/ui/kit/popover';

export function PopoverContent({ className, align = 'center', ...props }: ComponentProps<typeof Content>) {
  return (
    <Content
      align={align}
      className={cn('designme-agent bg-kb-glass-solid rounded-kb-tile p-4', className)}
      {...props}
    />
  );
}

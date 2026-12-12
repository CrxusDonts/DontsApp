import { cn } from '@dontskb/ui/kit/cn';
import { DialogContent as Content } from '@dontskb/ui/kit/dialog';
import type { ComponentProps } from 'react';

export {
  Dialog,
  DialogClose,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from '@dontskb/ui/kit/dialog';

export function DialogContent({ className, ...props }: ComponentProps<typeof Content>) {
  return <Content className={cn('designme-agent rounded-kb-panel', className)} {...props} />;
}

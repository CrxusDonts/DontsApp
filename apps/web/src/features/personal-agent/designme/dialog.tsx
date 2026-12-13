import { cn } from '@dontsapp/ui/kit/cn';
import { DialogContent as Content } from '@dontsapp/ui/kit/dialog';
import type { ComponentProps } from 'react';

export {
  Dialog,
  DialogClose,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from '@dontsapp/ui/kit/dialog';

export function DialogContent({ className, ...props }: ComponentProps<typeof Content>) {
  return <Content className={cn('designme-agent rounded-da-panel', className)} {...props} />;
}

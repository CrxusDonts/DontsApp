import { cn } from '@dontskb/ui/kit/cn';
import { SheetContent as Content } from '@dontskb/ui/kit/sheet';
import type { ComponentProps } from 'react';

export { Sheet, SheetClose, SheetDescription, SheetTitle, SheetTrigger } from '@dontskb/ui/kit/sheet';

export function SheetContent({ className, ...props }: ComponentProps<typeof Content>) {
  return <Content className={cn('designme-agent', className)} {...props} />;
}

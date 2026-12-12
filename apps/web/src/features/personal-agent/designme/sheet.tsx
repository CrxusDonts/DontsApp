import { cn } from '@dontsapp/ui/kit/cn';
import { SheetContent as Content } from '@dontsapp/ui/kit/sheet';
import type { ComponentProps } from 'react';

export { Sheet, SheetClose, SheetDescription, SheetTitle, SheetTrigger } from '@dontsapp/ui/kit/sheet';

export function SheetContent({ className, ...props }: ComponentProps<typeof Content>) {
  return <Content className={cn('designme-agent', className)} {...props} />;
}

import { cn } from '@dontsapp/ui/kit/cn';
import { DropdownMenuContent as Content } from '@dontsapp/ui/kit/dropdown-menu';
import type { ComponentProps } from 'react';

export {
  DropdownMenu,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';

export function DropdownMenuContent({ className, ...props }: ComponentProps<typeof Content>) {
  return <Content className={cn('designme-agent rounded-da-tile p-1.5', className)} {...props} />;
}

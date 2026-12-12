import { cn } from '@dontsapp/ui/kit/cn';
import { SelectContent as Content } from '@dontsapp/ui/kit/select';
import type { ComponentProps } from 'react';

export { Select, SelectItem, SelectTrigger, SelectValue } from '@dontsapp/ui/kit/select';

export function SelectContent({ className, ...props }: ComponentProps<typeof Content>) {
  return <Content className={cn('designme-agent rounded-kb-tile', className)} {...props} />;
}

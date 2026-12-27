import type { HTMLAttributes } from 'react';
import { cn } from './cn';

/** 骨架默认对辅助技术隐藏，开启减少动态效果后保持静止。 */
export function Skeleton({ className, ...props }: HTMLAttributes<HTMLDivElement>) {
  return <div aria-hidden="true" className={cn('rounded-da-ribbon bg-da-well da-skeleton', className)} {...props} />;
}

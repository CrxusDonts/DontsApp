import { Slot } from 'radix-ui';
import type { ComponentProps } from 'react';
import { cn } from './cn';

export type GlassMaterial = 'glass' | 'clear' | 'chrome' | 'reading';
export type GlassRadius = 'tile' | 'panel' | 'hero' | 'full';

const materialClasses: Record<GlassMaterial, string> = {
  glass: 'da-glass-panel',
  clear: 'da-glass-clear',
  chrome: 'da-glass-chrome',
  reading: 'da-reading-sheet',
};

const radiusClasses: Record<GlassRadius, string> = {
  tile: 'rounded-da-tile',
  panel: 'rounded-da-panel',
  hero: 'rounded-da-hero-panel',
  full: 'rounded-full',
};

export type GlassPanelProps = ComponentProps<'div'> & {
  material?: GlassMaterial;
  radius?: GlassRadius;
  asChild?: boolean;
};

/** Native 四级玻璃/实感纸面容器：内置 24/26/28px 连续大圆角、0.5px 顶光白边与无障碍降级。 */
export function GlassPanel({
  material = 'glass',
  radius = 'panel',
  asChild = false,
  className,
  ...props
}: GlassPanelProps) {
  const Component = asChild ? Slot.Root : 'div';
  return (
    <Component
      data-slot="glass-panel"
      data-material={material}
      className={cn(materialClasses[material], radiusClasses[radius], 'text-da-ink', className)}
      {...props}
    />
  );
}

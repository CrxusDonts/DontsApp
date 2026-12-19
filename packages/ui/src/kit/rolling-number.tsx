import NumberFlow, { type Format } from '@number-flow/react';
import { useMemo, useSyncExternalStore } from 'react';
import { cn } from './cn';
import { DA_DURATIONS, DA_SPRING_CSS, usePrefersReducedMotion } from './motion';

export type RollingNumberProps = {
  value: number;
  format?: Intl.NumberFormatOptions | undefined;
  locales?: string | string[] | undefined;
  prefix?: string | undefined;
  suffix?: string | undefined;
  className?: string | undefined;
  tabular?: boolean | undefined;
  animate?: boolean | undefined;
};

const ROLLING_TRANSFORM_TIMING: EffectTiming = {
  duration: DA_SPRING_CSS.fluid.duration,
  easing: DA_SPRING_CSS.fluid.easing,
};

const ROLLING_OPACITY_TIMING: EffectTiming = {
  duration: DA_DURATIONS.overlay * 1000,
  easing: 'ease-out',
};

const subscribeNoop = () => () => {};

function supportsNumberFlow(): boolean {
  if (typeof document === 'undefined' || typeof CSS === 'undefined') return false;
  if (typeof CSS.registerProperty !== 'function' || typeof CSS.supports !== 'function') return false;
  if (!CSS.supports('line-height', 'mod(1,1)')) return false;
  try {
    document.createElement('div').animate({ opacity: 0 }, { easing: 'linear(0, 1)' });
    return true;
  } catch {
    return false;
  }
}

/** 滚动数字：底层封装 @number-flow/react 并响应系统减动效偏好；不支持环境或关闭动画时渲染静态文本。 */
export function RollingNumber({
  value,
  format,
  locales,
  prefix,
  suffix,
  className,
  tabular = true,
  animate = true,
}: RollingNumberProps) {
  // 自行检测能力与减动效，避免 @number-flow/react 内置 useCanAnimate 在无 window.matchMedia 的 jsdom 抛错。
  const supported = useSyncExternalStore(subscribeNoop, supportsNumberFlow, () => false);
  const reduced = usePrefersReducedMotion();

  const formatted = useMemo(() => {
    const formatter = new Intl.NumberFormat(locales, format);
    return `${prefix ?? ''}${formatter.format(value)}${suffix ?? ''}`;
  }, [value, locales, format, prefix, suffix]);

  if (!animate || reduced || !supported) {
    return (
      <span data-slot="rolling-number" className={cn(tabular && 'da-tabular', className)}>
        {formatted}
      </span>
    );
  }

  return (
    <NumberFlow
      data-slot="rolling-number"
      value={value}
      {...(format !== undefined ? { format: format as Format } : {})}
      {...(locales !== undefined ? { locales } : {})}
      {...(prefix !== undefined ? { prefix } : {})}
      {...(suffix !== undefined ? { suffix } : {})}
      animated={animate}
      respectMotionPreference
      transformTiming={ROLLING_TRANSFORM_TIMING}
      spinTiming={ROLLING_TRANSFORM_TIMING}
      opacityTiming={ROLLING_OPACITY_TIMING}
      className={cn(tabular && 'da-tabular', className)}
    />
  );
}

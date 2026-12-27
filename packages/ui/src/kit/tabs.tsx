import { LayoutGroup, motion } from 'motion/react';
import { Tabs as TabsPrimitive } from 'radix-ui';
import * as React from 'react';
import { cn } from './cn';
import { DA_SPRINGS } from './motion';

type TabsContextValue = { activeValue: string | undefined };
const TabsContext = React.createContext<TabsContextValue>({ activeValue: undefined });

type TabsListContextValue = { layoutId: string; variant: 'pill' | 'underline' };
const TabsListContext = React.createContext<TabsListContextValue | null>(null);

export function Tabs({
  className,
  orientation = 'horizontal',
  value,
  defaultValue,
  onValueChange,
  ...props
}: React.ComponentProps<typeof TabsPrimitive.Root>) {
  const [uncontrolled, setUncontrolled] = React.useState(defaultValue);
  const activeValue = value !== undefined ? value : uncontrolled;

  const handleValueChange = React.useCallback(
    (next: string) => {
      if (value === undefined) setUncontrolled(next);
      onValueChange?.(next);
    },
    [value, onValueChange],
  );

  return (
    <TabsContext.Provider value={{ activeValue }}>
      <TabsPrimitive.Root
        data-slot="tabs"
        orientation={orientation}
        value={value}
        defaultValue={defaultValue}
        onValueChange={handleValueChange}
        className={cn(
          'group/tabs flex gap-2 font-da-ui text-[13px] text-da-ink data-[orientation=horizontal]:flex-col',
          className,
        )}
        {...props}
      />
    </TabsContext.Provider>
  );
}

export function TabsList({
  className,
  variant = 'pill',
  children,
  ...props
}: React.ComponentProps<typeof TabsPrimitive.List> & { variant?: 'pill' | 'underline' }) {
  const id = React.useId();
  const contextValue = React.useMemo(() => ({ layoutId: `da-tabs-pill-${id}`, variant }), [id, variant]);

  return (
    <LayoutGroup id={id}>
      <TabsListContext.Provider value={contextValue}>
        <TabsPrimitive.List
          data-slot="tabs-list"
          data-variant={variant}
          className={cn(
            'group/tabs-list relative isolate inline-flex w-fit items-center text-da-ink-2 group-data-[orientation=vertical]/tabs:flex-col',
            variant === 'pill' ? 'da-soft-track border-0' : 'border-b border-da-hairline bg-transparent',
            className,
          )}
          {...props}
        >
          {children}
        </TabsPrimitive.List>
      </TabsListContext.Provider>
    </LayoutGroup>
  );
}

/** Reveal the selected tab within its own strip, without scrolling the page. */
export function ScrollableTabsList({ className, ...props }: Omit<React.ComponentProps<typeof TabsList>, 'ref'>) {
  const list = React.useRef<HTMLDivElement>(null);
  const count = React.Children.count(props.children);
  const { activeValue } = React.useContext(TabsContext);

  React.useLayoutEffect(() => {
    const track = list.current;
    if (!track) return;
    const syncEdges = () => {
      track.toggleAttribute('data-scroll-left', track.scrollLeft > 1);
      track.toggleAttribute('data-scroll-right', track.scrollWidth - track.clientWidth - track.scrollLeft > 1);
    };
    const reveal = () => {
      const focused =
        track.contains(document.activeElement) && document.activeElement?.closest<HTMLElement>('[role="tab"]');
      const tab = focused || track.querySelector<HTMLElement>('[role="tab"][aria-selected="true"]');
      if (tab) {
        const rect = tab.getBoundingClientRect();
        const bounds = track.getBoundingClientRect();
        // A clipped neighbour fades at the edge. Keep the whole focused label beyond that fade.
        const gutter = Math.max(0, Math.min(20, (bounds.width - rect.width) / 2));
        if (rect.left < bounds.left + gutter) track.scrollLeft += rect.left - bounds.left - gutter;
        else if (rect.right > bounds.right - gutter) track.scrollLeft += rect.right - bounds.right + gutter;
      }
      syncEdges();
    };
    reveal();
    track.addEventListener('scroll', syncEdges, { passive: true });
    track.addEventListener('focusin', reveal);
    const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(reveal);
    observer?.observe(track);
    track.querySelectorAll('[role="tab"]').forEach(tab => observer?.observe(tab));
    return () => {
      observer?.disconnect();
      track.removeEventListener('scroll', syncEdges);
      track.removeEventListener('focusin', reveal);
    };
  }, [activeValue, count]);

  return <TabsList ref={list} className={cn('da-scroll-strip max-w-full overflow-x-auto', className)} {...props} />;
}

export function TabsTrigger({
  className,
  children,
  asChild,
  ...props
}: React.ComponentProps<typeof TabsPrimitive.Trigger>) {
  const { activeValue } = React.useContext(TabsContext);
  const listContext = React.useContext(TabsListContext);
  const isActive = activeValue !== undefined && props.value === activeValue;
  const useSharedPill = !asChild && listContext !== null;

  return (
    <TabsPrimitive.Trigger
      data-slot="tabs-trigger"
      asChild={asChild}
      className={cn(
        'relative inline-flex min-h-7 shrink-0 cursor-pointer items-center justify-center gap-2 whitespace-nowrap border-0 bg-transparent px-3 py-1 text-[13px] font-medium text-da-ink-2 outline-none',
        'transition-colors duration-(--da-dur-fast) motion-reduce:transition-none hover:text-da-ink focus-visible:ring-[3px] focus-visible:ring-da-ring pointer-coarse:min-h-11 pointer-coarse:min-w-11',
        'disabled:pointer-events-none disabled:opacity-50 data-[state=active]:font-semibold data-[state=active]:text-da-ink',
        'group-data-[variant=pill]/tabs-list:rounded-da-segment',
        'group-data-[variant=underline]/tabs-list:-mb-px group-data-[variant=underline]/tabs-list:border-b-2 group-data-[variant=underline]/tabs-list:border-transparent group-data-[variant=underline]/tabs-list:data-[state=active]:text-da-ink',
        !useSharedPill &&
          'group-data-[variant=pill]/tabs-list:data-[state=active]:bg-(--da-segment-thumb) group-data-[variant=pill]/tabs-list:data-[state=active]:shadow-da-segment group-data-[variant=underline]/tabs-list:data-[state=active]:border-da-accent-fg',
        'forced-colors:data-[state=active]:outline-solid forced-colors:data-[state=active]:outline-2 forced-colors:data-[state=active]:outline-current',
        '[&_svg]:pointer-events-none [&_svg]:size-4 [&_svg]:shrink-0',
        className,
      )}
      {...props}
    >
      {asChild ? (
        children
      ) : (
        <>
          {useSharedPill && isActive ? (
            <motion.span
              aria-hidden="true"
              data-slot="selection-indicator"
              layoutId={listContext.layoutId}
              transition={DA_SPRINGS.snappy}
              className={cn(
                'pointer-events-none absolute z-0',
                listContext.variant === 'underline'
                  ? 'inset-x-0 -bottom-0.5 h-0.5 rounded-full bg-da-accent-fg'
                  : 'da-soft-thumb',
              )}
            />
          ) : null}
          <span className="relative z-1 inline-flex items-center gap-[inherit]">{children}</span>
        </>
      )}
    </TabsPrimitive.Trigger>
  );
}

// Keep the actual tabpanel measurable for split views. A display:contents
// wrapper here would swallow Radix's asChild props and have no layout box.
export function TabsContent({ className, ...props }: React.ComponentProps<typeof TabsPrimitive.Content>) {
  return (
    <TabsPrimitive.Content
      data-slot="tabs-content"
      className={cn(
        'flex-1 outline-none data-[state=inactive]:hidden focus-visible:ring-[3px] focus-visible:ring-da-ring',
        'motion-safe:starting:opacity-[0.92] motion-safe:transition-opacity motion-safe:duration-(--da-dur-overlay) motion-safe:ease-out',
        className,
      )}
      {...props}
    />
  );
}

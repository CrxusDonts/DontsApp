import { LayoutGroup, motion } from 'motion/react';
import { Tabs as TabsPrimitive } from 'radix-ui';
import * as React from 'react';
import { cn } from './cn';
import { DA_DURATIONS, DA_SPRINGS } from './motion';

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
            variant === 'pill'
              ? 'rounded-full border-0 bg-da-well p-0.5'
              : 'border-b border-da-hairline bg-transparent',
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
        "transition-colors duration-(--da-dur-fast) motion-reduce:transition-none hover:text-da-ink focus-visible:z-10 focus-visible:ring-[3px] focus-visible:ring-da-ring pointer-coarse:min-h-8 pointer-coarse:after:absolute pointer-coarse:after:-inset-1.5 pointer-coarse:after:content-['']",
        'disabled:pointer-events-none disabled:opacity-50 data-[state=active]:font-semibold data-[state=active]:text-da-ink',
        'group-data-[variant=pill]/tabs-list:rounded-full',
        'group-data-[variant=underline]/tabs-list:-mb-px group-data-[variant=underline]/tabs-list:border-b-2 group-data-[variant=underline]/tabs-list:border-transparent group-data-[variant=underline]/tabs-list:data-[state=active]:text-da-ink',
        !useSharedPill &&
          'group-data-[variant=pill]/tabs-list:data-[state=active]:bg-(--da-segment-thumb) group-data-[variant=pill]/tabs-list:data-[state=active]:shadow-da-segment group-data-[variant=underline]/tabs-list:data-[state=active]:border-da-amber',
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
                  ? 'inset-x-0 -bottom-0.5 h-0.5 rounded-full bg-da-amber'
                  : 'inset-0 rounded-full bg-(--da-segment-thumb) shadow-da-segment',
              )}
            />
          ) : null}
          <span className="relative z-1 inline-flex items-center gap-[inherit]">{children}</span>
        </>
      )}
    </TabsPrimitive.Trigger>
  );
}

export function TabsContent({ className, children, ...props }: React.ComponentProps<typeof TabsPrimitive.Content>) {
  return (
    <TabsPrimitive.Content
      data-slot="tabs-content"
      className={cn(
        'flex-1 outline-none data-[state=inactive]:hidden focus-visible:ring-[3px] focus-visible:ring-da-ring',
        className,
      )}
      {...props}
    >
      <motion.div
        initial={{ opacity: 0.92 }}
        animate={{ opacity: 1 }}
        transition={{ duration: DA_DURATIONS.overlay, ease: 'easeOut' }}
        className="contents"
      >
        {children}
      </motion.div>
    </TabsPrimitive.Content>
  );
}

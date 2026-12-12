import { DisclosureBody } from '@dontsapp/ui/kit/disclosure-body';
import { Collapsible as Primitive } from 'radix-ui';
import type { ComponentProps } from 'react';

export function Collapsible(props: ComponentProps<typeof Primitive.Root>) {
  return <Primitive.Root data-slot="collapsible" {...props} />;
}

export function CollapsibleTrigger(props: ComponentProps<typeof Primitive.Trigger>) {
  return <Primitive.Trigger data-slot="collapsible-trigger" {...props} />;
}

// Radix 的 asChild 传入开关状态和 aria-controls 对应的 ID。退出动画结束后再卸载内容。
function AnimatedContent({ 'data-state': state, id, ...props }: ComponentProps<'div'> & { 'data-state'?: string }) {
  return (
    <DisclosureBody open={state === 'open'} id={id}>
      <div data-slot="collapsible-content" data-state={state} {...props} />
    </DisclosureBody>
  );
}

export function CollapsibleContent(props: ComponentProps<'div'>) {
  return (
    <Primitive.Content forceMount asChild>
      <AnimatedContent {...props} />
    </Primitive.Content>
  );
}

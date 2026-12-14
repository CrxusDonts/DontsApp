import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { expect, it, vi } from 'vitest';

it('describes a focused trigger and closes on Escape without changing activation', async () => {
  const open = vi.fn();
  render(
    <TooltipProvider delayDuration={0}>
      <Tooltip content="完整页面路径" delay={0}>
        <button type="button" onClick={open}>
          页面
        </button>
      </Tooltip>
    </TooltipProvider>,
  );
  const trigger = screen.getByRole('button', { name: '页面' });
  fireEvent.focus(trigger);
  const tooltip = await screen.findByRole('tooltip');
  expect(trigger).toHaveAttribute('aria-describedby', tooltip.id);
  fireEvent.keyDown(trigger, { key: 'Escape' });
  await waitFor(() => expect(screen.queryByRole('tooltip')).not.toBeInTheDocument());
  fireEvent.click(trigger);
  expect(open).toHaveBeenCalledTimes(1);
});

it('does not expose disabled descriptions', () => {
  render(
    <TooltipProvider delayDuration={0}>
      <Tooltip content="不可显示" disabled>
        <button type="button">页面</button>
      </Tooltip>
    </TooltipProvider>,
  );
  fireEvent.focus(screen.getByRole('button'));
  expect(screen.queryByRole('tooltip')).not.toBeInTheDocument();
});

it('keeps a pending focus description when its opening predicate is refreshed', async () => {
  const { rerender } = render(
    <TooltipProvider delayDuration={0}>
      <Tooltip content="完整页面路径" delay={30} shouldOpen={() => true}>
        <button type="button">页面</button>
      </Tooltip>
    </TooltipProvider>,
  );
  fireEvent.focus(screen.getByRole('button'));
  rerender(
    <TooltipProvider delayDuration={0}>
      <Tooltip content="完整页面路径" delay={30} shouldOpen={() => true}>
        <button type="button">页面</button>
      </Tooltip>
    </TooltipProvider>,
  );
  expect(await screen.findByRole('tooltip')).toHaveTextContent('完整页面路径');
});

it('dismisses on pointer click, suppresses touch/Esc-restored focus linger, and closes when inert', async () => {
  const { rerender } = render(
    <TooltipProvider delayDuration={0}>
      <div data-testid="wrapper">
        <Tooltip content="详情提示" delay={0}>
          <button type="button">详情</button>
        </Tooltip>
      </div>
    </TooltipProvider>,
  );
  const trigger = screen.getByRole('button', { name: '详情' });
  fireEvent.pointerEnter(trigger, { pointerType: 'mouse' });
  fireEvent.focus(trigger);
  expect(await screen.findByRole('tooltip')).toBeVisible();

  fireEvent.pointerDown(trigger, { pointerType: 'mouse' });
  fireEvent.pointerUp(document, { pointerType: 'mouse' });
  fireEvent.click(trigger);
  await waitFor(() => expect(screen.queryByRole('tooltip')).not.toBeInTheDocument());

  fireEvent.keyDown(document, { key: 'Escape' });
  fireEvent.pointerLeave(trigger, { pointerType: 'mouse' });
  fireEvent.blur(trigger);
  fireEvent.focus(trigger);
  expect(screen.queryByRole('tooltip')).not.toBeInTheDocument();

  fireEvent.blur(trigger);
  fireEvent.pointerEnter(trigger, { pointerType: 'touch' });
  fireEvent.focus(trigger);
  expect(screen.queryByRole('tooltip')).not.toBeInTheDocument();

  fireEvent.blur(trigger);
  fireEvent.keyDown(document, { key: 'Tab' });
  fireEvent.pointerEnter(trigger, { pointerType: 'mouse' });
  fireEvent.focus(trigger);
  expect(await screen.findByRole('tooltip')).toBeVisible();

  rerender(
    <TooltipProvider delayDuration={0}>
      <div data-testid="wrapper" inert={true}>
        <Tooltip content="详情提示" delay={0}>
          <button type="button">详情</button>
        </Tooltip>
      </div>
    </TooltipProvider>,
  );
  await waitFor(() => expect(screen.queryByRole('tooltip')).not.toBeInTheDocument());
});

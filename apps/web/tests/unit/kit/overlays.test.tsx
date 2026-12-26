import { Button } from '@dontsapp/ui/kit/button';
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from '@dontsapp/ui/kit/dialog';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { Popover, PopoverContent, PopoverTrigger } from '@dontsapp/ui/kit/popover';
import { Sheet, SheetContent, SheetTitle, SheetTrigger } from '@dontsapp/ui/kit/sheet';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { act, render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { useState } from 'react';

afterEach(() => {
  vi.unstubAllGlobals();
});

describe('kit overlays', () => {
  it('opens a menu from the keyboard, shows shortcuts and returns focus', async () => {
    const onSelect = vi.fn();
    render(
      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <Button>更多</Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent>
          <DropdownMenuItem shortcut="⌘R" onSelect={onSelect}>
            重命名
          </DropdownMenuItem>
          <DropdownMenuItem tone="danger">移到回收站</DropdownMenuItem>
        </DropdownMenuContent>
      </DropdownMenu>,
    );
    const trigger = screen.getByRole('button', { name: '更多' });
    trigger.focus();
    await userEvent.keyboard('{Enter}');
    const menu = await screen.findByRole('menu');
    expect(menu.className).toContain('da-glass-chrome');
    expect(menu.className).toContain('rounded-da-panel');
    expect(screen.getByText('⌘R')).toBeInTheDocument();
    expect(screen.getByRole('menuitem', { name: /移到回收站/ }).className).toContain('text-da-danger');
    await userEvent.keyboard('{Escape}');
    await waitFor(() => expect(trigger).toHaveFocus());
  });

  it('requires a title on dialogs, preserves outer centering shell, and closes with Escape', async () => {
    render(
      <Dialog>
        <DialogTrigger asChild>
          <Button>打开历史</Button>
        </DialogTrigger>
        <DialogContent size="xl">
          <DialogTitle>历史版本</DialogTitle>
          <DialogDescription>选择一个版本查看差异</DialogDescription>
        </DialogContent>
      </Dialog>,
    );
    const trigger = screen.getByRole('button', { name: '打开历史' });
    await userEvent.click(trigger);
    const dialog = await screen.findByRole('dialog', { name: '历史版本' });
    expect(dialog.className).toContain('max-w-[1100px]');
    expect(dialog.className).toContain('fixed');
    expect(dialog.className).toContain('left-1/2');
    expect(dialog.className).toContain('top-1/2');
    expect(dialog.className).toContain('-translate-x-1/2');
    expect(dialog.className).toContain('-translate-y-1/2');
    expect(dialog.style.transform).toBe('');
    const surface = dialog.querySelector('[data-slot="dialog-surface"]');
    expect(surface?.className).toContain('da-reading-sheet');
    expect(surface?.className).toContain('rounded-da-hero-panel');
    await userEvent.keyboard('{Escape}');
    await waitFor(() => expect(screen.queryByRole('dialog')).not.toBeInTheDocument());
    expect(trigger).toHaveFocus();
  });

  it('shows tooltip content with its shortcut on focus using Native float pill surface', async () => {
    render(
      <TooltipProvider delayDuration={0}>
        <Tooltip content="打开 Agent" shortcut="⌘J">
          <Button>Agent</Button>
        </Tooltip>
      </TooltipProvider>,
    );
    await userEvent.tab();
    const tooltip = await screen.findByRole('tooltip');
    expect(tooltip).toHaveTextContent('打开 Agent');
    expect(tooltip.closest('[data-slot="tooltip-content"]')?.className).toContain('bg-da-float-bg');
    expect(tooltip.closest('[data-slot="tooltip-content"]')?.className).toContain('rounded-full');
    expect(screen.getAllByText('⌘J').length).toBeGreaterThan(0);
  });

  it('uses Native frosted glass surface and 26px radius on popover', async () => {
    render(
      <Popover>
        <PopoverTrigger asChild>
          <Button>详情</Button>
        </PopoverTrigger>
        <PopoverContent>页面属性</PopoverContent>
      </Popover>,
    );
    await userEvent.click(screen.getByRole('button', { name: '详情' }));
    const popover = document.querySelector('[data-slot="popover-content"]')!;
    expect(popover.className).toContain('da-glass-chrome');
    expect(popover.className).toContain('rounded-da-panel');
  });

  it.each([false, true])('only a grabber drag closes a bottom Sheet (reduced motion %s)', async reduced => {
    const media = Object.assign(new EventTarget(), { matches: reduced });
    vi.stubGlobal('matchMedia', () => media);
    function BottomSheetHarness() {
      const [open, setOpen] = useState(true);
      return (
        <Sheet open={open} onOpenChange={setOpen}>
          <SheetTrigger asChild>
            <Button>打开抽屉</Button>
          </SheetTrigger>
          <SheetContent side="bottom" aria-describedby={undefined}>
            <SheetTitle>快捷操作</SheetTitle>
            <div>内容</div>
          </SheetContent>
        </Sheet>
      );
    }

    render(<BottomSheetHarness />);
    const sheet = await screen.findByRole('dialog', { name: '快捷操作' });
    expect(sheet.querySelector('[data-slot="sheet-grabber"]')).toBeInTheDocument();

    const drag = (start: Element) =>
      act(async () => {
        const dispatchPointer = (target: EventTarget, type: string, y: number) => {
          const event = Object.assign(new Event(type, { bubbles: true, cancelable: true }), {
            pointerId: 1,
            pointerType: 'mouse',
            button: 0,
            isPrimary: true,
            clientX: 100,
            clientY: y,
            pageX: 100,
            pageY: y,
          });
          target.dispatchEvent(event);
        };
        dispatchPointer(start, 'pointerdown', 100);
        await new Promise(resolve => setTimeout(resolve, 20));
        dispatchPointer(window, 'pointermove', 260);
        await new Promise(resolve => setTimeout(resolve, 20));
        dispatchPointer(window, 'pointerup', 260);
      });

    await drag(screen.getByText('内容'));
    expect(sheet).toHaveAttribute('data-state', 'open');
    await drag(sheet.querySelector('[data-slot="sheet-grabber"]')!);
    await waitFor(() => expect(screen.queryByRole('dialog')).not.toBeInTheDocument());
  });

  it('immediately settles an exiting dialog and restores focus when reduced motion activates mid-exit', async () => {
    const media = Object.assign(new EventTarget(), { matches: false });
    vi.stubGlobal('matchMedia', () => media);

    render(
      <Dialog>
        <DialogTrigger asChild>
          <Button>打开面板</Button>
        </DialogTrigger>
        <DialogContent aria-describedby={undefined}>
          <DialogTitle>测试弹窗</DialogTitle>
        </DialogContent>
      </Dialog>,
    );

    const trigger = screen.getByRole('button', { name: '打开面板' });
    await userEvent.click(trigger);
    expect(await screen.findByRole('dialog', { name: '测试弹窗' })).toBeInTheDocument();

    await userEvent.keyboard('{Escape}');
    // 退场途中节点尚在动画期，热切换 prefers-reduced-motion: reduce 后必须立即结算卸载并归还焦点。
    expect(screen.getByRole('dialog', { name: '测试弹窗' })).toHaveAttribute('inert');

    act(() => {
      media.matches = true;
      media.dispatchEvent(new Event('change'));
    });

    expect(screen.queryByRole('dialog')).not.toBeInTheDocument();
    await waitFor(() => expect(trigger).toHaveFocus());
  });
});

import { ToastStack } from '@dontsapp/ui/kit/toast-stack';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { expect, it, vi } from 'vitest';

it('keeps every persistent error accessible and dismisses the addressed notification', () => {
  const dismiss = vi.fn();
  render(
    <ToastStack
      items={Array.from({ length: 6 }, (_, i) => ({ id: String(i), tone: 'error' as const, content: `错误 ${i}` }))}
      onDismiss={dismiss}
    />,
  );
  const list = screen.getByRole('list', { name: '通知' });
  expect(within(list).getAllByRole('alert')).toHaveLength(6);
  fireEvent.click(within(list).getAllByRole('button', { name: '关闭通知' })[4]!);
  expect(dismiss).toHaveBeenCalledWith('4');
});

it('animates out dismissed toasts and preserves remaining stack items', async () => {
  const items = [
    { id: '1', tone: 'success' as const, content: '已保存' },
    { id: '2', tone: 'error' as const, content: '同步失败' },
  ];
  const { rerender } = render(<ToastStack items={items} onDismiss={vi.fn()} />);
  expect(screen.getByText('已保存')).toBeInTheDocument();
  rerender(<ToastStack items={[items[1]!]} onDismiss={vi.fn()} />);
  await waitFor(() => expect(screen.queryByText('已保存')).not.toBeInTheDocument());
  expect(screen.getByText('同步失败')).toBeInTheDocument();
});

import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { act, fireEvent, render, renderHook, screen, waitFor } from '@testing-library/react';
import type { PropsWithChildren } from 'react';
import { expect, it, vi } from 'vitest';
import type { PersonalAgentApi } from '../../../../src/features/personal-agent/personal-agent-api';
import { ScheduleReceipt } from '../../../../src/features/personal-agent/schedules/schedule-receipt';
import {
  type Schedule,
  useConversationSchedules,
} from '../../../../src/features/personal-agent/schedules/use-conversation-schedules';

const original: Schedule = {
  id: 's',
  createdByTaskId: 'task',
  instruction: '第一个账户的计划',
  type: 'cron',
  cron: '0 9 * * 1',
  timeZone: 'UTC',
  runAt: null,
  nextRunAt: '2099-01-01T09:00:00Z',
  status: 'active',
  version: 1,
};
function gate<T>() {
  let resolve!: (value: T) => void;
  const pending = new Promise<T>(done => {
    resolve = done;
  });
  return { resolve, pending };
}
function setup(list: PersonalAgentApi['listSchedules'], change: PersonalAgentApi['changeSchedule']) {
  const cache = new QueryClient({ defaultOptions: { queries: { retry: false, gcTime: 0 } } });
  const api = { listSchedules: list, changeSchedule: change } as PersonalAgentApi;
  return renderHook(({ owner, chat }) => useConversationSchedules(api, 'https://api.example', owner, chat, true), {
    initialProps: { owner: 'a', chat: 'chat' },
    wrapper: ({ children }: PropsWithChildren) => <QueryClientProvider client={cache}>{children}</QueryClientProvider>,
  });
}

it('keeps the accepted edit when an older schedule read finishes afterward', async () => {
  const oldRead = gate<Schedule[]>();
  const list = vi.fn().mockResolvedValueOnce([original]).mockReturnValue(oldRead.pending);
  const changed = { ...original, instruction: '新的计划', version: 2 };
  const view = setup(list, async () => changed);
  await waitFor(() => expect(view.result.current.schedulesByTask.get('task')).toEqual([original]));
  let loading!: Promise<unknown>;
  act(() => {
    loading = view.result.current.scheduleQuery.refetch();
  });
  await waitFor(() => expect(list).toHaveBeenCalledTimes(2));
  await act(() => view.result.current.changeSchedule('s', { action: 'edit', expectedVersion: 1 }));
  await act(async () => {
    oldRead.resolve([original]);
    await loading;
  });
  await waitFor(() => expect(view.result.current.schedulesByTask.get('task')).toEqual([changed]));
});

it('isolates same-ID accounts and conversations from pending changes, even when the old write finishes last', async () => {
  const write = gate<Schedule>();
  const read = gate<Schedule[]>();
  const list = vi
    .fn()
    .mockResolvedValueOnce([original])
    .mockReturnValueOnce(read.pending)
    .mockResolvedValue([{ ...original, instruction: '另一个会话', version: 1 }]);
  const view = setup(list, () => write.pending);
  await waitFor(() => expect(view.result.current.schedulesByTask.get('task')).toEqual([original]));
  let saving!: Promise<void>;
  act(() => {
    saving = view.result.current.changeSchedule('s', { action: 'pause', expectedVersion: 1 });
  });
  view.rerender({ owner: 'b', chat: 'chat' });
  expect(view.result.current.schedulesByTask.size).toBe(0);
  await waitFor(() => expect(list).toHaveBeenCalledTimes(2));
  view.rerender({ owner: 'b', chat: 'other' });
  await waitFor(() => expect(view.result.current.schedulesByTask.get('task')?.[0]?.instruction).toBe('另一个会话'));
  await act(async () => {
    read.resolve([{ ...original, instruction: '第二个账户之前的会话' }]);
    write.resolve({ ...original, status: 'paused', version: 2 });
    await saving;
  });
  expect(view.result.current.schedulesByTask.get('task')?.[0]).toMatchObject({
    instruction: '另一个会话',
    status: 'active',
  });
});

it('keeps the confirmed schedule while the request is pending and blocks resuming a full conversation', async () => {
  const write = gate<void>();
  const change = vi.fn(() => write.pending);
  const view = render(<ScheduleReceipt directory change={change} schedule={original} />);
  const toggle = screen.getByRole('switch', { name: '启用计划 第一个账户的计划' });
  fireEvent.click(toggle);
  expect(change).toHaveBeenCalledWith('s', { action: 'pause', expectedVersion: 1 });
  expect(toggle).toBeChecked();
  expect(toggle).toBeDisabled();
  await act(async () => write.resolve());
  view.rerender(
    <ScheduleReceipt
      directory
      change={change}
      schedule={{ ...original, version: 2, status: 'paused', pauseReason: 'conversation_full' }}
    />,
  );
  expect(toggle).not.toBeChecked();
  expect(toggle).toBeDisabled();
  expect(screen.getByText(/会话已满/)).toBeVisible();
});

it('shows the failure without changing the schedule switch', async () => {
  render(<ScheduleReceipt directory change={vi.fn().mockRejectedValue(new Error('offline'))} schedule={original} />);
  const toggle = screen.getByRole('switch');
  fireEvent.click(toggle);
  expect(await screen.findByText(/变更尚未确认/)).toBeVisible();
  expect(toggle).toBeChecked();
  expect(toggle).toBeEnabled();
});

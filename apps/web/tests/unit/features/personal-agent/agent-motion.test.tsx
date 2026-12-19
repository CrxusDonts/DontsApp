import { Sheet, SheetContent, SheetTitle } from '@dontsapp/ui/kit/sheet';
import { fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { AgentConversation } from '../../../../src/features/personal-agent/conversation/agent-conversation';
import { AgentRenameDialog } from '../../../../src/features/personal-agent/conversation/agent-rename-dialog';
import { Artifact } from '../../../../src/features/personal-agent/designme/artifact';
import { ChainOfThoughtStep } from '../../../../src/features/personal-agent/designme/chain-of-thought';
import { Confirmation } from '../../../../src/features/personal-agent/designme/confirmation';
import { writePendingMessage } from '../../../../src/features/personal-agent/runtime/pending-messages';
import type { usePersonalAgent } from '../../../../src/features/personal-agent/runtime/use-personal-agent';

vi.mock('../../../../src/app/providers', () => ({ useBackendClient: () => ({}) }));
vi.mock('../../../../src/features/personal-agent/composer/agent-composer', () => ({
  AgentComposer: ({ onStage }: { onStage: (id: string, content: string) => void }) => (
    <button type="button" onClick={() => onStage('fresh', '新消息')}>
      发送
    </button>
  ),
}));

const animate = vi.fn(() => ({ cancel: vi.fn() }));
const original = Object.getOwnPropertyDescriptor(Element.prototype, 'animate');

function withAnimateSpy(run: () => void) {
  Object.defineProperty(Element.prototype, 'animate', { configurable: true, value: animate });
  try {
    run();
  } finally {
    if (original) Object.defineProperty(Element.prototype, 'animate', original);
    else Reflect.deleteProperty(Element.prototype, 'animate');
  }
}

beforeEach(() => {
  animate.mockClear();
  vi.stubGlobal('matchMedia', () => ({ matches: false }));
});

afterEach(() => {
  vi.unstubAllGlobals();
  localStorage.clear();
});

function history(count: number) {
  return {
    owner: 'owner',
    origin: 'http://localhost',
    conversationId: 'thread',
    snapshot: {
      conversation: { id: 'thread' },
      tasks: [],
      messages: Array.from({ length: count }, (_, index) => ({
        id: String(index),
        createdAt: '2026-01-01T00:00:00Z',
        role: 'user',
        content: '历史消息 ' + index,
      })),
    },
    models: { data: [{ available: true }] },
    busy: false,
  } as unknown as ReturnType<typeof usePersonalAgent>;
}

it('keeps restored and refetched history stable and marks only a newly staged bubble for feedback', () => {
  withAnimateSpy(() => {
    writePendingMessage(JSON.stringify(['http://localhost', 'owner', 'thread']), {
      operationId: 'restored',
      createdAt: '2026-01-02T00:00:00Z',
      content: '刷新前未确认',
      status: 'sending',
    });
    const { container, rerender } = render(<AgentConversation agent={history(0)} />);
    rerender(<AgentConversation agent={history(22)} />);
    expect(screen.getAllByText(/^历史消息 /)).toHaveLength(22);
    expect(screen.getByText('刷新前未确认')).toBeVisible();
    expect(animate).not.toHaveBeenCalled();
    expect(container.querySelector('[data-slot="message"][class~="motion-safe:starting:opacity-60"]')).toBeNull();

    fireEvent.click(screen.getByRole('button', { name: '发送' }));
    const staged = screen.getByText('新消息').closest('[data-slot="message"]');
    expect(staged).toHaveClass('motion-safe:starting:opacity-60', 'motion-safe:transition-opacity');
    rerender(<AgentConversation agent={history(23)} />);
    expect(container.querySelectorAll('[data-slot="message"][class~="motion-safe:starting:opacity-60"]')).toHaveLength(
      1,
    );
    expect(screen.getByText('新消息').closest('[data-slot="message"]')).toBe(staged);
    expect(animate).not.toHaveBeenCalled();
  });
});

it('leaves workspace and rename transitions to the shared surfaces, including nested previews', () => {
  const view = render(
    <Sheet open>
      <SheetContent side="right" aria-describedby={undefined}>
        <SheetTitle>工作区</SheetTitle>
        <Artifact title="文件预览">内容</Artifact>
      </SheetContent>
    </Sheet>,
  );
  const sheetDialog = screen.getByRole('dialog', { name: '工作区' });
  expect(sheetDialog).toHaveAttribute('data-slot', 'sheet-content');
  view.rerender(<AgentRenameDialog title="对话" open onSave={vi.fn()} />);
  const renameDialog = screen.getByRole('dialog', { name: '重命名对话' });
  expect(renameDialog).toHaveAttribute('data-slot', 'dialog-content');
  expect(renameDialog.querySelector('[data-slot="dialog-surface"]')).not.toBeNull();
});

it('uses static history and CSS status changes without JS loops or delayed child animations', () => {
  withAnimateSpy(() => {
    const step = (status: 'active' | 'complete') => (
      <ol>
        <ChainOfThoughtStep status={status} label="检查">
          <Confirmation title="更改标题" />
        </ChainOfThoughtStep>
      </ol>
    );
    const { rerender } = render(step('active'));
    expect(screen.getByText('（进行中）')).toBeInTheDocument();
    rerender(step('complete'));
    expect(screen.getByText('（完成）')).toBeInTheDocument();
    expect(screen.getByRole('group', { name: '待处理事项' })).toBeVisible();
    expect(animate).not.toHaveBeenCalled();
  });
});

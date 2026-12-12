import { fireEvent, render, screen } from '@testing-library/react';
import { expect, it, vi } from 'vitest';
import { ContextMeter } from '../../../../src/features/personal-agent/designme/context-meter';
import { FileExplorer } from '../../../../src/features/personal-agent/designme/file-explorer';
import { ProposalDiffView } from '../../../../src/features/personal-agent/proposals/proposal-diff-view';

it('selects duplicate file names by full path and restores folded folders when the filter clears', () => {
  const onSelect = vi.fn();
  const tree = ['staging', 'prod'].map(name => ({
    name,
    children: [{ name: 'config.md', value: name + '/config.md' }],
  }));
  render(<FileExplorer tree={tree} onSelect={onSelect} />);
  fireEvent.click(screen.getByTitle('staging'));
  expect(screen.queryByTitle('staging/config.md')).toBeNull();
  const input = screen.getByRole('searchbox', { name: '筛选文件' });
  fireEvent.change(input, { target: { value: 'STAGING/con' } });
  expect(screen.queryByTitle('prod/config.md')).toBeNull();
  fireEvent.keyDown(screen.getByTitle('staging'), { key: 'ArrowRight' });
  expect(screen.getByTitle('staging/config.md')).toHaveFocus();
  fireEvent.click(screen.getByTitle('staging/config.md'));
  expect(onSelect).toHaveBeenCalledWith('staging/config.md');
  fireEvent.keyDown(input, { key: 'Escape' });
  expect(screen.queryByTitle('staging/config.md')).toBeNull();
  expect(screen.getByTitle('prod/config.md')).toBeVisible();
});

it('pairs one substitution while retaining the unchanged production line and the complete numbered text', () => {
  const { container } = render(
    <ProposalDiffView before={'预发超时 3 秒\n生产超时 3 秒'} after={'预发超时 6 秒\n生产超时 3 秒'} />,
  );
  expect(container.querySelector('del')).toHaveTextContent(/^3$/);
  expect(container.querySelector('ins')).toHaveTextContent(/^6$/);
  expect(container).toHaveTextContent('预发超时 3 → 6 秒');
  expect(screen.getByText('生产超时 3 秒')).toBeVisible();
  fireEvent.click(screen.getByRole('button', { name: '按行对照' }));
  const table = screen.getByRole('table');
  expect(table).toHaveTextContent('预发超时 3 秒');
  expect(table).toHaveTextContent('预发超时 6 秒');
  expect(table).toHaveTextContent('生产超时 3 秒');
});

it('keeps a changed number intact when the two values share digits', () => {
  const { container } = render(<ProposalDiffView before="回调超时 13.5 秒" after="回调超时 16.5 秒" />);
  expect(container).toHaveTextContent('回调超时 13.5 → 16.5 秒');
});

it.each([
  ['-13.5', '-16.5'],
  ['−13', '−16'],
  ['1️⃣', '2️⃣'],
])('keeps each signed value or keycap intact when replacing %s with %s', (before, after) => {
  const { container } = render(<ProposalDiffView before={'记录数值 ' + before} after={'记录数值 ' + after} />);
  expect(container.querySelector('del')?.textContent).toBe(before);
  expect(container.querySelector('ins')?.textContent).toBe(after);
});

it('uses the full context window as the scale and highlights the matching slice', () => {
  render(
    <ContextMeter
      used={50}
      max={100}
      open
      breakdown={[
        { key: 'systemAndTools', label: '工具', tokens: 20 },
        { key: 'history', label: '对话历史', tokens: 30 },
      ]}
    />,
  );
  const tools = document.querySelector('[data-part=systemAndTools]');
  const history = document.querySelector('[data-part=history]');
  expect(tools).toHaveStyle({ width: '20%' });
  expect(history).toHaveStyle({ width: '30%' });
  fireEvent.pointerEnter(screen.getByText('对话历史'));
  expect(tools).toHaveStyle({ opacity: '0.25' });
  expect(history).toHaveStyle({ opacity: '1' });
  fireEvent.pointerLeave(screen.getByText('对话历史').closest('dl')!);
  expect(tools).toHaveStyle({ opacity: '1' });
});

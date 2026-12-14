import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { expect, it, vi } from 'vitest';
import { PageTree } from '../../../../src/features/workspace/tree/page-tree';

it('offers one global create entry even when a page is selected', async () => {
  const create = vi.fn();
  const user = userEvent.setup();
  render(<PageTree currentDocumentId="parent" onCreatePage={create} />);
  await user.click(screen.getByRole('button', { name: '新建页面' }));
  expect(screen.queryByRole('button', { name: '新建子页面' })).not.toBeInTheDocument();
  expect(create.mock.calls).toEqual([[null]]);
});

it('does not offer child creation without a selected page and disables creation while busy', () => {
  render(<PageTree onCreatePage={vi.fn()} createPageBusy />);
  expect(screen.queryByRole('button', { name: '新建子页面' })).not.toBeInTheDocument();
  expect(screen.getByRole('button', { name: '新建页面' })).toBeDisabled();
  expect(screen.getByRole('status')).toHaveTextContent('正在创建页面…');
});

it('marks all-docs link active when viewing all documents and delegates navigation', async () => {
  const onNavigateAllDocs = vi.fn(event => event.preventDefault());
  const user = userEvent.setup();
  render(<PageTree allDocsHref="/all-docs" isAllDocs onNavigateAllDocs={onNavigateAllDocs} />);
  const link = screen.getByRole('link', { name: '全部文档' });
  expect(link).toHaveAttribute('aria-current', 'page');
  await user.click(link);
  expect(onNavigateAllDocs).toHaveBeenCalledOnce();
});

import { SortablePageTree } from '../../../../src/features/workspace/tree/sortable-page-tree';

it('locks page tree scroll container against horizontal overflow and truncates long page titles', () => {
  const view = render(<PageTree currentDocumentId="parent" onCreatePage={vi.fn()} />);
  const scroll = screen.getByRole('region', { name: '页面树滚动区域' });
  expect(scroll).toHaveClass('overflow-x-hidden', 'w-full', 'min-w-0');
  view.unmount();

  const treeView = render(
    <SortablePageTree
      items={[
        {
          id: 'long',
          ownerId: 'ws',
          title: '这是一个非常非常长的文档标题用于验证单行省略号截断而不触发横向滚动条',
          parentId: null,
          sortOrder: 'a',
          revision: 1,
        },
      ]}
      onMoveDocument={async () => undefined}
    />,
  );
  const list = treeView.getByRole('tree', { name: '工作区页面' });
  expect(list).toHaveClass('w-full', 'min-w-0');
  expect(list).not.toHaveClass('w-max');
  const label = treeView.getByText('这是一个非常非常长的文档标题用于验证单行省略号截断而不触发横向滚动条');
  expect(label).toHaveClass('truncate', 'min-w-0', 'flex-1');
});

it('shows creation failures beside enabled retry entry points', () => {
  render(<PageTree currentDocumentId="parent" onCreatePage={vi.fn()} createPageError="创建页面失败，请重试。" />);
  expect(screen.getByRole('alert')).toHaveTextContent('创建页面失败，请重试。');
  expect(screen.getByRole('button', { name: '新建页面' })).toBeEnabled();
});

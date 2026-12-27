import { SearchInput } from '@dontsapp/ui/kit/search-input';
import { fireEvent, render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { useState } from 'react';

function Search({
  onClear,
  onQueryChange = vi.fn(),
}: {
  onClear: () => void;
  onQueryChange?: (value: string) => void;
}) {
  const [text, setText] = useState('');
  return (
    <SearchInput
      aria-label="筛选文档"
      value={text}
      onValueChange={setText}
      clearLabel="清空筛选"
      onClear={onClear}
      onQueryChange={onQueryChange}
    />
  );
}

describe('Soft search', () => {
  it.each(['keyboard', 'pointer'])('returns focus to the filter after clearing with %s', async via => {
    const user = userEvent.setup();
    const clear = vi.fn();
    render(<Search onClear={clear} />);
    const input = screen.getByRole('searchbox', { name: '筛选文档' });
    await user.type(input, '运河');
    const button = screen.getByRole('button', { name: '清空筛选' });
    if (via === 'keyboard') {
      await user.tab();
      expect(button).toHaveFocus();
      await user.keyboard('{Enter}');
    } else {
      await user.click(button);
    }
    expect(input).toHaveFocus();
    expect(input).toHaveValue('');
    expect(clear).toHaveBeenCalledOnce();
    expect(button).not.toBeInTheDocument();
    await user.keyboard('继续输入');
    expect(input).toHaveValue('继续输入');
  });

  it('keeps the clear action out of the tab order during composition', () => {
    const commit = vi.fn();
    render(<Search onClear={vi.fn()} onQueryChange={commit} />);
    const input = screen.getByRole('searchbox');
    fireEvent.compositionStart(input);
    fireEvent.change(input, { target: { value: 'yun' } });
    expect(screen.queryByRole('button')).toBeNull();
    fireEvent.change(input, { target: { value: '运' } });
    expect(commit).not.toHaveBeenCalled();
    fireEvent.compositionEnd(input);
    expect(commit).toHaveBeenCalledExactlyOnceWith('运');
    expect(screen.getByRole('button', { name: '清空筛选' })).toBeInTheDocument();
    expect(input).toHaveValue('运');
  });
});

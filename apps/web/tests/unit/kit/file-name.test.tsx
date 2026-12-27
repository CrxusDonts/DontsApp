import { FileName } from '@dontsapp/ui/kit/file-name';
import { render, screen } from '@testing-library/react';

describe('FileName', () => {
  it.each(['.env', 'src/.env', 'draft', 'draft.', 'notes.2026/archive', 'v1.longerthanexpected'])(
    'keeps %s as a single label',
    name => {
      render(<FileName name={name} />);
      const label = screen.getByTitle(name);
      expect(label.textContent).toBe(name);
      expect(label.querySelector('[data-file-extension]')).toBeNull();
    },
  );

  it('keeps the final extension and the original workspace path', () => {
    const name = '运河边的旧书店.十二月走访记录.修订稿.csv';
    const path = 'outputs/' + name;
    render(<FileName name={name} title={path} />);
    const label = screen.getByTitle(path);
    expect(label.textContent).toBe(name);
    expect(label.querySelector('[data-file-extension]')?.textContent).toBe('.csv');
  });
});

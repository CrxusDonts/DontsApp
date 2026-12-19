import { render, screen, waitFor } from '@testing-library/react';
import { afterEach, expect, it, vi } from 'vitest';
import { ContextPanel } from '../../../../src/features/workspace/panels/context-panel';

afterEach(() => vi.unstubAllGlobals());

it('closes interaction immediately, keeps a reopened panel mounted, and unmounts after exit completes', async () => {
  const { rerender, container } = render(<ContextPanel onCollapse={() => {}} />);
  const aside = container.querySelector('aside')!;
  expect(aside).not.toHaveAttribute('inert');

  rerender(<ContextPanel open={false} onCollapse={() => {}} />);
  expect(aside).toHaveAttribute('inert');
  expect(aside).toHaveAttribute('aria-hidden', 'true');
  expect(screen.queryByRole('complementary')).toBeNull();

  rerender(<ContextPanel open onCollapse={() => {}} />);
  expect(screen.getByRole('complementary')).toBe(aside);
  expect(aside).not.toHaveAttribute('inert');

  rerender(<ContextPanel open={false} onCollapse={() => {}} />);
  expect(aside).toHaveAttribute('inert');
  await waitFor(() => expect(container.querySelector('aside')).toBeNull());
});

it('reduced motion removes a closed panel immediately without starting an animation', () => {
  vi.stubGlobal('matchMedia', () => ({ matches: true, addEventListener: vi.fn(), removeEventListener: vi.fn() }));
  const { rerender, container } = render(<ContextPanel onCollapse={() => {}} />);
  rerender(<ContextPanel open={false} onCollapse={() => {}} />);
  expect(container.querySelector('aside')).toBeNull();
});

it('leaves motion to the shell when details are embedded in a drawer or inline panel', () => {
  const { rerender, container } = render(<ContextPanel embedded onCollapse={() => {}} />);
  expect(container.querySelector('section.context-panel')).not.toBeNull();
  rerender(<ContextPanel embedded open={false} onCollapse={() => {}} />);
  expect(container.querySelector('section.context-panel')).toBeNull();
});

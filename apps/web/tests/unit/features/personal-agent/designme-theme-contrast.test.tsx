import { fireEvent, render, screen } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import { ZoomableImage } from '../../../../src/features/media/image-viewer';
import { CodeBlock } from '../../../../src/features/personal-agent/designme/code-block';
import { TerminalStream } from '../../../../src/features/personal-agent/designme/terminal';
import { TerminalTab } from '../../../../src/features/personal-agent/workspace/files-terminal-tab';

describe('Light/Dark theme-safe code, terminal, and lightbox contrast', () => {
  it('folds long output to four lines, preserves stderr and copies the complete transcript on the Soft surface', async () => {
    const writeText = vi.fn(async () => {});
    const original = Object.getOwnPropertyDescriptor(navigator, 'clipboard');
    Object.defineProperty(navigator, 'clipboard', { configurable: true, value: { writeText } });
    try {
      const command = {
        id: '1',
        command: 'echo ok',
        status: 'failed' as const,
        label: 'exit 1',
        stdout: 'one\ntwo\nthree\nfour\nfive\nsix',
        stderr: 'plain error',
      };
      const { container } = render(<TerminalStream commands={[command]} />);
      expect(container.querySelector('[data-slot="terminal"]')).toHaveClass('dm-panel');
      expect(screen.getByText('plain error').closest('code')).toHaveClass('text-da-danger');
      expect(screen.getByText('three').closest('code')).toHaveClass('text-da-ink-2');
      expect(screen.queryByText('one')).toBeNull();
      fireEvent.click(screen.getByRole('button', { name: '复制终端输出' }));
      expect(await screen.findByRole('button', { name: '已复制' })).toBeVisible();
      expect(writeText).toHaveBeenCalledWith('$ echo ok\none\ntwo\nthree\nfour\nfive\nsix\nplain error');
      fireEvent.click(screen.getByRole('button', { name: '显示前 2 行' }));
      expect(screen.getByText('one')).toBeVisible();
      expect(screen.getByRole('button', { name: '收起较早输出' })).toHaveAttribute('aria-expanded', 'true');
    } finally {
      if (original) Object.defineProperty(navigator, 'clipboard', original);
      else Reflect.deleteProperty(navigator, 'clipboard');
    }
  });

  it('aligns DesignMe CodeBlock surface, header, and active wrap pill with theme-adaptive da-code tokens', () => {
    const { container } = render(<CodeBlock code="const x = 1;" language="ts" filename="demo.ts" />);
    const root = container.querySelector('[data-slot="code-block"]');
    expect(root).toHaveClass('bg-da-code-bg', 'text-da-code-fg', 'border-da-hairline');
    const header = root?.firstElementChild;
    expect(header).toHaveClass('bg-da-code-head', 'text-da-code-muted', 'border-da-hairline');
    expect(screen.getByRole('button', { name: '自动换行' })).toHaveClass(
      'aria-pressed:bg-da-accent-soft',
      'aria-pressed:text-da-accent-fg',
    );
  });

  it('uses border-da-hairline instead of white-alpha borders on theme-adaptive TerminalTab command cards', () => {
    render(
      <TerminalTab
        commands={[
          {
            callId: 'cmd-contrast',
            command: 'ls -la',
            state: 'succeeded',
            exitCode: 0,
            stdout: 'README.md',
            stderr: '',
            durationMs: 120,
          },
        ]}
      />,
    );
    const commandCard = screen.getByText('$ ls -la').closest('[data-slot="terminal"]')?.firstElementChild;
    expect(commandCard).not.toBeNull();
    expect(commandCard).toHaveClass('border-da-hairline');
    expect(commandCard).not.toHaveClass('border-white/10');
  });

  it('uses an explicit dark float surface for the fullscreen ZoomableImage lightbox', () => {
    render(<ZoomableImage src="blob:lightbox-contrast" alt="测试图" onError={() => {}} />);
    fireEvent.click(screen.getByRole('button', { name: '放大查看：测试图' }));
    const dialog = screen.getByRole('dialog');
    const surface = dialog.querySelector('[data-slot="dialog-surface"]') ?? dialog;
    expect(surface).toHaveClass('bg-da-float-bg', 'text-da-float-fg');
    expect(surface).not.toHaveClass('bg-da-code-bg');
    const header = dialog.querySelector('.image-viewer-toolbar');
    expect(header).toHaveClass('bg-da-float-bg/90', 'text-da-float-fg');
    const canvas = dialog.querySelector('.image-viewer-canvas');
    expect(canvas).toHaveClass('bg-da-float-bg');
  });
});

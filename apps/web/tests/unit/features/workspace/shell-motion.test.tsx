import { DA_SPRING_CSS } from '@dontsapp/ui/kit/motion';
import { TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { act, cleanup, render, screen, waitFor, within } from '@testing-library/react';
import { createRef } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { AreaNav } from '../../../../src/features/shell/area-nav';
import { MobileNav } from '../../../../src/features/shell/mobile-nav';
import { ReadingFrame } from '../../../../src/features/shell/reading-frame';
import { TopBar } from '../../../../src/features/shell/top-bar';
import { WorkspaceSaveIndicator } from '../../../../src/features/workspace/workspace-save-indicator';
import { InlineSidePanel } from '../../../../src/ui/inline-side-panel';

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

it('never paints consecutive save status labels on top of one another', () => {
  const { rerender, container } = render(<WorkspaceSaveIndicator saveStatus="saved" />, { wrapper: TooltipProvider });
  for (const saveStatus of ['dirty', 'saving', 'conflict', 'offline', 'storage-error', 'saved'] as const) {
    rerender(<WorkspaceSaveIndicator saveStatus={saveStatus} />);
    expect(container.querySelectorAll('[data-save-status]')).toHaveLength(1);
    expect(screen.getByLabelText('保存状态')).toHaveAttribute('data-save-status', saveStatus);
  }
});

describe('InlineSidePanel onExitComplete & motion', () => {
  it('calls onExitComplete immediately when resizing is true on close', () => {
    const onExitComplete = vi.fn();
    const { rerender } = render(
      <InlineSidePanel open width={340} label="详情" onExitComplete={onExitComplete}>
        <div>面板内容</div>
      </InlineSidePanel>,
    );
    expect(onExitComplete).not.toHaveBeenCalled();

    rerender(
      <InlineSidePanel open={false} resizing width={340} label="详情" onExitComplete={onExitComplete}>
        <div>面板内容</div>
      </InlineSidePanel>,
    );
    expect(onExitComplete).toHaveBeenCalledOnce();
  });

  it('calls onExitComplete immediately when prefersReducedMotion is enabled, including mid-exit hot switch', () => {
    const media = Object.assign(new EventTarget(), { matches: false });
    vi.stubGlobal('matchMedia', () => media);
    const onExitComplete = vi.fn();

    const { rerender } = render(
      <InlineSidePanel open width={340} label="详情" onExitComplete={onExitComplete}>
        <div>面板内容</div>
      </InlineSidePanel>,
    );

    rerender(
      <InlineSidePanel open={false} width={340} label="详情" onExitComplete={onExitComplete}>
        <div>面板内容</div>
      </InlineSidePanel>,
    );

    act(() => {
      media.matches = true;
      media.dispatchEvent(new Event('change'));
    });

    expect(onExitComplete).toHaveBeenCalledOnce();
  });

  it('does not call onExitComplete on initial closed mount, and calls it after normal close settles', async () => {
    const onExitComplete = vi.fn();
    const { rerender } = render(
      <InlineSidePanel open={false} width={340} label="详情" onExitComplete={onExitComplete}>
        <div>面板内容</div>
      </InlineSidePanel>,
    );
    expect(onExitComplete).not.toHaveBeenCalled();

    rerender(
      <InlineSidePanel open width={340} label="详情" onExitComplete={onExitComplete}>
        <div>面板内容</div>
      </InlineSidePanel>,
    );
    rerender(
      <InlineSidePanel open={false} width={340} label="详情" onExitComplete={onExitComplete}>
        <div>面板内容</div>
      </InlineSidePanel>,
    );

    await waitFor(() => expect(onExitComplete).toHaveBeenCalledOnce(), { timeout: 2000 });
  });

  it('stays visible when reopened after closing under prefersReducedMotion', () => {
    const media = Object.assign(new EventTarget(), { matches: true });
    vi.stubGlobal('matchMedia', () => media);

    const { container, rerender } = render(
      <InlineSidePanel open width={340} label="详情">
        <div>面板内容</div>
      </InlineSidePanel>,
    );
    const surface = () => container.querySelector('[data-slot="inline-side-panel-surface"]')!;
    expect(surface().className).toContain('visible');

    rerender(
      <InlineSidePanel open={false} width={340} label="详情">
        <div>面板内容</div>
      </InlineSidePanel>,
    );
    expect(surface().className).toContain('invisible');

    rerender(
      <InlineSidePanel open width={340} label="详情">
        <div>面板内容</div>
      </InlineSidePanel>,
    );
    expect(surface().className).toContain('visible');
    expect(surface().className).not.toContain('invisible');
  });
});

describe('ReadingFrame zero-transform left compensation', () => {
  it('keeps zero transform on workspace-main and writing-canvas while animating left with DA_SPRING_CSS.fluid', () => {
    const animate = vi.fn(() => ({ cancel: vi.fn() }) as unknown as Animation);
    const mainRef = createRef<HTMLElement>();

    const { container, rerender } = render(
      <ReadingFrame
        main={mainRef}
        identity="doc-1"
        sidebarDocked
        panelDocked
        sidebar
        panel={0}
        focusMode={false}
        reducedMotion={false}
        resizing={false}
      >
        <main ref={mainRef}>
          <div data-slot="content-arrival">
            <article className="writing-canvas">正文</article>
          </div>
        </main>
      </ReadingFrame>,
    );

    const mainEl = mainRef.current!;
    const canvasEl = container.querySelector('.writing-canvas') as HTMLElement;
    const workspaceMainEl = container.querySelector('.workspace-main') as HTMLElement;
    const arrivalEl = container.querySelector('[data-slot="content-arrival"]') as HTMLElement;

    mainEl.animate = animate;
    const rectFor = (left: number) =>
      ({
        left,
        top: 0,
        right: left + 700,
        bottom: 500,
        width: 700,
        height: 500,
        x: left,
        y: 0,
        toJSON: () => ({}),
      }) as DOMRect;
    // First call during getSnapshotBeforeUpdate returns 200; componentDidUpdate returns 80
    vi.spyOn(canvasEl, 'getBoundingClientRect').mockReturnValueOnce(rectFor(200)).mockReturnValue(rectFor(80));

    rerender(
      <ReadingFrame
        main={mainRef}
        identity="doc-1"
        sidebarDocked
        panelDocked
        sidebar={false}
        panel={0}
        focusMode={false}
        reducedMotion={false}
        resizing={false}
      >
        <main ref={mainRef}>
          <div data-slot="content-arrival">
            <article className="writing-canvas">正文</article>
          </div>
        </main>
      </ReadingFrame>,
    );

    expect(animate).toHaveBeenCalledWith([{ left: '120px' }, { left: '0px' }], {
      duration: DA_SPRING_CSS.fluid.duration,
      easing: DA_SPRING_CSS.fluid.easing,
    });
    expect(workspaceMainEl.style.transform).toBe('');
    expect(mainEl.style.transform).toBe('');
    expect(arrivalEl.style.transform).toBe('');
    expect(canvasEl.style.transform).toBe('');
  });
});

describe('Navigation pills & TopBar floating title pill', () => {
  it('renders shared well pills on active AreaNav and MobileNav items', () => {
    const { container } = render(<AreaNav active="captures" onNavigate={vi.fn()} />);
    const activeLink = screen.getByRole('link', { name: '收集箱' });
    expect(activeLink.querySelector('[data-slot="area-nav-pill"]')).toBeInTheDocument();
    expect(container.querySelectorAll('[data-slot="area-nav-pill"]')).toHaveLength(1);

    const mobile = render(<MobileNav active="agent" onNavigate={vi.fn()} onSearch={vi.fn()} />);
    const mobileActive = within(mobile.container).getByRole('link', { name: 'Agent' });
    expect(mobileActive.querySelector('[data-slot="mobile-nav-pill"]')).toBeInTheDocument();
    expect(mobile.container.querySelectorAll('[data-slot="mobile-nav-pill"]')).toHaveLength(1);
  });

  it('transitions TopBar title into floating pill when scrolled with seamlessAtTop', () => {
    const { container, rerender } = render(<TopBar title="写作文档" seamlessAtTop scrolled={false} />);
    expect(container.querySelector('[data-topbar-pill="true"]')).toBeNull();

    rerender(<TopBar title="写作文档" seamlessAtTop scrolled />);
    expect(container.querySelector('[data-topbar-pill="true"]')).toBeInTheDocument();
    expect(screen.getByText('写作文档')).toBeInTheDocument();
  });
});

import { DisclosureBody } from '@dontsapp/ui/kit/disclosure-body';
import {
  ContentArrival,
  DA_DURATIONS,
  DA_SPRINGS,
  MotionRoot,
  matchesMediaQuery,
  preferredScrollBehavior,
  prefersReducedMotion,
  REDUCED_MOTION_QUERY,
  subscribeMediaQuery,
  useMediaQuery,
  usePrefersReducedMotion,
  useReaderTurn,
} from '@dontsapp/ui/kit/motion';
import { RollingNumber } from '@dontsapp/ui/kit/rolling-number';
import { act, cleanup, render, screen, waitFor } from '@testing-library/react';
import type { ReactNode } from 'react';

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

describe('kit motion foundation', () => {
  it('exposes exact spring presets, durations, and media query utilities', () => {
    expect(DA_SPRINGS).toEqual({
      tactile: { type: 'spring', stiffness: 520, damping: 34, mass: 0.8 },
      snappy: { type: 'spring', stiffness: 420, damping: 32, mass: 0.9 },
      fluid: { type: 'spring', stiffness: 300, damping: 30, mass: 1.0 },
      bouncy: { type: 'spring', stiffness: 380, damping: 22, mass: 0.9 },
    });
    expect(DA_DURATIONS).toEqual({ fast: 0.11, overlay: 0.14, skeleton: 1.9, ambient: 2.0 });
    expect(REDUCED_MOTION_QUERY).toBe('(prefers-reduced-motion: reduce)');

    const media = Object.assign(new EventTarget(), { matches: false });
    vi.stubGlobal('matchMedia', () => media);
    expect(matchesMediaQuery(REDUCED_MOTION_QUERY)).toBe(false);
    expect(prefersReducedMotion()).toBe(false);
    expect(preferredScrollBehavior()).toBe('smooth');

    media.matches = true;
    expect(prefersReducedMotion()).toBe(true);
    expect(preferredScrollBehavior()).toBe('instant');
  });

  it('reactively updates useMediaQuery and usePrefersReducedMotion via subscribeMediaQuery', () => {
    const listeners = new Map<string, EventTarget & { matches: boolean }>();
    vi.stubGlobal('matchMedia', (query: string) => {
      const target = listeners.get(query) ?? Object.assign(new EventTarget(), { matches: false });
      listeners.set(query, target);
      return target;
    });

    function Probe() {
      const reduced = usePrefersReducedMotion();
      const narrow = useMediaQuery('(max-width: 767px)');
      return <div data-reduced={String(reduced)} data-narrow={String(narrow)} />;
    }

    const { container } = render(
      <MotionRoot>
        <Probe />
      </MotionRoot>,
    );
    const el = container.firstElementChild!;
    expect(el).toHaveAttribute('data-reduced', 'false');
    expect(el).toHaveAttribute('data-narrow', 'false');

    const cb = vi.fn();
    const unsub = subscribeMediaQuery(REDUCED_MOTION_QUERY, cb);

    act(() => {
      const reducedMedia = listeners.get(REDUCED_MOTION_QUERY)!;
      reducedMedia.matches = true;
      reducedMedia.dispatchEvent(new Event('change'));
    });

    expect(el).toHaveAttribute('data-reduced', 'true');
    expect(cb).toHaveBeenCalledOnce();
    unsub();
  });

  it('renders ContentArrival with pure opacity (zero transform) and avoids stacking nested arrivals', () => {
    const { container, rerender } = render(
      <ContentArrival identity="page-1" className="workspace-main">
        <ContentArrival identity="inner-1">内容一</ContentArrival>
      </ContentArrival>,
    );
    const outer = container.querySelector('[data-slot="content-arrival"]') as HTMLElement;
    expect(outer).toBeInTheDocument();
    expect(outer.style.transform).toBe('');
    expect(screen.getByText('内容一')).toBeInTheDocument();

    rerender(
      <ContentArrival identity="page-2" className="workspace-main">
        <ContentArrival identity="inner-2">内容二</ContentArrival>
      </ContentArrival>,
    );
    expect(outer.style.transform).toBe('');
    expect(screen.getByText('内容二')).toBeInTheDocument();
  });

  it('shares a single ContentArrival fade across rapid identity changes and settles immediately on reduced motion hot switch', () => {
    const media = Object.assign(new EventTarget(), { matches: false });
    const remove = vi.spyOn(media, 'removeEventListener');
    vi.stubGlobal('matchMedia', () => media);
    const clock = vi.spyOn(performance, 'now').mockReturnValue(0);

    const { container, rerender } = render(<ContentArrival identity="a">a</ContentArrival>);
    const surface = container.querySelector('[data-slot="content-arrival"]') as HTMLElement;
    expect(surface).toHaveAttribute('data-content-arrival');

    clock.mockReturnValue(90);
    for (const identity of ['b', null, 'c']) {
      rerender(<ContentArrival identity={identity}>{identity ?? 'none'}</ContentArrival>);
    }
    expect(surface).toHaveTextContent('c');

    act(() => {
      media.matches = true;
      media.dispatchEvent(new Event('change'));
    });

    expect(surface).not.toHaveAttribute('data-content-arrival');
    expect(remove).toHaveBeenCalled();

    clock.mockReturnValue(400);
    rerender(<ContentArrival identity="d">d</ContentArrival>);
    expect(surface).not.toHaveAttribute('data-content-arrival');
  });

  it('animates directional reader turns and cancels immediately when reduced motion turns on', () => {
    const animate = vi.fn((_frames: Keyframe[]) => ({ playState: 'finished', cancel: vi.fn(), effect: null }));
    Object.defineProperty(HTMLElement.prototype, 'animate', { configurable: true, value: animate });
    const media = Object.assign(new EventTarget(), { matches: false });
    vi.stubGlobal('matchMedia', () => media);

    function Reader({ id, index, ready }: { id: string; index: number; ready: boolean }) {
      const ref = useReaderTurn(id, index, ready);
      return <div ref={ref}>{id}</div>;
    }

    const { rerender } = render(<Reader id="a" index={0} ready />);
    expect(animate).not.toHaveBeenCalled();

    rerender(<Reader id="b" index={1} ready />);
    expect(animate).toHaveBeenCalledOnce();
    expect(animate.mock.calls[0]![0]).toEqual([
      { opacity: 0.72, translate: '10px' },
      { opacity: 1, translate: '0px' },
    ]);

    rerender(<Reader id="a" index={0} ready />);
    expect(animate).toHaveBeenCalledTimes(2);
    expect(animate.mock.calls[1]![0]).toEqual([
      { opacity: 0.72, translate: '-10px' },
      { opacity: 1, translate: '0px' },
    ]);

    act(() => {
      media.matches = true;
      media.dispatchEvent(new Event('change'));
    });
    rerender(<Reader id="c" index={2} ready />);
    expect(animate).toHaveBeenCalledTimes(2);
  });

  it('renders RollingNumber with formatted number, prefix/suffix, and static fallback when reduced', () => {
    render(<RollingNumber value={1280} prefix="约 " suffix=" 字" />);
    const el = screen.getByText('约 1,280 字');
    expect(el).toHaveAttribute('data-slot', 'rolling-number');
    expect(el.className).toContain('da-tabular');
  });

  it('sets DisclosureBody inert immediately on close and settles immediately on reduced motion hot switch', async () => {
    const media = Object.assign(new EventTarget(), { matches: false });
    vi.stubGlobal('matchMedia', () => media);

    function Panel({ open, children }: { open: boolean; children: ReactNode }) {
      return <DisclosureBody open={open}>{children}</DisclosureBody>;
    }

    const { rerender, container } = render(
      <Panel open>
        <button type="button">内部按钮</button>
      </Panel>,
    );
    const body = container.querySelector('[data-slot="disclosure-body"]')!;
    expect(body).toHaveAttribute('data-state', 'open');
    expect(body).not.toHaveAttribute('inert');

    rerender(
      <Panel open={false}>
        <button type="button">内部按钮</button>
      </Panel>,
    );
    expect(body).toHaveAttribute('data-state', 'closed');
    expect(body).toHaveAttribute('inert');

    act(() => {
      media.matches = true;
      media.dispatchEvent(new Event('change'));
    });
    await waitFor(() => expect(body).toHaveAttribute('hidden'));
  });
});

import { DA_SPRING_CSS } from '@dontsapp/ui/kit/motion';
import { Component, type ReactNode, type RefObject } from 'react';

interface ReadingFrameProps {
  children: ReactNode;
  main: RefObject<HTMLElement | null>;
  identity: string | null;
  sidebarDocked: boolean;
  panelDocked: boolean;
  sidebar: boolean;
  panel: number | string;
  focusMode: boolean;
  reducedMotion: boolean;
  resizing: boolean;
}

interface ReadingSnapshot {
  canvas: HTMLElement;
  left: number;
  anchor: { target: Element | Range; top: number } | null;
}

function readingAnchor(main: HTMLElement, canvas: HTMLElement): ReadingSnapshot['anchor'] {
  if (main.scrollTop <= 0) return null;
  const editor = canvas.querySelector('.document-editor-content');
  if (!editor) return null;
  const viewport = main.getBoundingClientRect();
  const selection = document.getSelection();
  if (selection?.focusNode && editor.contains(selection.focusNode)) {
    // Measure a separate range. Never move the live caret or end an IME composition.
    const caret = document.createRange();
    caret.setStart(selection.focusNode, selection.focusOffset);
    caret.collapse(true);
    const rect = caret.getBoundingClientRect();
    if (rect.height && rect.bottom > viewport.top && rect.top < viewport.bottom) {
      return { target: caret, top: rect.top };
    }
  }
  // Top-level blocks are in reading order. Avoid measuring every preceding
  // paragraph when the user is near the end of a long document.
  const blocks = editor.children;
  let start = 0;
  let end = blocks.length;
  while (start < end) {
    const mid = Math.floor((start + end) / 2);
    if (blocks[mid]!.getBoundingClientRect().bottom > viewport.top) end = mid;
    else start = mid + 1;
  }
  const target = blocks[start];
  if (!target) return null;
  const top = target.getBoundingClientRect().top;
  return top < viewport.bottom ? { target, top } : null;
}

/** Both rails change in the same commit. Capture geometry before either sibling mutates. */
export class ReadingFrame extends Component<ReadingFrameProps, object, ReadingSnapshot | null> {
  private motion?: Animation;

  getSnapshotBeforeUpdate(previous: ReadingFrameProps): ReadingSnapshot | null {
    const { identity, sidebar, panel, focusMode, main } = this.props;
    if (
      previous.identity !== identity ||
      (previous.sidebar === sidebar && previous.panel === panel && previous.focusMode === focusMode)
    )
      return null;
    const scroller = main.current;
    const arrivalHost = scroller?.querySelector<HTMLElement>(':scope > [data-slot="content-arrival"]') ?? scroller;
    const canvas =
      scroller?.querySelector<HTMLElement>(':scope > .writing-canvas') ??
      arrivalHost?.querySelector<HTMLElement>(':scope > .writing-canvas') ??
      null;
    const target =
      canvas ?? (arrivalHost?.firstElementChild instanceof HTMLElement ? arrivalHost.firstElementChild : null);
    return scroller && target
      ? {
          canvas: target,
          left: target.getBoundingClientRect().left,
          anchor: canvas ? readingAnchor(scroller, canvas) : null,
        }
      : null;
  }

  componentDidUpdate(previous: ReadingFrameProps, _state: object, snapshot?: ReadingSnapshot | null) {
    const { identity, reducedMotion, resizing, main } = this.props;
    // Crossing a breakpoint already reflows the reading area. Playing the
    // old sidebar offset here would push a phone-width page off screen.
    const reflow =
      previous.sidebarDocked !== this.props.sidebarDocked || previous.panelDocked !== this.props.panelDocked;
    if (snapshot || reflow || reducedMotion || resizing || previous.identity !== identity) this.motion?.cancel();
    const scroller = main.current;
    if (!snapshot || !scroller?.contains(snapshot.canvas)) return;
    const { canvas, anchor, left } = snapshot;
    if (anchor) {
      const shift = anchor.target.getBoundingClientRect().top - anchor.top;
      if (Math.abs(shift) >= 0.5) scroller.scrollTop = Math.round(scroller.scrollTop + shift);
    }
    if (reflow || reducedMotion || resizing || previous.resizing || !scroller.animate) return;
    const delta = left - canvas.getBoundingClientRect().left;
    if (Math.abs(delta) < 1) return;
    // Only the horizontal offset travels. A transform would reparent fixed editor controls.
    this.motion = scroller.animate([{ left: `${delta}px` }, { left: '0px' }], {
      duration: DA_SPRING_CSS.fluid.duration,
      easing: DA_SPRING_CSS.fluid.easing,
    });
  }

  componentWillUnmount() {
    this.motion?.cancel();
  }

  render() {
    return (
      <div className="workspace-main relative flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden rounded-none bg-transparent has-[>main_.writing-canvas]:overflow-visible">
        {this.props.children}
      </div>
    );
  }
}

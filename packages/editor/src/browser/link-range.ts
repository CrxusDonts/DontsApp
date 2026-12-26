import { type Editor, getMarkRange } from '@tiptap/core';
import type { Mark } from '@tiptap/pm/model';
import { NodeSelection } from '@tiptap/pm/state';

export type ActiveLink = { anchor: HTMLAnchorElement; from: number; to: number; mark: Mark; href: string };

export function findLink(editor: Editor, anchor: HTMLAnchorElement): ActiveLink | undefined {
  // A touch click can arrive before ProseMirror releases the previous image selection.
  const { selection } = editor.state;
  if (!selection.empty && !(selection instanceof NodeSelection)) return;
  const href = anchor.getAttribute('href');
  if (!href) return;
  try {
    const pos = editor.state.doc.resolve(editor.view.posAtDOM(anchor, 0));
    const mark = pos.nodeAfter?.marks.find(mark => mark.type.name === 'link' && mark.attrs.href === href);
    const range = mark && getMarkRange(pos, mark.type, mark.attrs);
    if (mark && range) return { anchor, href, mark, ...range };
  } catch {
    // The link may have disappeared between the click and the DOM lookup.
  }
}

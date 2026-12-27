import { expect, type Locator, type Page } from '@playwright/test';
import type { Editor } from '@tiptap/react';

/** Wait for both browser selectionchange and ProseMirror's selection observer. */
export async function expectCaretAtParagraphEnd(editor: Locator, blockId: string, text: string) {
  await expect
    .poll(() =>
      editor.evaluate(
        (el, { blockId, text }) => {
          const e = (el as HTMLElement & { editor: Editor }).editor;
          const native = window.getSelection();
          const selection = e.state.selection;
          if (!native?.isCollapsed || !native.anchorNode || !el.contains(native.anchorNode) || !selection.empty)
            return false;
          const parent = selection.$from.parent;
          if (
            parent.attrs.blockId !== blockId ||
            parent.textContent !== text ||
            selection.$from.parentOffset !== parent.content.size
          )
            return false;
          return e.view.posAtDOM(native.anchorNode, native.anchorOffset) === selection.from;
        },
        { blockId, text },
      ),
    )
    .toBe(true);
}

export async function selectParagraph(page: Page, element: Locator) {
  await element.click();
  await expect(page.getByRole('textbox', { name: '正文编辑器', exact: true })).toBeFocused();
  await element.evaluate(el => {
    const range = document.createRange();
    range.selectNodeContents(el);
    const selection = window.getSelection()!;
    selection.removeAllRanges();
    selection.addRange(range);
    document.dispatchEvent(new Event('selectionchange'));
  });
  await expect(page.getByRole('toolbar', { name: '文字格式' })).toBeVisible();
}

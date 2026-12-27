import { expect, type Page, test } from '@playwright/test';

const entry = new URL('../../flutter_client/assets/editor/index.html', import.meta.url).href;

async function openEditor(page: Page) {
  await page.goto(entry);
  await page.evaluate(() =>
    window.dontsappReceive({
      type: 'open',
      session: 'editing-menu',
      content: { type: 'doc', content: [{ type: 'paragraph', attrs: { blockId: 'first' } }] },
    }),
  );
  const editor = page.locator('.tiptap');
  await editor.focus();
  return editor;
}

test('scrolling the command list keeps the reader at their chosen option', async ({ page }) => {
  await openEditor(page);
  await page.keyboard.insertText('/');
  const menu = page.getByRole('listbox');
  await expect(menu).toBeVisible();
  const stayedAtEnd = await menu.evaluate(async node => {
    node.scrollTop = node.scrollHeight;
    await new Promise(requestAnimationFrame);
    await new Promise(requestAnimationFrame);
    return node.scrollTop > 0 && node.scrollTop + node.clientHeight >= node.scrollHeight - 1;
  });
  expect(stayedAtEnd).toBe(true);
  await page.keyboard.press('ArrowDown');
  await expect(menu.getByRole('option', { name: /一级标题/ })).toBeInViewport();
});

test('block actions keep full rows after resizing and reopen at the first action', async ({ page }) => {
  await page.setViewportSize({ width: 950, height: 754 });
  await openEditor(page);
  const toggle = page.getByRole('button', { name: '块操作' });
  const menu = page.locator('#block-menu');
  await toggle.click();
  const fits = () =>
    menu.evaluate(node => {
      const bounds = node.getBoundingClientRect();
      const items = Array.from(node.querySelectorAll('button:not([hidden])'), button => button.getBoundingClientRect());
      const visible = items.filter(r => r.top < bounds.bottom - 1 && r.bottom > bounds.top + 1);
      return (
        bounds.left >= 7 &&
        bounds.top >= 7 &&
        bounds.bottom <= innerHeight - 7 &&
        bounds.right <= innerWidth - 7 &&
        visible.length >= 3 &&
        visible.every(r => r.top >= bounds.top - 0.5 && r.bottom <= bounds.bottom + 0.5)
      );
    });
  await expect.poll(fits).toBe(true);
  await page.setViewportSize({ width: 530, height: 381 });
  await expect.poll(fits).toBe(true);
  const initial = menu.getByRole('button', { name: '在上方插入块' });
  await page.keyboard.press('End');
  await expect(menu.locator(':focus')).toBeInViewport({ ratio: 1 });
  await expect.poll(() => menu.evaluate(el => el.scrollTop)).toBeGreaterThan(0);
  await page.keyboard.press('Home');
  await expect(initial).toBeFocused();
  await page.keyboard.press('End');
  await page.keyboard.press('Escape');
  await expect(toggle).toBeFocused();
  await page.keyboard.press('Enter');
  await expect(initial).toBeFocused();
  await expect(initial).toBeInViewport({ ratio: 1 });
  await expect.poll(fits).toBe(true);
});

for (const reducedMotion of ['no-preference', 'reduce'] as const) {
  test.describe(reducedMotion, () => {
    test.beforeEach(async ({ page }) => {
      await page.emulateMedia({ reducedMotion });
    });

    test('keyboard command navigation updates the highlight and keeps the caret in the document', async ({ page }) => {
      const editor = await openEditor(page);
      await page.keyboard.insertText('/');
      const menu = page.getByRole('listbox');
      const heading = menu.getByRole('option', { name: /一级标题/ });
      await expect(heading).toBeVisible();
      const transitions = await menu.evaluateHandle(node => {
        const selected: string[] = [];
        node.addEventListener('transitionrun', event => {
          if (
            event instanceof TransitionEvent &&
            event.propertyName === 'background-color' &&
            event.target instanceof HTMLElement &&
            event.target.getAttribute('aria-selected') === 'true'
          ) {
            selected.push(event.target.textContent ?? '');
          }
        });
        return selected;
      });
      await page.keyboard.press('ArrowDown');
      await expect(heading).toHaveAttribute('aria-selected', 'true');
      if (reducedMotion === 'no-preference') {
        await expect.poll(() => transitions.jsonValue()).toEqual([expect.stringContaining('一级标题')]);
      } else {
        await expect(heading).toHaveCSS('transition-duration', '0s');
      }
      await expect(editor).toBeFocused();
      await page.keyboard.press('Enter');
      await page.keyboard.insertText('标题');
      await expect(editor.getByRole('heading', { level: 1 })).toHaveText('标题');
      await expect(menu).toBeHidden();
    });

    test('closing block actions immediately restores focus and disables interaction through the fade', async ({
      page,
    }) => {
      await openEditor(page);
      const toggle = page.getByRole('button', { name: '块操作' });
      const menu = page.locator('#block-menu');
      await toggle.click();
      await expect(menu.getByRole('button', { name: '在上方插入块' })).toBeFocused();
      await menu.evaluate(async node => {
        await Promise.all(node.getAnimations().map(animation => animation.finished));
      });
      const exit = await menu.evaluateHandle(node => {
        const faded: boolean[] = [];
        node.addEventListener('transitionrun', event => {
          if (
            event instanceof TransitionEvent &&
            event.propertyName === 'opacity' &&
            node instanceof HTMLElement &&
            node.inert
          ) {
            faded.push(getComputedStyle(node).pointerEvents === 'none');
          }
        });
        return faded;
      });
      await page.keyboard.press('Escape');
      await expect(toggle).toBeFocused();
      await expect(toggle).toHaveAttribute('aria-expanded', 'false');
      if (reducedMotion === 'no-preference') {
        await expect.poll(() => exit.jsonValue()).toEqual([true]);
      } else {
        expect(await menu.evaluate(node => node.getAnimations().length)).toBe(0);
      }
      await expect(menu).toBeHidden();
      await page.keyboard.press('Enter');
      await expect(menu.getByRole('button', { name: '在上方插入块' })).toBeFocused();
    });
  });
}

import { expect, type Locator, type Page, test } from '@playwright/test';

test.skip(process.env.E2E_LAYOUT_FIXTURE !== 'true', 'Uses the isolated writing fixture.');

for (const reducedMotion of ['no-preference', 'reduce'] as const) {
  test.describe(`editing controls with ${reducedMotion} motion`, () => {
    async function openEditor(page: Page, content: 'table' | 'empty') {
      await page.emulateMedia({ reducedMotion });
      await page.goto(`/tests/e2e/fixtures/editor-controls.html?${content}`);
      return page.getByRole('textbox', { name: '正文编辑器' });
    }

    async function watchInnerSurface(page: Page, innerSelector: string) {
      await page.evaluate(selector => {
        const samples: Array<{ opacity: number; transform: string }> = [];
        Object.assign(window, { __watchedSurfaceSamples: samples });
        const record = (node: Element | null) => {
          if (!node) return;
          const style = getComputedStyle(node);
          samples.push({ opacity: Number(style.opacity), transform: style.transform });
        };
        record(document.querySelector(selector));
        const observer = new MutationObserver(() => {
          const target = document.querySelector(selector);
          if (target) {
            record(target);
            if (samples.length >= 2) observer.disconnect();
          }
        });
        observer.observe(document.body, {
          childList: true,
          subtree: true,
          attributes: true,
          attributeFilter: ['style'],
        });
        setTimeout(() => observer.disconnect(), 1500);
      }, innerSelector);
    }

    async function expectAnchoredEntrance(outer: Locator, inner: Locator, checkWatchedSamples = false) {
      await expect(outer).toBeVisible();
      const outerStyle = await outer.evaluate(el => {
        const style = getComputedStyle(el);
        return {
          transform: style.transform,
          transitionProperty: style.transitionProperty,
          transitionDuration: style.transitionDuration,
        };
      });
      // Outer Floating UI shell must never transition left/top or carry a transform.
      expect(outerStyle.transform).toBe('none');
      expect(outerStyle.transitionDuration).toBe('0s');
      expect(outerStyle.transitionProperty).not.toContain('left');
      expect(outerStyle.transitionProperty).not.toContain('top');

      await expect(inner).toHaveCSS('opacity', '1');
      await expect(inner).toHaveCSS('transform', 'none');

      if (checkWatchedSamples) {
        const samples = await outer
          .page()
          .evaluate(
            () =>
              (window as unknown as { __watchedSurfaceSamples?: Array<{ opacity: number; transform: string }> })
                .__watchedSurfaceSamples ?? [],
          );
        expect(samples.length).toBeGreaterThan(0);
        if (reducedMotion === 'reduce') {
          expect(samples[0]!.opacity).toBe(1);
          expect(samples[0]!.transform).toBe('none');
        } else {
          expect(samples.some(sample => sample.opacity < 1 || sample.transform !== 'none')).toBe(true);
        }
      }
    }

    test('table actions stay attached to their trigger during entrance and release the keyboard', async ({ page }) => {
      const editor = await openEditor(page, 'table');
      const cell = editor.getByRole('cell', { name: 'MinIO' });
      await cell.click();
      const toolbar = page.getByRole('group', { name: '表格操作' });
      await expectAnchoredEntrance(toolbar, toolbar.locator('[data-slot="table-toolbar-surface"]'));

      const more = toolbar.getByText('更多', { exact: true });
      await more.click();
      const panel = toolbar.locator('.table-more-actions');
      await expectAnchoredEntrance(panel, panel.locator('[data-slot="table-more-surface"]'));
      const triggerBox = (await more.boundingBox())!;
      await expect
        .poll(async () => {
          const box = (await panel.boundingBox())!;
          return Math.abs(box.x + box.width - triggerBox.x - triggerBox.width);
        })
        .toBeLessThan(2);

      await page.keyboard.press('Escape');
      await expect(panel).toBeHidden();
      await expect(more).toBeFocused();
      await cell.click();
      await page.keyboard.type('X');
      await expect(cell).toContainText('X');
    });

    test('block and command menus track keyboard changes and dismiss into the current edit', async ({ page }) => {
      const editor = await openEditor(page, 'empty');
      const paragraph = editor.locator(':scope > p').last();
      await paragraph.hover();
      const grip = page.getByRole('button', { name: '块操作', exact: true });
      await watchInnerSurface(page, '[data-slot="block-menu-surface"]');
      await grip.click();
      const block = page.getByRole('menu', { name: '块操作菜单' });
      await expectAnchoredEntrance(block, block.locator('[data-slot="block-menu-surface"]'), true);
      await expect(block.getByRole('menuitem', { name: '在上方插入块' })).toBeFocused();
      await page.keyboard.press('ArrowDown');
      await expect(block.getByRole('menuitem', { name: '在下方插入块' })).toBeFocused();
      await page.keyboard.press('Escape');
      await expect(grip).toBeFocused();

      await paragraph.click();
      await watchInnerSurface(page, '[data-slot="slash-menu-surface"]');
      await page.keyboard.type('/');
      const slash = page.getByRole('listbox', { name: '插入块' });
      const slashSurface = slash.locator('[data-slot="slash-menu-surface"]');
      await expectAnchoredEntrance(slash, slashSurface, true);
      await slashSurface.evaluate(el => {
        el.dataset.entranceInstance = 'initial';
      });
      await page.keyboard.type('heading');
      await page.keyboard.press('ArrowDown');
      await expect(slash.getByRole('option', { selected: true })).toContainText('二级标题');
      await expect(slashSurface).toHaveAttribute('data-entrance-instance', 'initial');
      await page.keyboard.press('Escape');
      await expect(slash).toHaveCount(0);

      await page.keyboard.press('Enter');
      await watchInnerSurface(page, '[data-slot="internal-link-menu-surface"]');
      await page.keyboard.type('[[');
      const links = page.getByRole('listbox', { name: '链接到页面' });
      await expectAnchoredEntrance(links, links.locator('[data-slot="internal-link-menu-surface"]'), true);
      await page.keyboard.press('Escape');
      await page.keyboard.type('continue');
      await expect(links).toHaveCount(0);
      await expect(paragraph).toHaveText('[[continue');
      await expect(editor).toBeFocused();
    });

    test('selection and link editing preserve the selected text and restore keyboard focus', async ({ page }) => {
      const editor = await openEditor(page, 'empty');
      const paragraph = editor.locator(':scope > p').last();
      await paragraph.click();
      await page.keyboard.type('writing');
      for (let i = 0; i < 'writing'.length; i++) await page.keyboard.press('Shift+ArrowLeft');
      const toolbar = page.getByRole('toolbar', { name: '文字格式' });
      await expectAnchoredEntrance(toolbar, toolbar.locator('[data-slot="selection-toolbar-surface"]'));
      await toolbar.click({ position: { x: 3, y: 16 } });
      await expect(editor).toBeFocused();
      await expect.poll(() => page.evaluate(() => getSelection()?.toString())).toBe('writing');

      await toolbar.getByRole('button', { name: '添加链接' }).click();
      const linkPopover = page.locator('[data-slot="popover-content"][aria-label="编辑链接"]');
      await expect(linkPopover).toBeVisible();
      await page.getByRole('textbox', { name: '链接地址' }).fill('https://example.test');
      const target = () => page.evaluate(() => Array.from(CSS.highlights.get('da-selection-target') ?? [], String));
      await expect.poll(target).toEqual(['writing']);
      await expect
        .poll(() =>
          linkPopover.evaluate(el => {
            const line = Array.from(CSS.highlights.get('da-selection-target') ?? [])[0];
            if (!(line instanceof Range)) return false;
            const text = line.getBoundingClientRect();
            const panel = el.getBoundingClientRect();
            return panel.top >= text.bottom || panel.bottom <= text.top;
          }),
        )
        .toBe(true);
      await page.getByRole('button', { name: '应用链接' }).click();
      await expect(linkPopover).toHaveCount(0);
      await expect.poll(target).toEqual([]);
      const anchor = paragraph.getByRole('link');
      await expect(anchor).toHaveText('writing');

      await expect(editor).toBeFocused();
      await page.keyboard.press('ArrowRight');
      await expect(toolbar).toBeHidden();
      await watchInnerSurface(page, '.link-hover-card > div');
      await anchor.click();
      const card = page.getByRole('dialog', { name: '链接操作' });
      await expectAnchoredEntrance(card, card.locator('> div'), true);

      const edit = card.getByRole('button', { name: '编辑', exact: true });
      await watchInnerSurface(page, '.link-hover-card > form');
      await edit.click();
      const input = card.getByRole('textbox', { name: '链接地址' });
      await expectAnchoredEntrance(card, card.locator('form'), true);
      await expect(input).toBeFocused();

      await page.keyboard.type('https://discard.test');
      await expect(input).toHaveValue('https://discard.test');
      await card.getByRole('button', { name: '取消', exact: true }).press('Enter');
      await expect(edit).toBeFocused();
      await expect(anchor).toHaveAttribute('href', 'https://example.test');
      await page.keyboard.press('Escape');
      await expect(card).toHaveCount(0);
      await expect(editor).toBeFocused();
      await page.keyboard.type('X');
      await expect(paragraph).toContainText('X');
    });
  });
}

import { expect, type Locator, type Page, test } from '@playwright/test';

const entry = new URL('../../flutter_client/assets/editor/index.html', import.meta.url).href;

test('the selection toolbar retains the chosen text while applying marks and a link', async ({ page }) => {
  await page.goto(entry);
  await page.evaluate(() => {
    window.dontsappReceive({
      type: 'open',
      session: 'formatting-test',
      content: {
        type: 'doc',
        content: [{ type: 'paragraph', content: [{ type: 'text', text: '具体方案' }], attrs: { blockId: 'format' } }],
      },
    });
  });
  const editor = page.locator('.tiptap');
  await editor.click();
  await editor.press('ControlOrMeta+a');
  const toolbar = page.getByRole('group', { name: '文字格式', exact: true });
  await toolbar.getByRole('button', { name: '下划线' }).click();
  await expect(editor.locator('u')).toHaveText('具体方案');
  await toolbar.getByRole('button', { name: '添加链接' }).click();
  const address = toolbar.getByRole('textbox', { name: '链接地址' });
  await expect(address).toBeFocused();
  const target = () => page.evaluate(() => Array.from(CSS.highlights.get('da-selection-target') ?? [], String));
  await expect.poll(target).toEqual(['具体方案']);
  await address.fill('javascript:invalid');
  await address.press('Enter');
  await expect(toolbar.getByRole('status')).toHaveText('请输入有效的 HTTP、HTTPS 或邮件链接');
  await expect(editor.locator('a')).toHaveCount(0);
  await address.fill('https://example.invalid/article');
  await address.press('Enter');
  await expect(editor.locator('a')).toHaveAttribute('href', 'https://example.invalid/article');
  await expect(editor.locator('a u, u a')).toHaveText('具体方案');
  await expect.poll(target).toEqual([]);
  await expect(editor.locator('[data-blockid="format"]')).toHaveCount(1);
});

async function selectLine(page: Page, last = false) {
  await page.goto(entry);
  await page.evaluate(long => {
    window.dontsappReceive({
      type: 'open',
      session: 'selection-placement',
      agentEnabled: true,
      title: '周末的城市漫步',
      content: {
        type: 'doc',
        content: Array.from({ length: long ? 9 : 1 }, (_, index) => ({
          type: 'paragraph',
          attrs: { blockId: 'line-' + index },
          content: [{ type: 'text', text: '沿着河堤出发，穿过第一座桥，在老邮局对面拐进去。书店九点开门。' }],
        })),
      },
    });
  }, last);
  const line = page.locator('.tiptap p').last();
  await line.evaluate(block => {
    (block.closest('.tiptap') as HTMLElement).focus();
    const text = block.firstChild!;
    const end = text.textContent!.length;
    getSelection()!.setBaseAndExtent(text, end, text, end - 1);
    document.dispatchEvent(new Event('selectionchange'));
  });
  const toolbar = page.getByRole('group', { name: '文字格式', exact: true });
  await expect(toolbar).toBeVisible();
  return toolbar;
}

async function expectInsidePane(panel: Locator) {
  await expect(panel).toBeVisible();
  await expect
    .poll(
      () =>
        panel.evaluate(node => {
          const rect = node.getBoundingClientRect();
          return (
            rect.left >= 7 &&
            rect.top >= 7 &&
            rect.right <= innerWidth - 7 &&
            rect.bottom <= innerHeight - 7 &&
            node.scrollWidth <= node.clientWidth + 1
          );
        }),
      { timeout: 2200 },
    )
    .toBe(true);
}

for (const [width, height] of [
  [530, 478],
  [320, 568],
]) {
  test('format menus fit the editor pane and retain the selection at width ' + width, async ({ page }) => {
    await page.setViewportSize({ width, height });
    const toolbar = await selectLine(page);
    await expectInsidePane(toolbar);
    for (const label of ['更多格式', '文字色与高亮', '段落类型', '选区询问 Agent', '添加链接']) {
      const trigger = toolbar.locator('[aria-label="' + label + '"]').first();
      await trigger.click();
      const panel = toolbar.locator('details[open] .selection-panel, .selection-link:not([hidden])');
      await expectInsidePane(panel);
      await page.keyboard.press('Escape');
      await expect(panel).toHaveCount(0);
      await expect(page.locator('.tiptap')).toBeFocused();
    }
    await expect(toolbar.locator(':scope > button > svg[aria-hidden="true"]')).toHaveCount(7);
    await toolbar.locator('summary[aria-label="段落类型"]').click();
    await toolbar.getByRole('button', { name: '二级标题' }).click();
    // Conversion selects the whole block. Select text again to reopen the format toolbar.
    const heading = page.locator('.tiptap h2');
    await expect(heading).toHaveCount(1);
    await heading.click({ position: { x: 3, y: 12 } });
    await page.keyboard.press('Shift+ArrowRight');
    await expect(toolbar.locator('summary[aria-label="段落类型"]')).toHaveText('二级标题');
  });
}

test('a visible selection stays on screen on resize without undoing a deliberate scroll', async ({ page }) => {
  await page.setViewportSize({ width: 950, height: 770 });
  const toolbar = await selectLine(page, true);
  const selected = () =>
    page.evaluate(() => {
      const { top, bottom } = getSelection()!.getRangeAt(0).getBoundingClientRect();
      return top >= 0 && bottom <= innerHeight && getSelection()!.toString().length === 1;
    });
  await expect.poll(selected).toBe(true);
  await page.setViewportSize({ width: 530, height: 370 });
  await expect.poll(selected, { timeout: 2200 }).toBe(true);
  await expectInsidePane(toolbar);
  await page.evaluate(() => scrollTo(0, 0));
  await expect.poll(selected).toBe(false);
  await page.setViewportSize({ width: 480, height: 345 });
  await expect(toolbar).toBeHidden();
  expect(await page.evaluate(() => scrollY)).toBe(0);
});

test('cancelling native search restores the same passage once and cannot target another page', async ({ page }) => {
  const action = (detail: string) =>
    page.evaluate(
      detail => !document.dispatchEvent(new CustomEvent('dontsapp-palette-focus', { detail, cancelable: true })),
      detail,
    );
  const toolbar = await selectLine(page);
  const body = page.locator('.tiptap');
  const title = page.locator('#doc-title');
  expect(await action('capture')).toBe(true);
  await title.focus();
  await page.evaluate(() => getSelection()?.removeAllRanges());
  expect(await action('restore')).toBe(true);
  await expect(body).toBeFocused();
  await expect(toolbar).toBeVisible();
  expect(await page.evaluate(() => getSelection()?.toString())).toBe('。');
  expect(await action('restore')).toBe(false);

  await title.focus();
  await title.evaluate(node => (node as HTMLTextAreaElement).setSelectionRange(2, 4));
  expect(await action('capture')).toBe(true);
  await body.focus();
  expect(await action('restore')).toBe(true);
  await expect(title).toBeFocused();
  expect(await title.evaluate(node => (node as HTMLTextAreaElement).selectionStart)).toBe(2);

  await body.focus();
  expect(await action('capture')).toBe(true);
  await page.keyboard.insertText('新内容');
  expect(await action('restore')).toBe(false);
  expect(await action('capture')).toBe(true);
  expect(await action('discard')).toBe(false);
  expect(await action('restore')).toBe(false);
  expect(await action('capture')).toBe(true);
  await page.evaluate(() =>
    window.dontsappReceive({
      type: 'open',
      session: 'another-page',
      title: '另一页',
      content: { type: 'doc', content: [{ type: 'paragraph', attrs: { blockId: 'new' } }] },
    }),
  );
  await expect(title).toHaveValue('另一页');
  expect(await action('restore')).toBe(false);
});

test('toolbar padding cannot steal focus and opening a link keeps the chosen line legible', async ({ page }) => {
  await page.setViewportSize({ width: 950, height: 754 });
  const bar = await selectLine(page, true);
  const body = page.locator('.tiptap');
  const line = body.locator('p').last();
  await line.evaluate(block => {
    const text = block.firstChild!;
    getSelection()!.setBaseAndExtent(text, 0, text, text.textContent!.length);
    document.dispatchEvent(new Event('selectionchange'));
  });
  await bar.click({ position: { x: 3, y: 16 } });
  await expect(body).toBeFocused({ timeout: 1500 });
  await expect.poll(() => page.evaluate(() => getSelection()!.toString())).toBe(await line.textContent());
  await bar.getByRole('button', { name: '添加链接' }).click();
  const panel = bar.locator('.selection-link');
  await expect(bar.getByRole('textbox', { name: '链接地址' })).toBeFocused();
  await expectInsidePane(panel);
  await expect
    .poll(
      async () => {
        const [anchor, bounds] = await Promise.all([line.boundingBox(), panel.boundingBox()]);
        return !!anchor && !!bounds && (bounds.y + bounds.height <= anchor.y || bounds.y >= anchor.y + anchor.height);
      },
      { timeout: 1500 },
    )
    .toBe(true);
});

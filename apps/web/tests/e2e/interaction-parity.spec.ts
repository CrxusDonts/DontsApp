import { expect, test } from '@playwright/test';

test.skip(process.env.E2E_LAYOUT_FIXTURE !== 'true', 'Requires the isolated Vite fixture');
test.beforeEach(async ({ page }) => {
  await page.goto('/tests/e2e/fixtures/interaction-parity.html');
});

test('workspace drag rolls back on Escape and remembers only committed width', async ({ page }) => {
  const handle = page.getByRole('separator', { name: '调整右侧预览宽度' });
  const original = Number(await handle.getAttribute('aria-valuenow'));
  const rect = (await handle.boundingBox())!;
  await page.mouse.move(rect.x + 4, rect.y + 10);
  await page.mouse.down();
  await page.mouse.move(rect.x - 40, rect.y + 10, { steps: 4 });
  await expect(handle).toHaveAttribute('aria-valuenow', String(original + 44));
  await page.keyboard.press('Escape');
  await page.mouse.up();
  await expect(handle).toHaveAttribute('aria-valuenow', String(original));
  await handle.press('ArrowRight');
  await page.reload();
  await expect(handle).toHaveAttribute('aria-valuenow', String(original - 16));
  await handle.dblclick();
  await expect(handle).toHaveAttribute('aria-valuenow', String(original));
});

test('quick candidates keep focus, honor IME and commit only the chosen page', async ({ page }) => {
  const input = page.locator('textarea');
  await input.fill('@资料');
  const second = page.getByRole('option', { name: '资料二' });
  await expect(second).toBeVisible();
  await input.press('ArrowDown');
  await expect(input).toBeFocused();
  await expect(input).toHaveAttribute('aria-activedescendant', (await second.getAttribute('id'))!);
  await input.dispatchEvent('keydown', { key: 'Enter', isComposing: true });
  await expect(input).toHaveValue('@资料');
  await input.press('Enter');
  await expect(page.getByRole('button', { name: '移除上下文 资料二' })).toBeVisible();
  await expect(input).toBeFocused();
});

test('a real DataTransfer keeps valid files and identifies empty files', async ({ page }) => {
  const form = page.locator('form');
  const dataTransfer = await page.evaluateHandle(() => {
    const transfer = new DataTransfer();
    transfer.items.add(new File(['ok'], 'good.txt', { type: 'text/plain' }));
    transfer.items.add(new File([], 'empty.txt', { type: 'text/plain' }));
    return transfer;
  });
  await form.dispatchEvent('dragenter', { dataTransfer });
  await expect(form).toHaveAttribute('data-over', 'true');
  await form.dispatchEvent('drop', { dataTransfer });
  await expect(page.getByText('good.txt', { exact: true })).toBeVisible();
  await expect(page.getByRole('alert')).toContainText('empty.txt');
  await expect(form).not.toHaveAttribute('data-over');
});

test('drag pans the original, double click toggles fit and Escape returns focus', async ({ page }) => {
  const trigger = page.getByRole('button', { name: /放大查看/ });
  await trigger.click();
  const canvas = page.locator('.image-viewer-canvas');
  await page.getByRole('button', { name: '原始大小' }).click();
  const rect = (await canvas.boundingBox())!;
  await page.mouse.move(rect.x + 250, rect.y + 200);
  await page.mouse.down();
  await page.mouse.move(rect.x + 105, rect.y + 100, { steps: 6 });
  await page.mouse.up();
  await expect.poll(() => canvas.evaluate(node => node.scrollLeft)).toBeGreaterThan(80);
  await canvas.dblclick();
  await expect(page.getByRole('button', { name: '适应窗口' })).toHaveAttribute('aria-pressed', 'true');
  await page.keyboard.press('Escape');
  await expect(trigger).toBeFocused();
});

test.describe('touch', () => {
  test.use({ hasTouch: true, isMobile: true, viewport: { width: 375, height: 780 } });
  test('segment switches mode and reverse paragraph selection preserves intervening whitespace', async ({ page }) => {
    await page.getByRole('button', { name: '选择摘录' }).tap();
    await page.getByRole('radio', { name: '按段落选择' }).tap();
    await page.getByRole('option', { name: '丙' }).tap();
    await page.getByRole('option', { name: '乙' }).tap();
    const save = page.getByRole('button', { name: '存入摘录', exact: true });
    await expect(save).toBeInViewport();
    await save.tap();
    await expect(page.locator('output')).toHaveJSProperty('textContent', '乙\n\n丙');
  });
});

test.describe('two-finger touch input', () => {
  test.use({ hasTouch: true, isMobile: true, viewport: { width: 375, height: 780 } });
  test('pinch changes image scale without zooming the document', async ({ page, browserName }) => {
    test.skip(browserName !== 'chromium', 'Uses Chromium multi-touch emulation');
    await page.getByRole('button', { name: /放大查看/ }).tap();
    const ratio = page.getByRole('status', { name: '缩放比例' });
    await expect(ratio).toHaveText('17%');
    const touch = await page.context().newCDPSession(page);
    for (const radius of [30, 60, 90, 115, 0]) {
      await touch.send('Input.dispatchTouchEvent', {
        type: radius === 30 ? 'touchStart' : radius ? 'touchMove' : 'touchEnd',
        touchPoints: radius
          ? [
              { x: 180 - radius, y: 350, id: 0 },
              { x: 180 + radius, y: 350, id: 1 },
            ]
          : [],
      });
    }
    await expect.poll(async () => Number.parseInt((await ratio.textContent())!, 10)).toBeGreaterThan(45);
    expect(await page.evaluate(() => visualViewport?.scale)).toBe(1);
  });
});

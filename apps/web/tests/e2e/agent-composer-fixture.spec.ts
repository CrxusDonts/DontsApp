import { join } from 'node:path';
import { expect, test } from '@playwright/test';

test.skip(process.env.E2E_LAYOUT_FIXTURE !== 'true', 'Requires isolated Vite fixture');
test('model selection and context controls remain usable on a narrow screen', async ({ page }, info) => {
  await page.setViewportSize({ width: 360, height: 780 });
  await page.goto('/tests/e2e/fixtures/agent-composer.html');
  await page.getByRole('button', { name: '选择会话模型' }).click();
  await page.getByRole('option', { name: '模型 B' }).click();
  await expect(page.getByRole('button', { name: '选择会话模型' })).toContainText('模型 B');
  await page.getByRole('button', { name: '附加当前文章' }).click();
  await expect(page.getByRole('button', { name: '移除上下文 示例文章' })).toBeVisible();
  await page.screenshot({
    path: process.env.DONTS_TEST_EVIDENCE
      ? join(process.env.DONTS_TEST_EVIDENCE, 'task-15-composer-narrow.png')
      : info.outputPath('composer.png'),
    fullPage: true,
  });
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBeTruthy();
});

test('composition keeps the draft, Shift+Enter inserts a line and Enter queues once during a run', async ({ page }) => {
  await page.goto('/tests/e2e/fixtures/agent-composer.html');
  const input = page.locator('textarea');
  await input.fill('预发改为 6 秒');
  await input.evaluate(el => {
    el.dispatchEvent(new CompositionEvent('compositionstart', { bubbles: true }));
    el.dispatchEvent(
      new KeyboardEvent('keydown', {
        key: 'Enter',
        code: 'Enter',
        isComposing: true,
        keyCode: 229,
        bubbles: true,
        cancelable: true,
      }),
    );
    el.dispatchEvent(new CompositionEvent('compositionend', { bubbles: true }));
  });
  await expect(input).toHaveValue('预发改为 6 秒');
  await expect(page.locator('output')).toBeEmpty();
  await expect(page.getByRole('button', { name: '排队为新任务' })).toBeEnabled();
  await input.press('Shift+Enter');
  await page.keyboard.insertText('生产保持 3 秒');
  await expect(input).toHaveValue('预发改为 6 秒\n生产保持 3 秒');
  await input.press('Enter');
  await expect(page.locator('output')).toHaveText('new_task 预发改为 6 秒 生产保持 3 秒');
  await expect(input).toHaveValue('');
  await expect(input).toBeFocused();
});

test.describe('touch targets during a run', () => {
  test.use({ hasTouch: true, isMobile: true, viewport: { width: 320, height: 640 } });
  test('opposite edges of stop and queue invoke only the intended action', async ({ page }) => {
    await page.goto('/tests/e2e/fixtures/agent-composer.html');
    await page.getByRole('button', { name: '附加当前文章' }).tap();
    await page.locator('textarea').fill('下一条');
    const stop = page.getByRole('button', { name: '停止', exact: true });
    const queue = page.getByRole('button', { name: '排队为新任务' });
    for (const item of [
      stop,
      queue,
      page.getByRole('button', { name: '选择会话模型' }),
      page.getByRole('link', { name: /查看当前文章/ }),
    ]) {
      await expect
        .poll(async () => {
          const box = await item.boundingBox();
          return box && Math.min(box.width, box.height);
        })
        .toBeGreaterThanOrEqual(44);
    }
    const a = (await stop.boundingBox())!;
    const b = (await queue.boundingBox())!;
    expect(a.x + a.width).toBeLessThan(b.x);
    expect(b.x + b.width).toBeLessThanOrEqual(320);
    await stop.tap({ position: { x: a.width - 2, y: 22 } });
    await expect(page.locator('output')).toHaveText('停止');
    await expect(page.locator('textarea')).toHaveValue('下一条');
    await queue.tap({ position: { x: 2, y: 22 } });
    await expect(page.locator('output')).toHaveText('new_task 下一条');
  });
});

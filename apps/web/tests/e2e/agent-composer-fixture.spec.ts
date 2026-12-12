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

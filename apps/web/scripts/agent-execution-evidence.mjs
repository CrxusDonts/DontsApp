import { expect } from '@playwright/test';

export async function openExecutionRecord(page, row, toolName) {
  const steps = row.getByRole('group', { name: '执行步骤', exact: true });
  const toggle = steps.locator('[data-slot="chain-of-thought-trigger"]');
  if ((await toggle.getAttribute('aria-expanded')) !== 'true') await toggle.click();
  const task = await row.getAttribute('data-row-key');
  const inspector = page.getByRole('region', { name: '执行过程', exact: true });
  const readPage = async trigger => {
    const [response] = await Promise.all([
      page.waitForResponse(
        result => new URL(result.url()).pathname === `/api/v1/agent/tasks/${task}/execution-items` && result.ok(),
      ),
      trigger.click(),
    ]);
    return (await response.json()).data;
  };
  let records = await readPage(steps.getByRole('button', { name: '过程与耗时', exact: true }));
  const match = item => item.kind === 'tool' && (!toolName || item.name === toolName);
  while (!records.items.some(match) && records.nextCursor) {
    records = await readPage(inspector.getByRole('button', { name: '加载更早步骤', exact: true }));
  }
  const item = records.items.find(match);
  expect(item, 'The selected task must contain the requested tool call').toBeDefined();
  await inspector.locator(`[data-span-id="item:${item.id}"]`).click();
  const record = inspector.getByRole('region', { name: '步骤详情', exact: true });
  await expect(record.getByText(item.name, { exact: true })).toBeVisible();
  await record.getByRole('button', { name: '查看完整参数与返回', exact: true }).click();
  return { inspector, detail: record.locator('[data-slot="execution-raw-detail"]') };
}

export async function assertToolDetailLoaded(detail, timeout = 30000) {
  await expect(detail.getByRole('heading', { name: '参数', exact: true })).toBeVisible({ timeout });
  await expect(detail.getByRole('heading', { name: /^(结果|错误)$/ })).toBeVisible({ timeout });
  await expect(detail.locator('pre')).toHaveCount(2, { timeout });
  await expect(detail.locator('pre').nth(1)).not.toBeEmpty({ timeout });
}

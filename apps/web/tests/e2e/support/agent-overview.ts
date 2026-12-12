import { expect, type Page } from '@playwright/test';

export async function openOutputsViaOverview(page: Page) {
  const rail = page.getByRole('complementary', { name: '概览' });
  const trigger = page.getByRole('button', { name: /^概览/ });
  await expect(rail.or(trigger)).toBeVisible();
  if (!(await rail.isVisible())) await trigger.click();
  const overview = rail.or(page.getByRole('dialog', { name: '概览' }));
  await overview.getByRole('button', { name: /产物与文件/ }).click();
  await expect(overview).toBeHidden();
}

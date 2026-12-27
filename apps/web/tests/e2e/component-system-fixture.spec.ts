import { expect, test } from '@playwright/test';

test.skip(process.env.E2E_LAYOUT_FIXTURE !== 'true', 'Requires isolated Vite fixture');

for (const width of [320, 375, 768, 1024, 1440, 1920]) {
  test(`shared controls retain keyboard, search and nested focus at ${width}px`, async ({ page }) => {
    await page.setViewportSize({ width, height: 900 });
    await page.emulateMedia({ reducedMotion: 'reduce', colorScheme: 'dark' });
    await page.goto('/tests/e2e/fixtures/component-system.html');
    await page.evaluate(() => {
      document.documentElement.dataset.theme = 'dark';
    });
    await expect(page.getByRole('textbox', { name: '标题' })).toHaveAccessibleDescription('保存后可以修改 请填写标题');
    const select = page.getByRole('combobox', { name: '类型', exact: true });
    await select.dispatchEvent('keydown', { key: 'Enter', isComposing: true });
    await expect(select).toHaveAttribute('aria-expanded', 'false');
    await select.press('ArrowDown');
    await page
      .getByRole('option', { name: '全部', exact: true })
      .dispatchEvent('keydown', { key: 'Enter', isComposing: true });
    await expect(page.getByRole('listbox')).toBeVisible();
    await page.getByRole('option', { name: '全部', exact: true }).press('End');
    await expect(page.getByRole('option', { name: '摘录', exact: true })).toBeFocused();
    await page.keyboard.press('Enter');
    await expect(select).toHaveText('摘录');
    await expect(select).toBeFocused();
    await page.getByRole('combobox', { name: '模型', exact: true }).click();
    await page.getByRole('combobox', { name: '模型', exact: true }).fill('模型 49');
    await page.keyboard.press('Enter');
    await expect(page.getByRole('combobox', { name: '模型', exact: true })).toHaveValue('模型 49');
    await page.getByRole('combobox', { name: '目标页面', exact: true }).click();
    await page.getByRole('combobox', { name: '目标页面', exact: true }).fill('工作 /');
    await page.getByRole('option', { name: '工作 / 资料' }).click();
    const checkbox = page.getByRole('checkbox', { name: '选择本页' });
    await expect(checkbox).toHaveAttribute('aria-checked', 'mixed');
    await checkbox.press('Space');
    await expect(checkbox).toBeChecked();
    const toggle = page.getByRole('switch', { name: '即时开关' });
    await toggle.press('Space');
    await expect(toggle).toBeChecked();
    const launcher = page.getByRole('button', { name: '打开整理弹窗' });
    await launcher.focus();
    await launcher.press('Enter');
    const nested = page.getByRole('combobox', { name: '弹窗类型' });
    await nested.click();
    await page.keyboard.press('Escape');
    await expect(page.getByRole('dialog', { name: '整理弹窗' })).toBeVisible();
    await expect(nested).toBeFocused();
    await page.getByRole('button', { name: '完成整理' }).click();
    await expect(launcher).toBeFocused();
    await page.getByRole('button', { name: '操作说明' }).focus();
    await expect(page.getByRole('tooltip')).toHaveText('完整操作说明');
    await page.keyboard.press('Escape');
    await expect(page.getByRole('tooltip')).toBeHidden();
    await page.getByRole('button', { name: '整理菜单' }).click();
    await expect(page.getByRole('menuitem', { name: '关联' })).toBeFocused();
    await page.getByRole('menuitem', { name: '关联' }).dispatchEvent('keydown', { key: 'Enter', isComposing: true });
    await expect(page.getByRole('menu', { name: '整理菜单' })).toBeVisible();
    await page.keyboard.press('End');
    await expect(page.getByRole('menuitem', { name: '归档' })).toBeFocused();
    await page.keyboard.press('Escape');
    await expect(page.getByRole('button', { name: '整理菜单' })).toBeFocused();
    await expect(page.getByRole('alert')).toContainText('持久错误');
    await page.evaluate(() => {
      document.documentElement.style.fontSize = '200%';
    });
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  });
}

test('radio navigation skips disabled choices and tag suggestions only commit explicit choices', async ({ page }) => {
  await page.goto('/tests/e2e/fixtures/component-system.html');
  const first = page.getByRole('radio', { name: '列表' });
  const last = page.getByRole('radio', { name: '网格' });
  await first.press('ArrowRight');
  await expect(last).toBeFocused();
  await expect(last).toBeChecked();
  await last.press('Home');
  await expect(first).toBeChecked();
  await first.dispatchEvent('keydown', { key: 'ArrowRight', isComposing: true });
  await expect(first).toBeFocused();
  const field = page.getByRole('combobox', { name: '添加标签' });
  const result = page.getByLabel('已添加');
  await field.fill('灵感');
  await field.dispatchEvent('compositionstart');
  await field.press('Enter');
  await expect(result).toBeEmpty();
  await field.dispatchEvent('compositionend');
  await field.press('ArrowUp');
  await expect(page.getByRole('option', { name: '灵感收集' })).toHaveAttribute('aria-selected', 'true');
  await field.press('Escape');
  await expect(field).toBeFocused();
  await expect(field).toHaveValue('灵感');
  await field.press('Enter');
  await expect(result).toHaveText('灵感');
  await field.fill('灵感');
  await field.press('ArrowDown');
  await field.press('Enter');
  await expect(result).toHaveText('灵感记录');
});

test.describe('touch hit areas', () => {
  test.use({ hasTouch: true, isMobile: true, viewport: { width: 375, height: 812 } });
  test('keeps tags inside a narrow viewport and separate segment touch targets', async ({ page }) => {
    await page.goto('/tests/e2e/fixtures/component-system.html');
    const picker = page.getByRole('combobox', { name: '目标页面', exact: true });
    await picker.tap();
    await page.getByRole('option', { name: '工作 / 资料' }).tap();
    await expect(picker).toHaveValue('工作 / 资料');
    const last = page.getByRole('radio', { name: '网格' });
    await last.tap();
    await expect(last).toBeChecked();
    expect((await last.boundingBox())!.height).toBeGreaterThanOrEqual(44);
    const field = page.getByRole('combobox', { name: '添加标签' });
    await field.tap();
    const choice = page.getByRole('option', { name: '灵感记录' });
    await expect(choice).toBeInViewport({ ratio: 1 });
    await choice.tap();
    await expect(page.getByLabel('已添加')).toHaveText('灵感记录');
  });
  test('keeps native checkbox and switch targets at least 44px', async ({ page }) => {
    await page.goto('/tests/e2e/fixtures/component-system.html');
    for (const control of [
      page.getByRole('checkbox', { name: '选择本页' }),
      page.getByRole('switch', { name: '即时开关' }),
    ]) {
      const bounds = (await control.boundingBox())!;
      expect(bounds.width).toBeGreaterThanOrEqual(44);
      expect(bounds.height).toBeGreaterThanOrEqual(44);
    }
    await expect(page.locator('[data-slot="checkbox-box"]')).toHaveCSS('width', '16px');
    await expect(page.locator('[data-slot="switch-track"]')).toHaveCSS('height', '22px');
    const checkbox = page.getByRole('checkbox', { name: '选择本页' });
    await checkbox.tap({ position: { x: 5, y: 5 } });
    await expect(checkbox).toBeChecked();
  });
});

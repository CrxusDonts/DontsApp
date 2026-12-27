import { expect, test } from '@playwright/test';

const shots = process.env.REDESIGN_SHOTS_DIR ?? 'test-results/redesign';

for (const theme of ['light', 'dark'] as const) {
  test(`design system gallery renders in ${theme}`, async ({ page }) => {
    await page.setViewportSize({ width: 1280, height: 900 });
    await page.goto(`/dev/design-system?theme=${theme}`);
    await expect(page.getByRole('heading', { name: '设计系统' })).toBeVisible();
    await expect(page.locator('html')).toHaveAttribute('data-theme', theme);
    const primary = page.getByRole('button', { name: '主要按钮' }).first();
    await expect(primary).toHaveCSS('background-color', 'rgb(9, 103, 232)');
    await expect(primary).toHaveCSS('color', 'rgb(255, 255, 255)');
    await expect(primary).toHaveCSS('border-radius', '10px');
    await expect(page.locator('[data-slot="atmosphere-backdrop"]')).toHaveCSS('background-image', 'none');
    const textarea = page.getByRole('textbox', { name: '多行输入' });
    await expect(textarea).toHaveCSS('border-radius', '12px');
    await textarea.focus();
    await expect(textarea).toHaveCSS('border-color', theme === 'light' ? 'rgb(17, 111, 248)' : 'rgb(47, 128, 255)');
    await textarea.fill('记录一条架构灵感 #折叠屏');
    await expect(textarea).toHaveCSS('border-radius', '12px');
    await expect(page.getByRole('textbox', { name: '普通输入' })).toHaveCSS('border-radius', '10px');
    const themeControl = page.getByRole('radiogroup', { name: '主题' });
    await expect(themeControl).toHaveCSS('border-radius', '12px');
    await expect(themeControl.locator('[data-slot="selection-indicator"]')).toHaveCSS('border-radius', '9px');
    await textarea.blur();
    await page.screenshot({ path: `${shots}/design-system-${theme}.png`, fullPage: true });
  });
}

test('menus open with the keyboard and stay inside the viewport', async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 812 });
  await page.goto('/dev/design-system');
  const trigger = page.getByRole('button', { name: '打开菜单' });
  await trigger.focus();
  await page.keyboard.press('Enter');
  const menu = page.getByRole('menu');
  await expect(menu).toBeVisible();
  const box = (await menu.boundingBox())!;
  expect(box.x).toBeGreaterThanOrEqual(0);
  expect(box.x + box.width).toBeLessThanOrEqual(375);
  await page.keyboard.press('Escape');
  await expect(trigger).toBeFocused();
  await page.screenshot({ path: `${shots}/design-system-mobile.png`, fullPage: true });
});

test('reduced motion disables overlay animation', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.goto('/dev/design-system');
  await page.getByRole('button', { name: '打开菜单' }).click();
  const animation = await page.getByRole('menu').evaluate(node => getComputedStyle(node).animationName);
  expect(animation).toBe('none');
});

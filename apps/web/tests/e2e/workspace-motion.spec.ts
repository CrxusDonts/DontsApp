import { expect, test } from '@playwright/test';
import { openDetails } from './support/shell';

test.skip(process.env.E2E_LAYOUT_FIXTURE !== 'true', 'Requires in-memory Vite fixtures.');
for (const reducedMotion of ['no-preference', 'reduce'] as const) {
  test(`tree insert/delete and reveal preserve focus with ${reducedMotion}`, async ({ page }, info) => {
    await page.emulateMedia({ reducedMotion });
    await page.goto('/tests/e2e/fixtures/workspace-motion.html');
    await expect(page.locator('[data-page-id]')).toHaveCount(90);

    const row0Before = (await page.locator('[data-page-id="page-0"]').boundingBox())!.y;
    await page.evaluate(() => {
      const samples: number[] = [];
      Object.assign(window, { __treeRowYSamples: samples });
      const row = document.querySelector('[data-page-id="page-0"]')!;
      const start = performance.now();
      const sample = () => {
        samples.push(Math.round(row.getBoundingClientRect().y * 10) / 10);
        if (performance.now() - start < 450) requestAnimationFrame(sample);
      };
      requestAnimationFrame(sample);
    });
    await page.getByRole('button', { name: '新增', exact: true }).click();
    await expect(page.locator('[data-page-id]')).toHaveCount(91);
    await expect(page.getByRole('textbox')).toBeFocused();
    await expect
      .poll(() => page.locator('[data-page-id="page-0"]').evaluate(el => getComputedStyle(el).transform))
      .toBe('none');
    const row0After = (await page.locator('[data-page-id="page-0"]').boundingBox())!.y;
    expect(row0After).toBeGreaterThan(row0Before + 10);

    const ySamples = await page.evaluate(
      () => (window as unknown as { __treeRowYSamples: number[] }).__treeRowYSamples,
    );
    if (reducedMotion === 'reduce') {
      const postClick = ySamples.filter(y => y > row0Before + 1);
      expect(new Set(postClick).size).toBe(1);
    } else {
      expect(ySamples.some(y => y > row0Before + 1 && y < row0After - 1)).toBe(true);
    }

    await page.getByRole('button', { name: '删除', exact: true }).click();
    await expect(page.locator('[data-page-id]')).toHaveCount(90);
    await expect(page.getByRole('textbox')).toBeFocused();

    await page.getByRole('button', { name: '定位', exact: true }).click();
    await expect(page.locator('[data-page-id="page-89"]')).toBeInViewport();
    await expect(page.getByRole('textbox')).toBeFocused();
    await page.screenshot({ path: info.outputPath('tree-reveal.png') });
  });

  for (const width of [1600, 1100, 390]) {
    test(`details close/reopen releases layout and focus at ${width}px with ${reducedMotion}`, async ({
      page,
    }, info) => {
      await page.emulateMedia({ reducedMotion });
      await page.setViewportSize({ width, height: 900 });
      await page.goto('/tests/e2e/fixtures/page-creation.html?outline');
      const trigger = await openDetails(page);
      const panel = page.getByRole('complementary', { name: '页面详情', exact: true });
      const close =
        width < 1180
          ? page
              .getByRole('dialog', { name: '页面详情', exact: true })
              .getByRole('button', { name: '关闭页面详情面板', exact: true })
          : panel.getByRole('button', { name: '关闭页面详情面板' });
      await expect(close).toBeVisible();
      if (width < 1180)
        expect(await panel.evaluate(el => el.closest('[role="dialog"]')!.contains(document.activeElement))).toBe(true);
      await close.click();
      await expect(panel).not.toBeVisible();
      if (width < 1180) await expect(trigger).toBeFocused();
      expect(await page.locator('.workspace-main').evaluate(el => Boolean(el.closest('[inert]')))).toBe(false);
      expect(await page.evaluate(() => document.body.style.overflow)).not.toBe('hidden');
      await openDetails(page);
      await expect(close).toBeVisible();
      await expect(panel).not.toHaveAttribute('inert');
      await page.screenshot({ path: info.outputPath('details-open.png') });
      if (width < 1180) {
        await page.keyboard.press('Escape');
        await expect(trigger).toBeFocused();
      }
    });
  }
}

test('changing reduced motion cancels the current tree and details animations', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  await page.goto('/tests/e2e/fixtures/workspace-motion.html');
  await expect(page.locator('[data-page-id]')).toHaveCount(90);
  await page.getByRole('button', { name: '新增', exact: true }).evaluate(el => (el as HTMLButtonElement).click());
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await expect(page.locator('[data-page-id]')).toHaveCount(91);
  await expect(page.locator('[data-page-id="page-0"]')).toHaveCSS('transform', 'none');
  await expect(page.getByRole('textbox')).toBeFocused();
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  await page.setViewportSize({ width: 1100, height: 900 });

  await page.goto('/tests/e2e/fixtures/page-creation.html?outline');
  const open = page.getByRole('button', { name: '展开页面详情', exact: true });
  await open.click();
  const close = page
    .getByRole('dialog', { name: '页面详情', exact: true })
    .getByRole('button', { name: '关闭页面详情面板', exact: true });
  await expect(page.getByRole('dialog', { name: '页面详情', exact: true })).toContainText('页面详情');
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await expect(page.locator('[data-slot="sheet-content"]')).toHaveCSS('transform', 'none');
  await expect(page.locator('.context-panel')).toHaveCSS('transform', 'none');
  await expect(page.getByRole('dialog', { name: '页面详情', exact: true })).toContainText('页面详情');
  await expect(page.locator('nav[aria-label="页面引用关系"]')).toBeVisible();
  await expect(page.locator('.context-panel [data-slot="tabs-content"][data-state="active"]')).toBeVisible();
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  const replay = await page
    .locator(
      '.context-panel, [data-slot="sheet-content"], [data-slot="sheet-overlay"], [data-slot="tabs-content"], nav[aria-label="页面引用关系"]',
    )
    .evaluateAll(async elements => {
      await new Promise(requestAnimationFrame);
      await new Promise(requestAnimationFrame);
      return elements
        .map(el => (el.matches('nav') ? el.parentElement! : el))
        .filter(el => el.getAnimations().length)
        .map(el => el.getAttribute('data-slot') ?? el.className);
    });
  expect(replay).toEqual([]);
  await close.evaluate(el => (el as HTMLButtonElement).click());
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await expect(page.getByRole('complementary', { name: '页面详情', exact: true })).not.toBeVisible();
  await expect(open).toBeFocused();
  expect(await page.locator('.workspace-main').evaluate(el => (el as HTMLElement).inert)).toBe(false);
});

for (const reducedMotion of ['no-preference', 'reduce'] as const) {
  test(`cached document navigation moves the live canvas with ${reducedMotion}`, async ({ page }) => {
    await page.emulateMedia({ reducedMotion });
    await page.goto('/tests/e2e/fixtures/page-creation.html?breadcrumbs');
    const title = page.getByRole('textbox', { name: '页面标题', includeHidden: true });
    await expect(title).toHaveValue('原页面');
    await expect(title).toBeEditable();
    const sidebar = page.getByRole('region', { name: '页面', exact: true });
    await sidebar.getByRole('button', { name: '上级页面 3', exact: true }).click();
    await expect(title).toHaveValue('上级页面 3');
    await expect(title).toBeEditable();
    await sidebar.evaluate(el => {
      el.dataset.mountMarker = 'original';
    });
    const frames = await sidebar.getByRole('button', { name: '原页面', exact: true }).evaluate(async trigger => {
      const main = document.querySelector('.workspace-main main')!;
      const arrival = main.querySelector<HTMLElement>('[data-slot="content-arrival"]') ?? main;
      const samples: { opacity: number; mainTransform: string; arrivalTransform: string }[] = [];
      (trigger as HTMLElement).click();
      const start = performance.now();
      do {
        await new Promise(requestAnimationFrame);
        if (main.querySelector('[data-document-id="fixture-parent"]')) {
          samples.push({
            opacity: Number(getComputedStyle(arrival).opacity),
            mainTransform: getComputedStyle(main).transform,
            arrivalTransform: getComputedStyle(arrival).transform,
          });
        }
      } while (performance.now() - start < 320);
      return samples;
    });
    await expect(title).toHaveValue('原页面');
    await expect(sidebar).toHaveAttribute('data-mount-marker', 'original');
    expect(frames.at(-1)?.opacity).toBe(1);
    expect(frames.every(f => f.mainTransform === 'none' && f.arrivalTransform === 'none')).toBe(true);
    expect(frames.some(f => f.opacity > 0 && f.opacity < 1)).toBe(reducedMotion === 'no-preference');

    const editor = page.getByRole('textbox', { name: '正文编辑器' });
    await expect(editor).toBeEditable();
    await editor.click();
    await page.keyboard.insertText('保持选区');
    await editor.press('Shift+ArrowLeft');
    const selection = await page.evaluate(() => getSelection()?.toString());
    expect(selection).toBe('区');
    await editor.evaluate(el => {
      el.dataset.mountMarker = 'original';
    });
    await editor.press('Control+Shift+i');
    await expect(page.getByRole('complementary', { name: '页面详情' })).toBeVisible();
    await expect(editor).toHaveAttribute('data-mount-marker', 'original');
    await expect(editor).toBeFocused();
    expect(await page.evaluate(() => getSelection()?.toString())).toBe(selection);
  });
}

test('folding the desktop sidebar carries its contents out with the edge', async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/tests/e2e/fixtures/page-creation.html?sidebar');
  const collapse = page.getByRole('button', { name: '折叠侧栏', exact: true });
  const frames = await collapse.evaluate(async trigger => {
    const rail = trigger.closest('[data-shell-layout-transition]')!;
    const label = trigger.getBoundingClientRect().x;
    const samples: { offset: number; opacity: number; inert: boolean }[] = [];
    (trigger as HTMLElement).click();
    const start = performance.now();
    do {
      await new Promise(requestAnimationFrame);
      samples.push({
        offset: trigger.getBoundingClientRect().x - label,
        opacity: Number(getComputedStyle(rail).opacity),
        inert: (rail as HTMLElement).inert,
      });
    } while (performance.now() - start < 400);
    return samples;
  });
  expect(frames.some(({ offset, opacity, inert }) => offset < -2 && offset > -260 && opacity < 1 && inert)).toBe(true);
  await page.getByRole('button', { name: '展开侧栏', exact: true }).click();
  await expect(collapse).toBeInViewport();
});

test('settings replaces the section immediately and animates its content below the navigation', async ({ page }) => {
  await page.goto('/tests/e2e/fixtures/page-creation.html?home');
  await page.getByRole('link', { name: '全部文档', exact: true }).click();
  await expect(page.getByRole('heading', { name: '全部文档', exact: true }).first()).toBeVisible();
  await page.getByRole('link', { name: '设置', exact: true }).click();
  await expect(page.getByRole('heading', { name: '通用', exact: true })).toBeVisible();
  await expect(page.locator('[data-content-arrival]')).toHaveCount(0);
  const frames = await page.getByRole('button', { name: '快捷键', exact: true }).evaluate(async trigger => {
    const samples: number[] = [];
    (trigger as HTMLElement).click();
    const start = performance.now();
    do {
      await new Promise(requestAnimationFrame);
      const arrival = document.querySelector('[data-settings-section="快捷键"] [data-slot="content-arrival"]');
      if (arrival && document.querySelector('[data-settings-section="快捷键"] h1')) {
        samples.push(Number(getComputedStyle(arrival).opacity));
      }
    } while (performance.now() - start < 320);
    return samples;
  });
  await expect(page.getByRole('heading', { name: '快捷键', exact: true })).toBeVisible();
  await expect(page.getByRole('heading', { name: '通用', exact: true })).toHaveCount(0);
  expect(frames.some(value => value > 0 && value < 1)).toBe(true);
  expect(frames.at(-1)).toBe(1);
});

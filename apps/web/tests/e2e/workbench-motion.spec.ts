import { expect, type Locator, test } from '@playwright/test';

test.skip(process.env.E2E_LAYOUT_FIXTURE !== 'true', 'Requires isolated Vite fixtures.');

const fixture = '/tests/e2e/fixtures/workbench-motion.html';
const card = (index: number) => '[data-capture-card="note-' + index + '"] [data-capture-open]';

test.beforeEach(async ({ page }) => {
  await page.route('**/api/**', route =>
    route.fulfill({ json: { code: 'success', desc: '成功', data: { id: 'demo', email: 'demo@example.test' } } }),
  );
});

async function sampleSurfaceTransform(surface: Locator, durationMs = 450) {
  return surface.evaluate(async (el, ms) => {
    const samples: Array<{ x: number; y: number; scale: number; opacity: number }> = [];
    const start = performance.now();
    do {
      if (!el.isConnected) break;
      const style = getComputedStyle(el);
      const matrix = new DOMMatrix(style.transform);
      samples.push({
        x: matrix.m41,
        y: matrix.m42,
        scale: Math.hypot(matrix.a, matrix.b),
        opacity: Number(style.opacity),
      });
      await new Promise(requestAnimationFrame);
    } while (performance.now() - start < ms);
    return samples;
  }, durationMs);
}

async function settlePanel(panel: Locator) {
  await expect
    .poll(async () =>
      panel.evaluate(el => {
        const style = getComputedStyle(el);
        if (style.visibility === 'hidden') return 0;
        return Math.abs(new DOMMatrix(style.transform).m41);
      }),
    )
    .toBeLessThan(1);
}

test('open from a card, flip in place and return to the current card', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 850 });
  await page.goto(fixture);
  const trigger = page.locator(card(2));
  await trigger.focus();
  await page.keyboard.press('Enter');

  const reader = page.locator('[data-slot="dialog-content"]');
  const surface = reader.locator('[data-slot="dialog-surface"]');
  await expect(reader).toBeVisible();
  const enterSamples = await sampleSurfaceTransform(surface);
  expect(enterSamples.some(s => Math.hypot(s.x, s.y) > 10 || s.scale < 0.99)).toBe(true);
  await expect(surface).toHaveCSS('transform', 'none');
  await expect(reader.locator('[data-capture-reader]')).toBeVisible();

  await surface.evaluate(el => {
    el.dataset.surfaceInstance = 'initial';
  });
  await page.keyboard.press('j');
  await expect(reader).toHaveAccessibleName(/笔记 3/);
  await expect(surface).toHaveAttribute('data-surface-instance', 'initial');
  await expect(surface).toHaveCSS('transform', 'none');

  await page.keyboard.press('Escape');
  await expect(reader).toHaveAttribute('inert', '');
  const exitSamples = await sampleSurfaceTransform(surface);
  expect(exitSamples.some(s => Math.hypot(s.x, s.y) > 5 || s.scale < 0.99)).toBe(true);
  await expect(reader).toHaveCount(0);
  await expect(page.locator(card(3))).toBeFocused();
});

test('an interrupted card returns from the current position and reduced motion releases focus', async ({ page }) => {
  await page.setViewportSize({ width: 880, height: 850 });
  await page.goto(fixture);
  await expect(page.getByRole('textbox', { name: '快速收集', exact: true })).toBeEnabled();
  const trigger = page.locator(card(2));
  await trigger.click();

  const reader = page.locator('[data-slot="dialog-content"]');
  const surface = reader.locator('[data-slot="dialog-surface"]');
  const distance = await surface.evaluate(async el => {
    const start = performance.now();
    let d = 0;
    while (performance.now() - start < 200) {
      const m = new DOMMatrix(getComputedStyle(el).transform);
      d = Math.hypot(m.m41, m.m42);
      if (d > 5) break;
      await new Promise(requestAnimationFrame);
    }
    return d;
  });
  expect(distance).toBeGreaterThan(5);

  await page.keyboard.press('Escape');
  await expect(reader).toHaveAttribute('data-state', 'closed');
  await expect(reader).toHaveAttribute('inert', '');
  const exitStart = await surface.evaluate(el => {
    const m = new DOMMatrix(getComputedStyle(el).transform);
    return Math.hypot(m.m41, m.m42);
  });
  expect(exitStart).toBeGreaterThan(5);

  await page.emulateMedia({ reducedMotion: 'reduce' });
  await expect(reader).toHaveCount(0);
  await expect(trigger).toBeFocused();

  await page.keyboard.press('Enter');
  await expect(surface).toHaveCSS('transform', 'none');
  await expect(surface).toHaveCSS('opacity', '1');
  expect(await surface.evaluate(el => el.getAnimations().length)).toBe(0);

  await page.emulateMedia({ reducedMotion: 'no-preference' });
  expect(await surface.evaluate(el => el.getAnimations().length)).toBe(0);
  await page.keyboard.press('Escape');
  await expect(reader).toHaveCount(0);
  await expect(trigger).toBeFocused();
});

test('a desktop split reserves its final width and retains keyboard focus across column changes', async ({ page }) => {
  await page.setViewportSize({ width: 1040, height: 850 });
  await page.goto(fixture);
  const wall = page.locator('[data-capture-layout="masonry"]');
  const trigger = page.locator(card(2));
  await expect(wall).toHaveAttribute('data-masonry-columns', '3');
  await wall.evaluate(el => {
    const changes = [el.getAttribute('data-masonry-columns')];
    new MutationObserver(() => {
      changes.push(el.getAttribute('data-masonry-columns'));
      el.setAttribute('data-observed', changes.join(','));
    }).observe(el, { attributeFilter: ['data-masonry-columns'] });
  });

  await trigger.focus();
  await page.keyboard.press('Enter');
  const panel = page.locator('[data-slot="inline-side-panel-surface"]');
  await expect(wall).toHaveAttribute('data-masonry-columns', '1');
  await expect(wall.locator('[data-capture-card="note-2"]')).toHaveCount(1);
  await settlePanel(panel);
  await expect(trigger).toBeFocused();

  await page.keyboard.press('Escape');
  await expect(wall).toHaveAttribute('data-masonry-columns', '3');
  await expect(page.locator('[data-shell-layout-transition]')).toHaveAttribute('inert', '');
  await expect(panel.locator('[aria-label="关闭"]')).toHaveCount(1);
  await settlePanel(panel);
  await expect(panel.locator('[aria-label="关闭"]')).toHaveCount(0);
  await expect(wall.locator('[data-capture-card="note-2"]')).toHaveCount(1);
  await expect(wall).toHaveAttribute('data-observed', '3,1,3');
  await expect(trigger).toBeFocused();

  await page.keyboard.press('Enter');
  await expect(wall).toHaveAttribute('data-masonry-columns', '1');
  await expect(wall.locator('[data-capture-card="note-2"]')).toHaveCount(1);
  await settlePanel(panel);
  await page.keyboard.press('j');
  await expect(page.locator('[data-capture-card="note-3"]')).toHaveAttribute('data-active', 'true');
  await panel.getByRole('button', { name: '关闭', exact: true }).click();
  await expect(wall.locator('[data-capture-card="note-3"]')).toHaveCount(1);
  await expect(page.locator(card(3))).toBeFocused();
});

test('the full image travels with the viewer and returns focus to its own control', async ({ page }) => {
  await page.goto('/tests/e2e/fixtures/rich-media.html');
  await page.getByRole('button', { name: '选中图片：示例图片', exact: true }).click();
  const open = page.getByRole('button', { name: '查看原图', exact: true });
  await open.click();

  const viewer = page.locator('.image-viewer');
  const image = viewer.locator('[data-shared-media]');
  await expect(image).toHaveCount(1);
  const enterSamples = await sampleSurfaceTransform(viewer);
  expect(enterSamples.some(s => Math.hypot(s.x, s.y) > 5 || s.scale < 0.99)).toBe(true);
  await expect(viewer).toHaveCSS('transform', 'none');

  await page.keyboard.press('Escape');
  const exitSamples = await sampleSurfaceTransform(viewer);
  expect(exitSamples.some(s => Math.hypot(s.x, s.y) > 5 || s.scale < 0.99)).toBe(true);
  await expect(viewer).toHaveCount(0);
  await expect(open).toBeFocused();

  await open.click();
  await expect(viewer).toHaveCSS('transform', 'none');
  await page.keyboard.press('=');
  await expect(image).toHaveCount(0);
  await page.keyboard.press('Escape');
  const zoomedExitSamples = await sampleSurfaceTransform(viewer);
  // After zooming clears the shared origin, DialogContent runs its small vertical fade instead of flying back to the thumbnail.
  expect(zoomedExitSamples.every(s => Math.abs(s.x) < 1 && Math.abs(s.y) <= 5)).toBe(true);
  await expect(viewer).toHaveCount(0);
  await expect(open).toBeFocused();
});

for (const [name, slot] of [
  ['助手工作区', 'sheet-content'],
  ['重命名对话', 'dialog-content'],
] as const) {
  test(name + ' uses one interruptible surface entrance', async ({ page }) => {
    await page.goto(fixture);
    const trigger = page.getByRole('button', { name, exact: true });
    await trigger.focus();
    await page.keyboard.press('Enter');
    const outer = page.locator('[data-slot="' + slot + '"]');
    const surface = slot === 'sheet-content' ? outer : outer.locator('[data-slot="dialog-surface"]');

    const start = await surface.evaluate(async (el, isSheet) => {
      const deadline = performance.now() + 200;
      let sample = { x: 0, opacity: 1 };
      while (performance.now() < deadline) {
        const style = getComputedStyle(el);
        sample = { x: new DOMMatrix(style.transform).m41, opacity: Number(style.opacity) };
        if (isSheet ? sample.x > 10 && sample.x < 360 : sample.opacity < 0.98) break;
        await new Promise(requestAnimationFrame);
      }
      return sample;
    }, slot === 'sheet-content');

    if (slot === 'sheet-content') expect(start.x).toBeGreaterThan(10);
    else expect(start.opacity).toBeLessThan(1);

    await page.keyboard.press('Escape');
    const exitSamples = await sampleSurfaceTransform(surface, 200);
    expect(exitSamples.length).toBeGreaterThan(0);
    if (slot === 'sheet-content') {
      expect(Math.min(...exitSamples.map(s => s.x))).toBeGreaterThan(20);
      expect(exitSamples.at(-1)!.x).toBeGreaterThan(exitSamples[0]!.x);
    } else {
      expect(exitSamples.at(-1)!.opacity).toBeLessThanOrEqual(start.opacity + 0.05);
    }
    await expect(outer).toHaveCount(0);
    await expect(trigger).toBeFocused();
  });
}

test('switching to reduced motion during entry settles the full reader geometry', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto(fixture);
  await page.locator(card(2)).click();
  const surface = page.locator('[data-slot=dialog-surface]');
  await expect(surface).toBeVisible();
  await expect(surface).not.toHaveCSS('clip-path', 'none');
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await expect(surface).toHaveCSS('transform', 'none');
  await expect(surface).toHaveCSS('clip-path', 'none');
  await expect
    .poll(async () => Object.values((await surface.boundingBox())!).map(Math.round))
    .toEqual([0, 0, 390, 844]);
});

test.describe('immediate capture responses', () => {
  test.use({ hasTouch: true, isMobile: true, viewport: { width: 390, height: 844 } });
  test('reopening another card while the old surface fades never submits the previous title', async ({ page }) => {
    await page.goto(fixture);
    const next = (await page.locator(card(3)).boundingBox())!;
    await page.locator(card(2)).tap();
    const surface = page.locator('[data-slot=dialog-surface]');
    await expect(surface).toHaveCSS('transform', 'none');
    await page.keyboard.press('Escape');
    await expect(page.locator('[data-slot=dialog-content]')).toHaveAttribute('inert', '');
    await page.touchscreen.tap(next.x + 40, next.y + next.height / 2);
    await expect(page.getByRole('textbox', { name: '卡片标题' })).toHaveValue('笔记 3');
    await expect(surface).toHaveCSS('transform', 'none');
    await expect(page.getByRole('button', { name: '返回', exact: true })).toBeFocused();
    await page.keyboard.press('Escape');
    await expect(surface).toHaveCount(0);
    expect(await page.locator('html').getAttribute('data-attempted-patch')).toBeNull();
  });
});

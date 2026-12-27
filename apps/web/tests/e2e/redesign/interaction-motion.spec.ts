import { expect, type Locator, test } from '@playwright/test';

async function sampleSheetX(sheet: Locator, durationMs = 450) {
  return sheet.evaluate(async (element, ms) => {
    const samples: number[] = [];
    const start = performance.now();
    do {
      if (!element.isConnected) break;
      samples.push(new DOMMatrix(getComputedStyle(element).transform).m41);
      await new Promise(requestAnimationFrame);
    } while (performance.now() - start < ms);
    return samples;
  }, durationMs);
}

test('tab underlines and segmented selections travel between options with a stable keyboard target', async ({
  page,
}) => {
  await page.goto('/dev/design-system');
  const tab = page.getByRole('tab', { name: '目录', exact: true });
  const active = page.getByRole('tab', { name: '引用', exact: true });
  const list = page.getByRole('tablist').filter({ has: tab });

  // Verify a second Tabs instance on the same page keeps its own isolated layoutId indicator.
  const otherTabs = page.getByRole('tablist').filter({ has: page.getByRole('tab', { name: '源码', exact: true }) });
  const otherIndicatorBefore = (await otherTabs.locator('[data-slot="selection-indicator"]').boundingBox())!.x;

  const tabStartX = (await list.locator('[data-slot="selection-indicator"]').boundingBox())!.x;
  const tabEndBox = (await active.boundingBox())!;

  await tab.focus();
  await list.evaluate(el => {
    const samples: number[] = [];
    Object.assign(window, { __tabIndicatorX: samples });
    const start = performance.now();
    const sample = () => {
      const mark = el.querySelector('[data-slot="selection-indicator"]');
      if (mark) samples.push(mark.getBoundingClientRect().x);
      if (performance.now() - start < 450) requestAnimationFrame(sample);
    };
    requestAnimationFrame(sample);
  });
  await page.keyboard.press('ArrowRight');
  await expect(active).toBeFocused();
  await expect
    .poll(async () => {
      const box = await list.locator('[data-slot="selection-indicator"]').boundingBox();
      return box ? Math.abs(box.x - tabEndBox.x) : 999;
    })
    .toBeLessThan(1.5);

  const tabSamples = await page.evaluate(() => (window as unknown as { __tabIndicatorX: number[] }).__tabIndicatorX);
  expect(tabSamples.some(x => x > tabStartX + 1 && x < tabEndBox.x - 1)).toBe(true);
  const otherIndicatorAfter = (await otherTabs.locator('[data-slot="selection-indicator"]').boundingBox())!.x;
  expect(otherIndicatorAfter).toBeCloseTo(otherIndicatorBefore, 0);

  const wide = page.getByRole('radio', { name: '宽', exact: true });
  const seg = page.locator('[data-slot="segmented"]').filter({ has: wide });
  const segStartX = (await seg.locator('[data-slot="selection-indicator"]').boundingBox())!.x;
  const segEndBox = (await wide.boundingBox())!;

  await seg.evaluate(el => {
    const samples: number[] = [];
    Object.assign(window, { __segIndicatorX: samples });
    const start = performance.now();
    const sample = () => {
      const mark = el.querySelector('[data-slot="selection-indicator"]');
      if (mark) samples.push(mark.getBoundingClientRect().x);
      if (performance.now() - start < 450) requestAnimationFrame(sample);
    };
    requestAnimationFrame(sample);
  });
  await wide.click();
  await expect
    .poll(async () => {
      const box = await seg.locator('[data-slot="selection-indicator"]').boundingBox();
      return box ? Math.abs(box.x - segEndBox.x) : 999;
    })
    .toBeLessThan(1.5);

  const segSamples = await page.evaluate(() => (window as unknown as { __segIndicatorX: number[] }).__segIndicatorX);
  expect(segSamples.some(x => x > segStartX + 1 && x < segEndBox.x - 1)).toBe(true);
});

test('right sheet enters and leaves through the same edge, returning focus to the opener', async ({ page }) => {
  await page.goto('/dev/design-system');
  const trigger = page.getByRole('button', { name: '打开侧边抽屉' });
  await trigger.click();
  const sheet = page.locator('[data-slot="sheet-content"]');
  const enterSamples = await sampleSheetX(sheet);
  expect(enterSamples[0]!).toBeGreaterThan(20);
  expect(enterSamples.some(x => x > 1 && x < enterSamples[0]!)).toBe(true);
  await expect
    .poll(async () => sheet.evaluate(el => Math.abs(new DOMMatrix(getComputedStyle(el).transform).m41)))
    .toBeLessThan(1);

  await page.keyboard.press('Escape');
  const exitSamples = await sampleSheetX(sheet);
  expect(exitSamples.some(x => x > 1)).toBe(true);
  await expect(sheet).toHaveCount(0);
  await expect(trigger).toBeFocused();
});

for (const [label, name] of [
  ['打开历史版本', '历史版本'],
  ['打开侧边抽屉', '页面详情'],
  ['打开底部 Sheet', '快速操作'],
] as const) {
  test(name + '在退出时重开会保留焦点，最终关闭时回到入口', async ({ page }) => {
    await page.goto('/dev/design-system');
    const trigger = page.getByRole('button', { name: label, exact: true, includeHidden: true });
    const dialog = page.getByRole('dialog', { name, exact: true });
    await trigger.click();
    await expect(dialog.locator(':focus')).toHaveCount(1);
    await page.keyboard.press('Escape');
    await trigger.click();
    await expect(dialog.locator(':focus')).toHaveCount(1);
    await page.keyboard.press('Tab');
    await expect(dialog.locator(':focus')).toHaveCount(1);
    await page.keyboard.press('Escape');
    await expect(dialog).toHaveCount(0);
    await expect(trigger).toBeFocused();
  });
}

test('Escape reverses a partly opened drawer without snapping it fully open', async ({ page }) => {
  await page.goto('/dev/design-system');
  const trigger = page.getByRole('button', { name: '打开侧边抽屉' });
  await trigger.click();
  const sheet = page.locator('[data-slot="sheet-content"]');
  const halfway = await sheet.evaluate(async el => {
    const start = performance.now();
    let x = new DOMMatrix(getComputedStyle(el).transform).m41;
    while (performance.now() - start < 160 && (x === 0 || x > 280)) {
      await new Promise(requestAnimationFrame);
      x = new DOMMatrix(getComputedStyle(el).transform).m41;
    }
    return x;
  });
  expect(halfway).toBeGreaterThan(10);
  await page.keyboard.press('Escape');
  const exitSamples = await sampleSheetX(sheet, 200);
  expect(exitSamples.length).toBeGreaterThan(0);
  // CDP Escape rounds during spring travel, so verify it reverses mid-flight without snapping to 0.
  expect(Math.min(...exitSamples)).toBeGreaterThan(20);
  expect(exitSamples.at(-1)!).toBeGreaterThan(exitSamples[0]!);
  await expect(sheet).toHaveCount(0);
  await expect(trigger).toBeFocused();
});

test('reduced motion settles the current sheet and tab immediately', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.goto('/dev/design-system');
  await page.getByRole('tab', { name: '引用', exact: true }).click();
  const panel = page.getByRole('tabpanel', { name: '引用' });
  await expect(panel).toBeVisible();
  expect(await panel.evaluate(element => element.getAnimations().length)).toBe(0);
  await page.getByRole('button', { name: '打开侧边抽屉' }).click();
  const sheet = page.getByRole('dialog', { name: '页面详情' });
  await expect(sheet).toHaveCSS('transform', 'none');
  expect(await sheet.evaluate(element => element.getAnimations().length)).toBe(0);
  await page.keyboard.press('Escape');
  await expect(sheet).toHaveCount(0);
});

test('execution settings unfold and fold in place, with closed fields immediately inert', async ({ page }) => {
  test.skip(process.env.E2E_LAYOUT_FIXTURE !== 'true', 'Requires the in-memory settings fixture.');
  await page.goto('/tests/e2e/fixtures/execution-settings.html');
  const body = page.locator('[data-slot="disclosure-body"]');
  await page.evaluate(() => {
    const samples: number[] = [];
    Object.assign(window, { __disclosureOpenHeights: samples });
    const target = document.querySelector('[data-slot="disclosure-body"]')!;
    const start = performance.now();
    const sample = () => {
      samples.push(target.getBoundingClientRect().height);
      if (performance.now() - start < 500) requestAnimationFrame(sample);
    };
    requestAnimationFrame(sample);
  });
  await page.getByRole('button', { name: '展开执行限制' }).click();
  await expect(body).toHaveAttribute('data-state', 'open');
  await expect.poll(() => body.evaluate(el => el.getBoundingClientRect().height)).toBeGreaterThan(100);
  const fullHeight = await body.evaluate(el => el.getBoundingClientRect().height);
  const openHeights = await page.evaluate(
    () => (window as unknown as { __disclosureOpenHeights: number[] }).__disclosureOpenHeights,
  );
  expect(openHeights.some(h => h > 1 && h < fullHeight - 1)).toBe(true);

  await page.evaluate(() => {
    const samples: number[] = [];
    Object.assign(window, { __disclosureCloseHeights: samples });
    const target = document.querySelector('[data-slot="disclosure-body"]')!;
    const start = performance.now();
    const sample = () => {
      samples.push(target.getBoundingClientRect().height);
      if (performance.now() - start < 500) requestAnimationFrame(sample);
    };
    requestAnimationFrame(sample);
  });
  await page.getByRole('button', { name: '收起执行限制' }).click();
  await expect(body).toHaveAttribute('inert', '');
  await expect(body).toBeHidden();
  const closeHeights = await page.evaluate(
    () => (window as unknown as { __disclosureCloseHeights: number[] }).__disclosureCloseHeights,
  );
  expect(closeHeights.some(h => h > 1 && h < fullHeight - 1)).toBe(true);
});

test('closing an expanding disclosure starts from the visible height', async ({ page }) => {
  test.skip(process.env.E2E_LAYOUT_FIXTURE !== 'true', 'Requires the in-memory settings fixture.');
  await page.goto('/tests/e2e/fixtures/execution-settings.html');
  const body = page.locator('[data-slot="disclosure-body"]');
  await page.getByRole('button', { name: '展开执行限制' }).evaluate(el => (el as HTMLButtonElement).click());
  const interrupted = await body.evaluate(async el => {
    const start = performance.now();
    let h = el.getBoundingClientRect().height;
    while (performance.now() - start < 200 && h < 40) {
      await new Promise(requestAnimationFrame);
      h = el.getBoundingClientRect().height;
    }
    return h;
  });
  expect(interrupted).toBeGreaterThan(0);
  expect(interrupted).toBeLessThan(260);
  const closeSamples = await page.evaluate(async () => {
    const target = document.querySelector('[data-slot="disclosure-body"]')!;
    const samples: number[] = [];
    document.querySelector<HTMLButtonElement>('button[aria-expanded="true"]')!.click();
    const start = performance.now();
    do {
      samples.push(target.getBoundingClientRect().height);
      await new Promise(requestAnimationFrame);
    } while (performance.now() - start < 450 && !target.hasAttribute('hidden'));
    return samples;
  });
  expect(closeSamples[0]!).toBeLessThanOrEqual(interrupted + 40);
  expect(closeSamples[0]!).toBeLessThan(260);
  await expect(body).toBeHidden();
});

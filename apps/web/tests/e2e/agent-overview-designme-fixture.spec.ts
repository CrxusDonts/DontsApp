import { join } from 'node:path';
import { expect, type Page, test } from '@playwright/test';

test.skip(process.env.E2E_LAYOUT_FIXTURE !== 'true', 'Requires isolated Vite fixture');

const evidenceDir = process.env.DONTS_TEST_EVIDENCE;

async function waitForSettledAnimations(page: Page) {
  await page.evaluate(async () => {
    await new Promise<void>(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve())));
    const finite = document
      .getAnimations()
      .filter(anim => anim.effect && anim.effect.getTiming().iterations !== Number.POSITIVE_INFINITY);
    await Promise.allSettled(finite.map(anim => anim.finished));
    await new Promise<void>(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve())));
  });
}

test('Dark 1280px: AgentOverviewHub popover + collapsed 5-item CheckpointGroup + DesignMe Subagent cards with zero overflow', async ({
  page,
}, testInfo) => {
  await page.setViewportSize({ width: 1280, height: 900 });
  await page.goto('/tests/e2e/fixtures/agent-overview-designme.html?theme=dark&mode=desktop');

  await expect(page.getByText('已自动编辑 2 篇文章 · 共 5 处修订')).toBeVisible();
  await expect(page.locator('[data-slot="text-shimmer"]')).toBeVisible();

  await page.getByRole('button', { name: /概览/ }).click();
  const dialog = page.getByRole('dialog', { name: '概览' });
  await expect(dialog).toBeVisible();
  await expect(dialog.getByText('审阅与变更')).toBeVisible();
  await expect(dialog.getByText('子智能体')).toBeVisible();

  await waitForSettledAnimations(page);
  expect(await dialog.evaluate(el => getComputedStyle(el).opacity)).toBe('1');

  const overflow = await page.evaluate(() => ({
    scrollWidth: document.documentElement.scrollWidth,
    clientWidth: document.documentElement.clientWidth,
  }));
  expect(overflow.scrollWidth).toBe(overflow.clientWidth);

  await page.screenshot({
    path: evidenceDir ? join(evidenceDir, 'web-dark-1280-overview-popover.png') : testInfo.outputPath('dark-1280.png'),
  });
});

test('Light 1280px split pane: WorkspacePane 轨迹 TraceWaterfall + expanded CheckpointGroup + collapsed ReviewPanel jump', async ({
  page,
}, testInfo) => {
  await page.setViewportSize({ width: 1280, height: 900 });
  await page.goto('/tests/e2e/fixtures/agent-overview-designme.html?theme=light&mode=desktop&workspace=open&tab=trace');

  // Wait for TraceWaterfall to load executionItems & expand first subagent's lazy steps
  await expect(page.getByText('读取《读懂 Pi AI》')).toBeVisible();
  const subagentRow = page.locator('[role="treeitem"][data-span-id="subagent:child-1"]');
  await subagentRow.getByRole('button', { name: '展开' }).click();
  await expect(page.getByText('LLM 审阅推理')).toBeVisible();

  // Verify ruler tick labels are uncrowded (<= 6 ticks and strictly non-overlapping boxes)
  const tickBoxes = await page.locator('[data-slot="trace-ruler-tick"]').evaluateAll(nodes =>
    nodes.map(node => {
      const rect = node.getBoundingClientRect();
      return { text: node.textContent ?? '', left: rect.left, right: rect.right };
    }),
  );
  expect(tickBoxes.length).toBeGreaterThanOrEqual(2);
  expect(tickBoxes.length).toBeLessThanOrEqual(6);
  for (let i = 1; i < tickBoxes.length; i += 1) {
    expect(tickBoxes[i]!.left).toBeGreaterThanOrEqual(tickBoxes[i - 1]!.right + 4);
  }

  // Click tool span to open bottom step inspector
  await page.locator('[role="treeitem"][data-span-id="item:exec-read-1"]').click();
  await expect(page.getByRole('region', { name: '步骤详情' })).toBeVisible();

  // Expand the 5-item CheckpointGroup on the left conversation pane and confirm it truly expanded
  await page.getByRole('button', { name: /展开明细/ }).click();
  const detailsRegion = page.getByRole('region', { name: '自动编辑明细' });
  await expect(detailsRegion).toBeVisible();
  await waitForSettledAnimations(page);

  const detailsBox = await detailsRegion.boundingBox();
  expect(detailsBox?.height ?? 0).toBeGreaterThanOrEqual(160);
  expect(await detailsRegion.evaluate(el => getComputedStyle(el).opacity)).toBe('1');

  const overflow = await page.evaluate(() => ({
    scrollWidth: document.documentElement.scrollWidth,
    clientWidth: document.documentElement.clientWidth,
  }));
  expect(overflow.scrollWidth).toBe(overflow.clientWidth);

  await page.screenshot({
    path: evidenceDir ? join(evidenceDir, 'web-light-1280-trace-expanded.png') : testInfo.outputPath('light-1280.png'),
  });

  // Collapse CheckpointGroup and verify clicking 查看变更 still opens ReviewPanel via portal-only host!
  const pill = page.locator('[data-slot="checkpoint-group-pill"]');
  await pill.getByRole('button', { name: '收起' }).click();
  await waitForSettledAnimations(page);
  await pill.getByRole('button', { name: '查看变更' }).click();
  await expect(page.getByRole('region', { name: '审阅文章' })).toBeVisible();
});

test('Mobile 393px: AgentOverviewHub bottom Sheet + CheckpointGroup + Subagent zero horizontal overflow', async ({
  page,
}, testInfo) => {
  await page.setViewportSize({ width: 393, height: 852 });
  await page.goto('/tests/e2e/fixtures/agent-overview-designme.html?theme=light&mode=mobile');

  await expect(page.getByText('已自动编辑 2 篇文章 · 共 5 处修订')).toBeVisible();
  const trigger = page.getByRole('button', { name: /概览/ });
  const triggerBox = await trigger.boundingBox();
  expect(triggerBox?.height ?? 0).toBeGreaterThanOrEqual(44);

  await trigger.click();
  const sheet = page.locator('[data-slot="sheet-content"][data-side="bottom"]');
  await expect(sheet).toBeVisible();
  await waitForSettledAnimations(page);

  const sheetBox = await sheet.boundingBox();
  expect(sheetBox?.height ?? 0).toBeGreaterThanOrEqual(300);
  await expect(sheet.locator('[data-slot="sheet-grabber"]')).toHaveCount(1);

  const overflow = await page.evaluate(() => ({
    scrollWidth: document.documentElement.scrollWidth,
    clientWidth: document.documentElement.clientWidth,
  }));
  expect(overflow.scrollWidth).toBe(overflow.clientWidth);

  await page.screenshot({
    path: evidenceDir ? join(evidenceDir, 'web-mobile-393-overview-sheet.png') : testInfo.outputPath('mobile-393.png'),
  });
});

test('Companion 340px: compact AgentOverviewHub + long UUID Subagent & CheckpointGroup zero horizontal overflow', async ({
  page,
}, testInfo) => {
  await page.setViewportSize({ width: 340, height: 852 });
  await page.goto('/tests/e2e/fixtures/agent-overview-designme.html?theme=dark&mode=companion');

  await expect(page.getByText('已自动编辑 2 篇文章 · 共 5 处修订')).toBeVisible();
  await page.getByRole('button', { name: /概览/ }).click();
  const dialog = page.getByRole('dialog', { name: '概览' });
  await expect(dialog).toBeVisible();
  await waitForSettledAnimations(page);
  expect(await dialog.evaluate(el => getComputedStyle(el).opacity)).toBe('1');

  const overflow = await page.evaluate(() => ({
    scrollWidth: document.documentElement.scrollWidth,
    clientWidth: document.documentElement.clientWidth,
  }));
  expect(overflow.scrollWidth).toBe(overflow.clientWidth);

  await page.screenshot({
    path: evidenceDir ? join(evidenceDir, 'web-companion-340-overview.png') : testInfo.outputPath('companion-340.png'),
  });
});

test('checkpoint summaries and revision titles keep their own line in narrow panes', async ({ page }) => {
  for (const width of [320, 340, 360, 375, 420, 540, 960]) {
    const mode = width === 340 ? 'companion' : width < 640 ? 'mobile' : 'desktop';
    await page.setViewportSize({ width, height: 830 });
    await page.goto(`/tests/e2e/fixtures/agent-overview-designme.html?theme=dark&mode=${mode}`);
    const pill = page.locator('[data-slot="checkpoint-group-pill"]');
    const model = page.getByRole('button', { name: /选择会话模型/ }).locator('span > span.truncate');
    await expect(model).toBeVisible();
    expect(await model.evaluate(el => el.clientWidth)).toBeGreaterThanOrEqual(48);
    await pill.getByRole('button', { name: '展开明细' }).click();
    await expect(page.locator('[data-slot="checkpoint-revision"]')).toHaveCount(5);
    await waitForSettledAnimations(page);
    const rows = await page
      .locator('[data-slot="checkpoint-group-pill"], [data-slot="checkpoint-revision"]')
      .evaluateAll(items =>
        items.map(el => {
          const label = el.querySelector<HTMLElement>('span[title]')!;
          const inspect = el.querySelector('button')!.getBoundingClientRect();
          const text = label.getBoundingClientRect();
          return {
            width: el.clientWidth,
            overflow: el.scrollWidth - el.clientWidth,
            titleWidth: label.clientWidth,
            titleOverflow: label.scrollHeight - label.clientHeight,
            aboveButtons: text.bottom <= inspect.top,
          };
        }),
      );
    for (const row of rows) {
      expect(row.overflow).toBeLessThanOrEqual(1);
      expect(row.titleWidth).toBeGreaterThan(140);
      if (row.width < 510) {
        expect(row.aboveButtons).toBe(true);
        expect(row.titleOverflow).toBeLessThanOrEqual(1);
      }
    }
  }
});

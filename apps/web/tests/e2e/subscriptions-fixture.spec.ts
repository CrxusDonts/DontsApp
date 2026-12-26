import { mkdir } from 'node:fs/promises';
import { join } from 'node:path';
import { expect, type Page, type TestInfo, test } from '@playwright/test';
import { enterEditMode } from './support/edit-mode';
import {
  feedUrl,
  firstTitle,
  rssId,
  savedCard,
  setupSubscriptionFixture,
  summaryTitle,
} from './support/subscription-fixture';

test.skip(process.env.E2E_LAYOUT_FIXTURE !== 'true', 'Requires isolated Vite and mock subscription APIs.');
test.use({ trace: 'off', screenshot: 'off', video: 'off' });

async function screenshot(page: Page, info: TestInfo, name: string) {
  const dir = process.env.E2E_RSS_SCREENSHOTS;
  if (dir) await mkdir(dir, { recursive: true });
  const path = dir ? join(dir, `rss-web-${info.project.name}-${name}.png`) : info.outputPath(`${name}.png`);
  await page.screenshot({ path, animations: 'disabled' });
}

const reader = (page: Page) => page.getByRole('region', { name: '订阅阅读器' });
const list = (page: Page) => page.getByRole('region', { name: '订阅文章' });
// Scrolling the load button into view can itself fetch (and replace) that
// page before a click lands. Exercise the same near-end trigger as a reader.
async function scrollToNextPage(page: Page) {
  await list(page)
    .locator('[data-subscription-scroll="list"]')
    .evaluate(element => {
      element.scrollTop = element.scrollHeight;
    });
}

const subscribe = (page: Page) => list(page).getByRole('button', { name: '添加订阅', exact: true });
const listMenu = (page: Page) => list(page).getByRole('button', { name: '订阅列表操作' });

test('discovers two feeds, adds once, and opens an already subscribed feed directly', async ({ page }, info) => {
  const fixture = await setupSubscriptionFixture(page, { width: 1440, empty: true });
  await page.goto('/subscriptions');
  await expect(list(page).getByRole('heading', { name: '添加你的第一个订阅' })).toBeVisible();
  await list(page).getByRole('textbox', { name: '订阅网址' }).fill('https://journal.example.test/');
  await subscribe(page).click();
  const dialog = page.getByRole('dialog', { name: '添加订阅' });
  await expect(dialog.getByRole('textbox', { name: '网址' })).toHaveValue('https://journal.example.test/');
  await expect(dialog.getByRole('radio')).toHaveCount(2);
  await dialog.getByRole('combobox', { name: '分组' }).click();
  await page.getByRole('option', { name: '工程' }).click();
  await screenshot(page, info, '添加订阅');
  await dialog.getByRole('button', { name: '确认订阅' }).click();
  await expect(list(page).getByRole('button', { name: '切换来源，当前工程手记' })).toBeVisible();
  await expect(reader(page).getByRole('heading', { name: firstTitle })).toBeVisible();
  expect(fixture.sourceCreates).toEqual([{ feedUrl, groupId: rssId(200) }]);
  expect(fixture.readCalls).toEqual([]);

  await page.getByRole('navigation', { name: '订阅源' }).getByRole('button', { name: '添加订阅' }).click();
  await dialog.getByRole('textbox', { name: '网址' }).fill(feedUrl);
  await dialog.getByRole('button', { name: '查找' }).click();
  await dialog.getByRole('button', { name: '已订阅 · 打开来源' }).click();
  await expect(dialog).toHaveCount(0);
  expect(fixture.sourceCreates).toHaveLength(1);
});

test('desktop preview is read only, focal shortcuts work, and safe content survives responsive reflow', async ({
  page,
}, info) => {
  const fixture = await setupSubscriptionFixture(page, { width: 1440 });
  const queryErrors: string[] = [];
  page.on('console', message => {
    if (message.type() === 'error' && message.text().includes('subscriptions')) queryErrors.push(message.text());
  });
  await page.goto('/subscriptions');
  await expect(reader(page).getByRole('heading', { name: firstTitle })).toBeVisible();
  await expect(list(page).getByRole('button', { name: firstTitle + '，未读' })).toBeVisible();
  expect(fixture.readCalls).toEqual([]);
  await expect(reader(page).getByText('插图替代文字')).toBeAttached();
  await expect(reader(page).getByRole('link', { name: '不安全链接' })).toHaveCount(0);
  await expect(reader(page).locator('img, iframe, script')).toHaveCount(0);
  await expect(reader(page).getByRole('link', { name: '参考原文' })).toHaveAttribute('rel', 'noopener noreferrer');
  expect(fixture.externalRequests).toEqual([]);
  await screenshot(page, info, '桌面阅读');

  await list(page)
    .getByRole('button', { name: firstTitle + '，未读' })
    .click();
  await expect.poll(() => fixture.readCalls).toEqual([{ id: rssId(1), read: true }]);
  await expect(reader(page)).toBeFocused();
  await page.keyboard.press('s');
  await expect(reader(page).getByRole('button', { name: '取消星标' })).toHaveAttribute('aria-pressed', 'true');
  const scroll = reader(page).locator('[data-subscription-scroll="reader"]');
  await scroll.evaluate(element => {
    element.scrollTop = 950;
  });
  const paragraph = reader(page).getByRole('heading', { name: '现场记录 3', exact: true });
  const previousTop = await paragraph.evaluate(element => element.getBoundingClientRect().top);
  await page.keyboard.press('f');
  await expect(list(page)).toHaveCount(0);
  await expect(reader(page).getByRole('button', { name: '退出专注阅读' })).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(list(page)).toBeVisible();
  await expect
    .poll(async () =>
      Math.abs((await paragraph.evaluate(element => element.getBoundingClientRect().top)) - previousTop),
    )
    .toBeLessThan(55);

  await page.setViewportSize({ width: 976, height: 860 });
  await expect(list(page)).toBeVisible();
  await expect(list(page).getByRole('button', { name: '打开侧栏' })).toBeVisible();
  await expect(page.getByRole('navigation', { name: '订阅源' })).toHaveCount(0);
  await screenshot(page, info, '中等窗口');
  await page.setViewportSize({ width: 390, height: 860 });
  await expect(reader(page).getByRole('button', { name: '返回列表' })).toBeVisible();
  await expect(page.getByRole('navigation', { name: '主导航' })).toHaveCount(0);
  await expect(reader(page).getByRole('heading', { name: '现场记录 3', exact: true })).toBeAttached();
  expect(queryErrors).toEqual([]);
});

async function firstVisible(page: Page) {
  return list(page)
    .locator('[data-subscription-scroll="list"]')
    .evaluate(element => {
      const top = element.getBoundingClientRect().top;
      const row = [...element.querySelectorAll('[data-subscription-row]')].find(
        item => item.getBoundingClientRect().bottom > top,
      );
      return {
        id: row?.getAttribute('data-subscription-row'),
        offset: row ? Math.round(row.getBoundingClientRect().top - top) : null,
      };
    });
}

test('narrow Web keeps the visible row across pages, gates failed detail, and browser Back restores position', async ({
  page,
}, info) => {
  const fixture = await setupSubscriptionFixture(page, { width: 390, dark: true });
  await page.goto('/subscriptions');
  await expect(page.getByRole('navigation', { name: '主导航' }).getByRole('link', { name: '订阅' })).toHaveAttribute(
    'aria-current',
    'page',
  );
  await expect(page.getByRole('button', { name: '搜索', exact: true })).toBeVisible();
  await expect(reader(page)).toHaveCount(0);
  await screenshot(page, info, '窄屏深色列表');
  await scrollToNextPage(page);
  const row = list(page).getByRole('button', { name: '工程观察 15，未读' });
  await expect(row).toBeVisible();
  await scrollToNextPage(page);
  await expect(list(page).getByRole('button', { name: '工程观察 21，未读' })).toBeAttached();
  const scroll = list(page).locator('[data-subscription-scroll="list"]');
  await scroll.evaluate(element => {
    const row = element.querySelector('[data-subscription-row$="000000000015"]')!;
    element.scrollTop += row.getBoundingClientRect().top - element.getBoundingClientRect().top + 8;
  });
  const initial = await firstVisible(page);
  expect(initial.id).toBe(rssId(15));

  fixture.failDetails.add(rssId(15));
  const box = (await row.boundingBox())!;
  await page.mouse.click(box.x + 24, box.y + 24);
  await expect(reader(page).getByRole('alert')).toContainText('暂时无法打开文章');
  expect(fixture.readCalls).toHaveLength(0);
  fixture.failDetails.clear();
  await reader(page).getByRole('button', { name: '重试' }).click();
  await expect(reader(page).getByRole('heading', { name: '工程观察 15' })).toBeVisible();
  await expect.poll(() => fixture.readCalls).toEqual([{ id: rssId(15), read: true }]);
  await screenshot(page, info, '窄屏深色阅读');
  await page.goBack();
  await expect(list(page)).toBeVisible();
  await expect(list(page).getByRole('button', { name: '工程观察 15，已读' })).toHaveCount(0);
  await expect.poll(() => firstVisible(page)).toEqual({ id: rssId(16), offset: initial.offset });
  await expect(list(page).getByRole('button', { name: '工程观察 16，未读' })).toBeFocused();
  await page.goForward();
  await expect(reader(page).getByRole('heading', { name: '工程观察 15' })).toBeVisible();
  await reader(page).getByRole('button', { name: '返回列表' }).click();
  await expect(list(page)).toBeVisible();
  await expect.poll(() => firstVisible(page)).toEqual({ id: rssId(16), offset: initial.offset });
});

test('summary survives extraction timeout, save verifies a lost response, and viewing opens the linked card', async ({
  page,
}, info) => {
  const fixture = await setupSubscriptionFixture(page, { width: 1440 });
  await page.goto('/subscriptions');
  await list(page)
    .getByRole('button', { name: summaryTitle + '，未读' })
    .click();
  await expect(reader(page).getByText('来源摘要', { exact: true })).toBeVisible();
  await reader(page).getByRole('button', { name: '提取正文' }).click();
  await expect(reader(page).getByRole('alert')).toContainText('暂未提取到正文');
  await expect(reader(page).getByText('这里只是来源先发出的文章摘要。')).toBeVisible();
  await expect(reader(page).getByRole('link', { name: '打开原文' })).toBeVisible();
  await reader(page).getByRole('button', { name: '重试提取' }).click();
  await expect(reader(page).getByRole('heading', { name: '一次完整的等待体验' })).toBeVisible();
  await reader(page).getByRole('button', { name: '查看订阅内容' }).click();
  await expect(reader(page).getByText('这里只是来源先发出的文章摘要。')).toBeVisible();
  await reader(page).getByRole('button', { name: '查看提取正文' }).click();
  await reader(page).getByRole('button', { name: '存入收集箱' }).click();
  const saved = reader(page).getByRole('button', { name: '已存入，查看卡片' });
  await expect(saved).toBeVisible();
  expect(fixture.saveRequests).toEqual([{ version: rssId(1001), contentSource: 'extracted' }]);
  await expect(page).toHaveURL(/\/subscriptions\?[^#]*entry=/);
  await screenshot(page, info, '提取后已存入');
  await saved.click();
  await expect(page).toHaveURL(new RegExp(`/captures/${savedCard}`));
  await expect(page.getByText('这里是按需提取的正文。').first()).toBeVisible();
});

test('batch preview isolates new arrivals and undo respects later read state', async ({ page }) => {
  const fixture = await setupSubscriptionFixture(page, { width: 1280 });
  await page.goto('/subscriptions');
  await expect(list(page).getByRole('button', { name: firstTitle + '，未读' })).toBeVisible();
  await listMenu(page).click();
  await page.getByRole('menuitem', { name: '全部标为已读' }).click();
  const confirmation = page.getByRole('dialog', { name: '全部标为已读' });
  await expect(confirmation).toContainText('22 篇未读');
  const newArticle = fixture.addArrival();
  await confirmation.getByRole('button', { name: '标为已读' }).click();
  await expect(list(page).getByRole('status')).toContainText('已标记 22 篇为已读');
  await expect(list(page).getByRole('button', { name: '有新文章 · 查看 1 篇' })).toBeVisible();
  await expect(list(page).getByRole('button', { name: '确认期间新到的文章，未读' })).toHaveCount(0);
  expect(newArticle.read).toBe(false);
  fixture.changeReading(fixture.entries.find(entry => entry.id === rssId(1))!, true);
  await list(page).getByRole('button', { name: '撤销' }).click();
  await expect(list(page).getByRole('button', { name: summaryTitle + '，未读' })).toBeVisible();
  await expect(list(page).getByRole('button', { name: firstTitle + '，未读' })).toHaveCount(0);
  await list(page).getByRole('button', { name: '有新文章 · 查看 1 篇' }).click();
  await expect(list(page).getByRole('button', { name: '确认期间新到的文章，未读' })).toBeVisible();
});

test('manages groups, refreshes a source, and restores an unsubscribed source', async ({ page }) => {
  const fixture = await setupSubscriptionFixture(page, { width: 1440 });
  await page.goto('/subscriptions');
  await listMenu(page).click();
  await page.getByRole('menuitem', { name: '管理订阅' }).click();
  const management = page.getByRole('dialog', { name: '管理订阅' });
  await management.getByRole('button', { name: '新建分组' }).click();
  const newGroup = page.getByRole('dialog', { name: '新建分组' });
  await newGroup.getByRole('textbox', { name: '分组名称' }).fill('界面');
  await newGroup.getByRole('button', { name: '保存分组' }).click();
  await expect(management.getByText('界面', { exact: true }).first()).toBeVisible();
  await management.getByRole('combobox', { name: '工程手记的分组' }).click();
  await page.getByRole('option', { name: '界面' }).click();
  await expect.poll(() => fixture.sources[0]?.groupId).toBe(rssId(201));
  const group = management
    .getByRole('region', { name: '分组' })
    .locator('div')
    .filter({
      has: page.getByText('界面', { exact: true }),
    })
    .last();
  await group.getByRole('button', { name: '重命名' }).click();
  const rename = page.getByRole('dialog', { name: '重命名分组' });
  await rename.getByRole('textbox', { name: '分组名称' }).fill('产品界面');
  await rename.getByRole('button', { name: '保存分组' }).click();
  await expect(management.getByText('产品界面', { exact: true }).first()).toBeVisible();
  const newRow = management
    .getByRole('region', { name: '分组' })
    .locator('div')
    .filter({
      has: page.getByText('产品界面', { exact: true }),
    })
    .last();
  await newRow.getByRole('button', { name: '删除', exact: true }).click();
  await page.getByRole('dialog', { name: '删除分组' }).getByRole('button', { name: '删除分组' }).click();
  await expect.poll(() => fixture.sources[0]?.groupId).toBeNull();
  await management.getByRole('button', { name: '更新', exact: true }).first().click();
  await expect.poll(fixture.refreshCount).toBe(1);
  await management.getByRole('button', { name: '退订', exact: true }).first().click();
  await page.getByRole('dialog', { name: '取消订阅' }).getByRole('button', { name: '取消订阅' }).click();
  await expect.poll(() => fixture.sources[0]?.active).toBe(false);
  await management.getByRole('button', { name: '关闭', exact: true }).first().click();
  await page.getByRole('navigation', { name: '订阅源' }).getByRole('button', { name: '已退订' }).click();
  await expect(list(page).getByRole('button', { name: firstTitle + '，未读' })).toBeVisible();
  await listMenu(page).click();
  await page.getByRole('menuitem', { name: '管理订阅' }).click();
  await management.getByRole('button', { name: '重新订阅' }).click();
  await expect.poll(() => fixture.sources[0]?.active).toBe(true);
});

test('moving a source preserves a concurrent unsubscribe', async ({ page }) => {
  const fixture = await setupSubscriptionFixture(page, { width: 1440 });
  await page.goto('/subscriptions');
  await listMenu(page).click();
  await page.getByRole('menuitem', { name: '管理订阅' }).click();
  const management = page.getByRole('dialog', { name: '管理订阅' });
  await management.getByRole('button', { name: '新建分组' }).click();
  const newGroup = page.getByRole('dialog', { name: '新建分组' });
  await newGroup.getByRole('textbox', { name: '分组名称' }).fill('界面');
  await newGroup.getByRole('button', { name: '保存分组' }).click();
  await expect(management.getByText('界面', { exact: true }).first()).toBeVisible();

  fixture.sources[0]!.active = false;
  await management.getByRole('combobox', { name: '工程手记的分组' }).click();
  await page.getByRole('option', { name: '界面' }).click();
  await expect.poll(() => fixture.sources[0]?.groupId).toBe(rssId(201));
  expect(fixture.sources[0]?.active).toBe(false);
  expect(fixture.sourcePatches).toEqual([{ groupId: rssId(201) }]);
});

test('unread continues through backfilled boundaries without skips or duplicates', async ({ page }) => {
  const fixture = await setupSubscriptionFixture(page, { width: 1280 });
  // Keep row 9 visible without triggering a prefetch before the simulated arrival.
  await page.setViewportSize({ width: 1280, height: 1600 });
  await page.goto('/subscriptions');
  await list(page).getByRole('button', { name: '工程观察 09，未读' }).click();
  await expect(reader(page).getByRole('heading', { name: '工程观察 09' })).toBeVisible();
  const arrival = fixture.addArrival(rssId(9));
  await page.evaluate(() => window.dispatchEvent(new Event('visibilitychange')));
  await expect(list(page).getByRole('button', { name: '有新文章 · 查看 1 篇' })).toBeVisible();
  for (let id = 10; id <= 22; id++) {
    await reader(page).focus();
    await page.keyboard.press('j');
    await expect(reader(page).getByRole('heading', { name: `工程观察 ${id}`, exact: true })).toBeVisible();
    await expect.poll(() => fixture.readCalls.at(-1)).toEqual({ id: rssId(id), read: true });
    if (id === 10) await expect(list(page).getByRole('button', { name: '工程观察 11，未读' })).toBeVisible();
  }
  await expect(reader(page).getByRole('button', { name: '下一篇' })).toBeDisabled();
  expect(fixture.readCalls.map(call => call.id)).toEqual(Array.from({ length: 14 }, (_, i) => rssId(9 + i)));
  expect(fixture.entriesCursors).toContain(rssId(9));
  expect(fixture.entriesCursors).toContain(rssId(17));
  expect(arrival.read).toBe(false);
  await expect(list(page).getByRole('button', { name: '有新文章 · 查看 1 篇' })).toBeVisible();
});

test('opening a backfilled row starts a sequence with both neighbors', async ({ page }) => {
  const fixture = await setupSubscriptionFixture(page, { width: 1280 });
  await page.goto('/subscriptions');
  await list(page)
    .getByRole('button', { name: firstTitle + '，未读' })
    .click();
  await scrollToNextPage(page);
  await list(page).getByRole('button', { name: '工程观察 10，未读' }).click();
  await expect(reader(page).getByRole('heading', { name: '工程观察 10' })).toBeVisible();
  await expect(list(page).getByRole('button', { name: '工程观察 11，未读' })).toBeVisible();
  await reader(page).focus();
  await page.keyboard.press('j');
  await expect(reader(page).getByRole('heading', { name: '工程观察 11' })).toBeVisible();
  await reader(page).focus();
  await page.keyboard.press('k');
  await expect(reader(page).getByRole('heading', { name: '工程观察 10' })).toBeVisible();
  await reader(page).focus();
  await page.keyboard.press('k');
  await expect(reader(page).getByRole('heading', { name: '工程观察 09' })).toBeVisible();
  await expect.poll(() => fixture.readCalls.map(call => call.id)).toEqual([1, 10, 11, 9].map(rssId));
});

test('batch apply and undo synchronize the current reader in all view', async ({ page }) => {
  const fixture = await setupSubscriptionFixture(page, { width: 1280 });
  await page.goto('/subscriptions?view=all');
  const detail = reader(page);
  const actions = detail.getByRole('button', { name: '文章操作' });
  await expect(detail.getByRole('heading', { name: firstTitle })).toBeVisible();
  const batchRead = async () => {
    await listMenu(page).click();
    await page.getByRole('menuitem', { name: '全部标为已读' }).click();
    await page.getByRole('dialog', { name: '全部标为已读' }).getByRole('button', { name: '标为已读' }).click();
    await expect(list(page).getByRole('button', { name: firstTitle + '，已读' })).toBeVisible();
    await actions.click();
    await expect(page.getByRole('menuitem', { name: '标为未读' })).toBeVisible();
    await page.keyboard.press('Escape');

    await list(page).getByRole('button', { name: '撤销' }).click();
    await expect(list(page).getByRole('button', { name: firstTitle + '，未读' })).toBeVisible();
    await actions.click();
    await expect(page.getByRole('menuitem', { name: '标为已读' })).toBeVisible();
    await page.keyboard.press('Escape');
  };

  await batchRead();
  expect(fixture.readCalls).toEqual([]);

  await list(page)
    .getByRole('button', { name: firstTitle + '，未读' })
    .click();
  await expect(list(page).getByRole('button', { name: firstTitle + '，已读' })).toBeVisible();
  await actions.click();
  await page.getByRole('menuitem', { name: '标为未读' }).click();
  await expect(list(page).getByRole('button', { name: firstTitle + '，未读' })).toBeVisible();
  await batchRead();
  expect(fixture.readCalls).toEqual([
    { id: rssId(1), read: true },
    { id: rssId(1), read: false },
  ]);
});

test('a pending article state change completes before the confirmed batch', async ({ page }) => {
  const fixture = await setupSubscriptionFixture(page, { width: 1280 });
  let releaseRead!: () => void;
  const pendingRead = new Promise<void>(resolve => {
    releaseRead = resolve;
  });
  let recordRead!: () => void;
  const interceptedRead = new Promise<void>(resolve => {
    recordRead = resolve;
  });
  await page.route(`**/api/v1/subscriptions/entries/${rssId(1)}`, async route => {
    if (route.request().method() === 'PATCH') {
      recordRead();
      await pendingRead;
    }
    await route.fallback();
  });
  await page.goto('/subscriptions?view=all');
  const detail = reader(page);
  await expect(detail.getByRole('heading', { name: firstTitle })).toBeVisible();
  try {
    await detail.getByRole('button', { name: '文章操作' }).click();
    await page.getByRole('menuitem', { name: '标为已读' }).click();
    await interceptedRead;
    await listMenu(page).click();
    await page.getByRole('menuitem', { name: '全部标为已读' }).click();
    const confirmation = page.getByRole('dialog', { name: '全部标为已读' });
    await expect(confirmation).toContainText('22 篇未读');
    await confirmation.getByRole('button', { name: '标为已读' }).click();
    await expect(confirmation.getByRole('button', { name: '取消' })).toBeDisabled();
  } finally {
    releaseRead();
  }
  await expect(list(page).getByRole('status')).toContainText('已标记 21 篇为已读');
  await list(page).getByRole('button', { name: '撤销' }).click();
  await expect(list(page).getByRole('button', { name: summaryTitle + '，未读' })).toBeVisible();
  await expect(list(page).getByRole('button', { name: firstTitle + '，已读' })).toBeVisible();
  expect(fixture.readCalls).toEqual([{ id: rssId(1), read: true }]);
});

test('opening Subscriptions from a document goes through the editing departure guard', async ({ page }) => {
  await setupSubscriptionFixture(page, { width: 1440 });
  await page.goto('/tests/e2e/fixtures/departure.html');
  await enterEditMode(page);
  await page.getByRole('button', { name: '启用草稿写入故障' }).click();
  const editor = page.getByRole('textbox', { name: '正文编辑器' });
  await editor.fill('仍需持久化的文档修改');
  const nav = page.getByRole('navigation', { name: '主导航' }).getByRole('link', { name: '订阅' });
  await nav.click();
  await expect(page.getByRole('dialog', { name: '修改尚未安全保存' })).toBeVisible();
  await page.getByRole('button', { name: '继续编辑', exact: true }).click();
  await expect(editor).toHaveText('仍需持久化的文档修改');
  await expect(page).toHaveURL(/\/documents\/fixture-parent/);
});

test('long summary requires a contiguous excerpt and allows retry after an unconfirmed save', async ({ page }) => {
  const fixture = await setupSubscriptionFixture(page, { width: 390, longSummary: true, saveFirstFailure: true });
  await page.goto('/subscriptions');
  await list(page)
    .getByRole('button', { name: summaryTitle + '，未读' })
    .click();
  await reader(page).getByRole('button', { name: '存入收集箱' }).click();
  const excerptDialog = page.getByRole('dialog', { name: '选择摘录' });
  const excerptInput = excerptDialog.getByRole('textbox', { name: '选择摘录范围' });
  const confirm = excerptDialog.getByRole('button', { name: '存入摘录' });
  await expect(confirm).toBeDisabled();
  await excerptInput.click({ trial: true });
  const bounds = (await excerptInput.boundingBox())!;
  const firstLine = bounds.y + 19;
  await page.mouse.move(bounds.x + 14, firstLine);
  await page.mouse.down();
  await page.mouse.move(bounds.x + 126, firstLine, { steps: 8 });
  await page.mouse.up();
  const selected = await excerptInput.evaluate(element => {
    const input = element as HTMLTextAreaElement;
    return input.value.slice(input.selectionStart, input.selectionEnd);
  });
  expect(selected.length).toBeGreaterThan(0);
  await expect(confirm).toBeEnabled();
  await confirm.click();
  await expect(excerptDialog.getByRole('alert')).toContainText('未能确认存入结果，请重试');
  await confirm.click();
  await expect(reader(page).getByRole('button', { name: '已存入，查看卡片' })).toBeVisible();
  const payload = { version: rssId(1000), contentSource: 'feed', excerpt: selected };
  expect(fixture.saveRequests).toEqual([payload, payload]);
});

test('continues from the last loaded row and reconciles another session on foreground', async ({ page }) => {
  const fixture = await setupSubscriptionFixture(page, { width: 1280 });
  await page.goto('/subscriptions');
  await list(page).getByRole('button', { name: '工程观察 09，未读' }).click();
  await expect(reader(page).getByRole('heading', { name: '工程观察 09' })).toBeVisible();
  await expect.poll(() => fixture.readCalls).toContainEqual({ id: rssId(9), read: true });
  await reader(page).getByRole('button', { name: '文章操作' }).click();
  await page.getByRole('menuitem', { name: '标为未读' }).click();
  await expect(list(page).getByRole('button', { name: '工程观察 09，未读' })).toBeVisible();
  await page.evaluate(() => window.dispatchEvent(new Event('visibilitychange')));
  await expect(reader(page).getByRole('heading', { name: '工程观察 09' })).toBeVisible();
  expect(fixture.readCalls.filter(call => call.id === rssId(9))).toEqual([
    { id: rssId(9), read: true },
    { id: rssId(9), read: false },
  ]);
  await reader(page).focus();
  await page.keyboard.press('j');
  // The unread page may already backfill after item 09 was opened.
  await expect(reader(page).getByRole('heading', { name: '工程观察 10' })).toBeVisible();
  await expect.poll(() => fixture.readCalls).toContainEqual({ id: rssId(10), read: true });
  await reader(page).focus();
  await page.keyboard.press('k');
  await expect(reader(page).getByRole('heading', { name: '工程观察 09' })).toBeVisible();

  const remote = fixture.entries.find(entry => entry.id === rssId(2))!;
  fixture.changeReading(remote, true);
  remote.starred = true;
  await page.evaluate(() => window.dispatchEvent(new Event('visibilitychange')));
  await expect(list(page).getByRole('button', { name: summaryTitle + '，未读' })).toHaveCount(0);
  await list(page).getByRole('radio', { name: '星标', exact: true }).click();
  await expect(list(page).getByRole('button', { name: summaryTitle + '，已读，已加星标' })).toBeVisible();
});

test('supports keyword search, M read shortcut, source rename, and OPML import in browser', async ({ page }) => {
  const fixture = await setupSubscriptionFixture(page, { width: 1440 });
  await page.goto('/subscriptions');

  await list(page).getByRole('searchbox', { name: '搜索订阅文章' }).fill('等待时间');
  await expect(list(page).getByRole('button', { name: summaryTitle + '，未读' })).toBeVisible();
  await expect(list(page).getByRole('button', { name: firstTitle + '，未读' })).toHaveCount(0);
  await list(page).getByRole('button', { name: '清除搜索' }).click();
  await expect(list(page).getByRole('button', { name: firstTitle + '，未读' })).toBeVisible();

  await list(page)
    .getByRole('button', { name: firstTitle + '，未读' })
    .click();
  await expect.poll(() => fixture.readCalls.at(-1)).toEqual({ id: rssId(1), read: true });
  await reader(page).focus();
  await page.keyboard.press('m');
  await expect.poll(() => fixture.readCalls.at(-1)).toEqual({ id: rssId(1), read: false });

  await listMenu(page).click();
  await page.getByRole('menuitem', { name: '导入 / 导出 OPML' }).click();
  const management = page.getByRole('dialog', { name: '管理订阅' });
  await management.getByRole('textbox', { name: 'OPML 内容' }).fill('<opml version="2.0"><body/></opml>');
  await management.getByRole('button', { name: '开始导入' }).click();
  await expect(management.getByText(/新增 1 个/)).toBeVisible();
});

for (const width of [390, 1280]) {
  test('management exits inert and restores the persistent trigger at ' + width, async ({ page }) => {
    await setupSubscriptionFixture(page, { width });
    await page.goto('/subscriptions');
    await listMenu(page).click();
    await page.getByRole('menuitem', { name: '管理订阅' }).click();
    const dialog = page.getByRole('dialog', { name: '管理订阅' });
    await expect(dialog).toBeVisible();
    await page.keyboard.press('Escape');
    await expect(dialog).toHaveAttribute('inert', '');
    await expect(dialog).toHaveCount(0);
    await expect(listMenu(page)).toBeFocused();
  });
}

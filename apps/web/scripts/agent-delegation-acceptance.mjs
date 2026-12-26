import assert from 'node:assert/strict';
import { chromium, expect } from '@playwright/test';

const { DONTS_TEST_ORIGIN: origin, DONTS_TEST_CONVERSATION: conversation } = process.env;
assert.equal(new URL(origin).hostname, '127.0.0.1');
assert.ok(conversation && process.env.DONTS_TEST_PASSWORD);

const browser = await chromium.launch();
try {
  const page = await browser.newPage({ viewport: { width: 960, height: 840 } });
  await page.goto(new URL('/login', origin).href);
  await page.getByLabel('邮箱').fill(process.env.DONTS_TEST_USERNAME);
  await page.getByLabel('密码', { exact: true }).fill(process.env.DONTS_TEST_PASSWORD);
  await page.getByRole('button', { name: '登录', exact: true }).click();
  await page.waitForURL(url => url.pathname !== '/login');
  await page.goto(new URL('/agent?c=' + encodeURIComponent(conversation), origin).href);

  const verifyDetails = async () => {
    const transcript = page.getByRole('log', { name: 'Agent 对话' });
    const answers = transcript.getByLabel('Agent 回答', { exact: true });
    const result = /^核对结果为回执-[a-f0-9]{12}。$/;
    await expect(answers).toHaveText(['已交给后台核对。', result, result], { timeout: 15000 });
    const reports = transcript.locator('[data-from="assistant"][data-message-kind="status_reply"]');
    await expect(reports).toHaveCount(2);
    const reportIds = await reports.evaluateAll(nodes => nodes.map(node => node.dataset.standaloneMessage));
    assert.ok(reportIds.every(Boolean));
    assert.equal(new Set(reportIds).size, 2);
    const receipts = [];
    for (const role of ['采摘调研', '装箱对照']) {
      await page.getByRole('button', { name: /^概览/ }).click({ timeout: 6000 });
      const overview = page.getByRole('dialog', { name: '概览' });
      await overview.getByRole('button', { name: new RegExp(role) }).click();
      const output = page.getByRole('region', { name: '子任务产出' });
      await expect(output).toContainText(/回执-[a-f0-9]{12}/);
      const text = await output.innerText();
      assert.equal(text.includes('已复核'), role === '采摘调研');
      receipts.push(text.match(/回执-[a-f0-9]{12}/)[0]);
      await page.keyboard.press('Escape');
      await expect(output).toBeHidden();
    }
    assert.equal(new Set(receipts).size, 2);
    // Workers finish independently. Match each report to one expanded result in either order.
    const replies = await reports.getByLabel('Agent 回答', { exact: true }).allInnerTexts();
    assert.deepEqual(new Set(replies), new Set(receipts.map(receipt => `核对结果为${receipt}。`)));
    return { reportIds, replies, receipts };
  };
  const first = await verifyDetails();
  await page.reload();
  assert.deepEqual(await verifyDetails(), first);
} finally {
  await browser.close();
}

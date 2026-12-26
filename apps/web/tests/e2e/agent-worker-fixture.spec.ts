import { expect, test } from '@playwright/test';

test.skip(process.env.E2E_LAYOUT_FIXTURE !== 'true', 'Requires isolated Vite fixture');

test('追加指令后主任务再次唤醒，保留原答和后续问题，审批保存后重连不重复', async ({ page }) => {
  await page.setViewportSize({ width: 392, height: 852 });
  await page.goto('/tests/e2e/fixtures/agent-model.html?worker');
  await expect(page.getByText('我先回答，来源核对会在后台继续。')).toBeVisible();
  const draft = page.getByRole('textbox', { name: '给 Agent 发送消息' });
  await draft.fill('留给下一轮的问题');
  const trigger = page.getByRole('button', { name: '追加指令：来源核对' });
  await trigger.click();
  const dialog = page.getByRole('dialog', { name: '追加指令' });
  const input = dialog.getByRole('textbox');
  await expect(input).toBeFocused();
  await input.fill('请附上来源');
  await input.press('Enter');
  await expect(page.locator('output[aria-label="工作指令"]')).toHaveText('[]');
  await dialog.getByRole('button', { name: '发送指令' }).click();
  await expect(input).toHaveAttribute('readonly', '');
  await dialog.getByRole('button', { name: '核实并重试' }).click();
  await expect(dialog).toHaveCount(0);
  await expect(trigger).toBeFocused();
  await expect(draft).toHaveValue('留给下一轮的问题');
  await expect(page.getByRole('button', { name: '发送', exact: true })).toBeEnabled();
  const instructions = JSON.parse((await page.locator('output[aria-label="工作指令"]').textContent())!);
  expect(instructions).toHaveLength(2);
  expect(instructions[0]).toEqual({ operationId: expect.stringMatching(/^[a-f0-9-]{36}$/), content: '请附上来源' });
  expect(instructions[1]).toEqual(instructions[0]);
  await page.getByRole('button', { name: '完成核对' }).click();
  const report = page.locator('[data-message-kind="background_reply"]');
  await expect(report).toHaveCount(1);
  await expect(page.getByRole('button', { name: '停止本轮全部子任务' })).toHaveCount(0);
  await expect(report).toContainText('我先回答，来源核对会在后台继续。');
  const transcript = page.getByRole('log', { name: 'Agent 对话' });
  const questions = transcript.locator('[data-from="user"] [data-slot="message-content"]');
  await expect(questions).toHaveText(['来源可以补查', '刚才查了哪些笔记？']);
  const answers = transcript.getByLabel('Agent 回答', { exact: true });
  const replies = ['我先回答，来源核对会在后台继续。', '还在核对，我会在这里汇报。', '核对结果已写入文章。'];
  await expect(answers).toHaveText(replies.slice(0, 2));
  await page.getByRole('button', { name: '预览文章', exact: true }).click({ timeout: 6000 });
  await expect(page.getByRole('region', { name: '审阅内容' })).toContainText('原始笔记与引用一致。');
  await page.getByRole('button', { name: '确认保存', exact: true }).click({ timeout: 6000 });
  await expect(answers).toHaveText(replies);
  await expect(trigger).toHaveCount(0);
  const reads = page.locator('output[aria-label="重读次数"]');
  const snapshots = Number(await reads.textContent());
  await page.getByRole('button', { name: '断开事件流' }).click();
  await expect.poll(async () => Number(await reads.textContent())).toBeGreaterThan(snapshots);
  await expect(report).toHaveCount(1);
  await expect(answers).toHaveText(replies);
  await expect(questions).toHaveCount(2);
  await expect(page.locator('output[aria-label="消息请求次数"]')).toHaveText('0');
  await expect(draft).toHaveValue('留给下一轮的问题');
});

test('只停止先前一轮的后台分工，重连后保留已收到的回答和下一轮对话', async ({ page }) => {
  await page.setViewportSize({ width: 392, height: 852 });
  await page.goto('/tests/e2e/fixtures/agent-model.html?worker');
  const stop = page.getByRole('button', { name: '停止本轮全部子任务' });
  await stop.click();
  await expect(stop).toHaveCount(0);
  await expect(page.getByRole('button', { name: '追加指令：来源核对' })).toHaveCount(0);
  const reads = page.locator('output[aria-label="重读次数"]');
  const before = Number(await reads.textContent());
  await page.getByRole('button', { name: '断开事件流' }).click();
  await expect.poll(async () => Number(await reads.textContent())).toBeGreaterThan(before);
  await expect(stop).toHaveCount(0);
  const transcript = page.getByRole('log', { name: 'Agent 对话' });
  await expect(transcript.getByLabel('Agent 回答', { exact: true })).toHaveText([
    '我先回答，来源核对会在后台继续。',
    '还在核对，我会在这里汇报。',
  ]);
  await expect(transcript.locator('[data-message-kind="background_reply"]')).toHaveCount(0);
  await expect(page.locator('output[aria-label="消息请求次数"]')).toHaveText('0');
});

test('详情页仅对运行中的子任务提供追加操作并返回原焦点', async ({ page }) => {
  await page.setViewportSize({ width: 1280, height: 960 });
  await page.goto('/tests/e2e/fixtures/agent-overview-designme.html?theme=dark&mode=desktop');
  const row = page.locator('[data-slot="subagent-row"][data-status="running"]').first();
  await row.getByRole('button', { name: /^结构与去AI味复审/ }).click();
  const inspector = page.locator('aside');
  const trigger = inspector.getByRole('button', { name: /^追加指令/ });
  await trigger.click();
  const dialog = page.getByRole('dialog', { name: '追加指令' });
  await expect(dialog).toContainText('结构与去AI味复审');
  await dialog.getByRole('textbox').fill('核对第三节的所有示例。');
  await dialog.getByRole('button', { name: '发送指令' }).click();
  await expect(trigger).toBeFocused();
  await expect(inspector.getByRole('button', { name: '停止此子任务' })).toBeEnabled();
  await expect(
    page.locator('[data-slot="subagent-row"]:not([data-status="running"])').getByRole('button', { name: /^追加指令/ }),
  ).toHaveCount(0);
});

import { systemHistory } from './system-history';
import { expect, type Page, test } from '@playwright/test';

const editorEntry = new URL('../../flutter_client/assets/editor/index.html', import.meta.url).href;
const firstBlock = '7c41b335-ff82-488b-b3cc-58aae63ba225';

async function openDocument(page: Page, { readOnly = false, texts = ['Alpha alpha Alpha'] } = {}) {
  await page.goto(editorEntry);
  await page.waitForFunction(() => typeof window.dontsappReceive === 'function');
  await page.evaluate(
    ({ readOnly, texts, firstBlock }) => {
      window.dontsappReceive({
        type: 'open',
        session: 'test',
        readOnly,
        content: {
          type: 'doc',
          content: texts.map((text, index) => ({
            type: 'paragraph',
            attrs: { blockId: index === 0 ? firstBlock : `paragraph-${index}` },
            ...(text ? { content: [{ type: 'text', text }] } : {}),
          })),
        },
      });
    },
    { readOnly, texts, firstBlock },
  );
}

test('only the unmodified find command opens search in the editor', async ({ page }) => {
  await openDocument(page);
  const body = page.locator('.tiptap');
  await body.focus();
  for (const chord of ['Meta+Control+f', 'Meta+Shift+f', 'Control+Alt+f']) {
    await body.press(chord);
    await expect(page.locator('#find-replace')).toBeHidden();
    await expect(body).toBeFocused();
  }
  await body.press('Meta+f');
  await expect(page.locator('#find-query')).toBeFocused();
});

for (const width of [375, 1280]) {
  test(`resume writing after the active match at ${width}px`, async ({ page }) => {
    await page.setViewportSize({ width, height: 720 });
    await openDocument(page);
    const body = page.locator('.tiptap');
    const query = page.getByRole('textbox', { name: '查找', exact: true });
    const edit = page.getByRole('button', { name: '在此编辑' });
    await body.press('ControlOrMeta+f');
    await expect(edit).toBeDisabled();
    await query.fill('Alpha');
    await query.press('Enter');
    await expect(page.getByLabel('查找结果')).toHaveText('2 / 3');
    await query.dispatchEvent('compositionstart');
    await query.press('ControlOrMeta+Enter');
    await expect(query).toBeFocused();
    await query.dispatchEvent('compositionend');
    await expect(page.getByLabel('查找结果')).toHaveText('2 / 3');
    await expect(edit).toBeInViewport();
    if (width < 640) await edit.click();
    else await query.press('ControlOrMeta+Enter');
    await expect(query).toBeHidden();
    await expect(body).toBeFocused();
    await page.keyboard.insertText('补充');
    await expect(body).toHaveText('Alpha alpha补充 Alpha');
    await body.press('ControlOrMeta+z');
    await expect(body).toHaveText('Alpha alpha Alpha');
  });
}

test.describe('narrow find controls', () => {
  test.use({ hasTouch: true, viewport: { width: 320, height: 530 } });
  test('keeps actions visible and names empty replacements as deletions', async ({ page }) => {
    await openDocument(page, { texts: ['Alpha + Alpha'] });
    const body = page.locator('.tiptap');
    await body.press('ControlOrMeta+f');
    const panel = page.getByRole('region', { name: '查找与替换' });
    await page.getByRole('textbox', { name: '查找', exact: true }).fill('Alpha');
    await expect(page.getByRole('button', { name: '删除当前' })).toBeVisible();
    expect(await panel.evaluate(el => el.scrollWidth <= el.clientWidth)).toBe(true);
    await expect(page.getByRole('button', { name: '在此编辑' })).toBeInViewport({ ratio: 1 });
    await page.getByRole('button', { name: '全部删除' }).tap();
    await expect(body).toHaveText(' + ');
    await expect(panel).toContainText('已删除 2 处，可撤销');
    await page.getByRole('button', { name: '关闭查找替换' }).tap();
    await body.press('ControlOrMeta+z');
    await expect(body).toHaveText('Alpha + Alpha');
  });
});

test('search navigates matches and replace-all has a single undo', async ({ page }) => {
  await openDocument(page);
  const body = page.locator('.tiptap');
  const query = page.getByRole('textbox', { name: '查找', exact: true });
  const result = page.getByLabel('查找结果');
  await body.focus();
  await body.press('Meta+f');
  await expect(query).toBeFocused();
  await query.fill('Alpha');
  await expect(result).toHaveText('1 / 3');
  await query.press('Enter');
  await expect(result).toHaveText('2 / 3');
  await query.press('Shift+Enter');
  await expect(result).toHaveText('1 / 3');
  await page.getByRole('checkbox', { name: '区分大小写' }).check();
  await expect(result).toHaveText('1 / 2');
  await page.getByRole('textbox', { name: '替换为' }).fill('Delta');
  const panel = page.getByRole('region', { name: '查找与替换' });
  const height = (await panel.boundingBox())!.height;
  await page.getByRole('button', { name: '全部替换' }).click();
  await expect(panel).toContainText('已替换 2 处，可撤销');
  expect((await panel.boundingBox())!.height).toBe(height);
  await expect(body).toHaveText('Delta alpha Delta');
  await expect(body.locator('p')).toHaveAttribute('data-blockid', firstBlock);
  await page.keyboard.press('Escape');
  await expect(panel).toBeHidden();
  await expect(body).toBeFocused();
  await body.press('ControlOrMeta+z');
  await expect(body).toHaveText('Alpha alpha Alpha');
});

for (const reducedMotion of ['reduce', 'no-preference'] as const) {
  test(`search keeps the controls and the active line visible in long documents with ${reducedMotion} motion`, async ({
    page,
  }) => {
    await page.emulateMedia({ reducedMotion });
    await page.setViewportSize({ width: 375, height: 700 });
    await openDocument(page, {
      texts: ['起点', ...Array.from({ length: 36 }, (_, i) => `第 ${i} 段`), '落点 A', '落点 B'],
    });
    const body = page.locator('.tiptap');
    const query = page.getByRole('textbox', { name: '查找', exact: true });
    await body.focus();
    await body.press('ControlOrMeta+f');
    await query.fill('落点');
    const hit = body.locator('.find-and-replace-result-current');
    expect(await hit.evaluate(el => el.getAnimations().some(a => a.id === 'da-find-arrival'))).toBe(false);
    await query.press('Enter');
    expect(await hit.evaluate(el => el.getAnimations().some(a => a.id === 'da-find-arrival'))).toBe(
      reducedMotion === 'no-preference',
    );
    await expect(query).toBeFocused();
    await expect(query).toBeInViewport();
    await expect(hit).toBeInViewport();
    const panel = (await page.getByRole('region', { name: '查找与替换' }).boundingBox())!;
    expect((await hit.boundingBox())!.y).toBeGreaterThan(panel.y + panel.height);
    await query.press('Escape');
    await expect(body).toBeFocused();
  });
}

test('the host cannot open a writable search panel in a read-only session', async ({ page }) => {
  await openDocument(page, { readOnly: true });
  expect(await page.evaluate(() => window.dontsappReceive({ type: 'openFindReplace', session: 'test' }))).toBe(false);
  await expect(page.getByRole('textbox', { name: '查找', exact: true })).toBeHidden();
});

test('revealing a folded match keeps the next keystroke in the replacement field', async ({ page }) => {
  await page.goto(editorEntry);
  await page.waitForFunction(() => typeof window.dontsappReceive === 'function');
  await page.evaluate(() => {
    const paragraph = (text: string) => ({ type: 'paragraph', content: [{ type: 'text', text }] });
    window.dontsappReceive({
      type: 'open',
      session: 'test',
      content: {
        type: 'doc',
        content: [
          paragraph('alpha'),
          {
            type: 'details',
            content: [
              { type: 'detailsSummary', content: [{ type: 'text', text: '更多' }] },
              { type: 'detailsContent', content: [paragraph('alpha inside')] },
            ],
          },
        ],
      },
    });
    window.dontsappReceive({ type: 'openFindReplace', session: 'test' });
  });
  await page.getByRole('textbox', { name: '查找', exact: true }).fill('alpha');
  await expect(page.getByLabel('查找结果')).toHaveText('1 / 2');
  // Move focus before the next paint, just as a quick Tab after a match would.
  await page.evaluate(async () => {
    document.querySelector<HTMLButtonElement>('#find-next')!.click();
    document.querySelector<HTMLInputElement>('#replace-text')!.focus();
    await new Promise<void>(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve())));
  });
  const replacement = page.getByRole('textbox', { name: '替换为' });
  const folded = page.locator('[data-type="detailsContent"]');
  await expect(replacement).toBeFocused();
  await expect(folded).toBeVisible();
  await page.keyboard.type('beta');
  await expect(replacement).toHaveValue('beta');
  await expect(folded).toHaveText('alpha inside');
  await page.getByRole('button', { name: '替换当前' }).click();
  await expect(folded).toHaveText('beta inside');
  const toggle = page.getByRole('button', { name: '收起折叠块' });
  await expect(toggle).toHaveAttribute('aria-expanded', 'true');
  await toggle.click();
  await expect(folded).toBeHidden();
});

test('opening search from the host focuses the query and uses the editor selection', async ({ page }) => {
  await openDocument(page, { texts: ['Alpha', 'Beta'] });
  const body = page.locator('.tiptap');
  await body
    .locator('p')
    .first()
    .dblclick({ position: { x: 12, y: 12 } });
  await expect.poll(() => page.evaluate(() => getSelection()?.toString())).toBe('Alpha');

  const open = (session: string) =>
    page.evaluate(session => window.dontsappReceive({ type: 'openFindReplace', session }), session);
  const query = page.getByRole('textbox', { name: '查找', exact: true });
  expect(await open('previous')).not.toBe(true);
  await expect(query).toBeHidden();
  expect(await open('test')).toBe(true);
  await expect(query).toBeFocused();
  await expect(query).toHaveValue('Alpha');
  await query.press('Escape');
  await expect(body).toBeFocused();
});

test('host search reads a backwards DOM selection before selectionchange fires', async ({ page }) => {
  await openDocument(page, { texts: ['Alpha Beta'] });
  const opened = await page.locator('.tiptap').evaluate(body => {
    (body as HTMLElement).focus();
    const text = body.querySelector('p')!.firstChild!;
    window.getSelection()!.setBaseAndExtent(text, 10, text, 6);
    return window.dontsappReceive({ type: 'openFindReplace', session: 'test' });
  });
  expect(opened).toBe(true);
  await expect(page.getByRole('textbox', { name: '查找', exact: true })).toHaveValue('Beta');
});

test('outline can reveal a block while preserving selection and document content', async ({ page }) => {
  await page.setViewportSize({ width: 720, height: 320 });
  const texts = Array.from({ length: 30 }, (_, index) => `段落 ${index}`);
  await openDocument(page, { texts });
  const body = page.locator('.tiptap');
  await body.focus();
  const before = await page.evaluate(() => {
    const selection = getSelection();
    return { text: selection?.anchorNode?.textContent, offset: selection?.anchorOffset };
  });
  const target = body.locator('[data-blockid="paragraph-25"]');
  await expect(target).not.toBeInViewport();
  await page.evaluate(() => window.dontsappReceive({ type: 'focusBlock', session: 'test', blockId: 'paragraph-25' }));
  await expect(target).toBeInViewport();
  await expect(body.locator('p')).toHaveText(texts);
  const after = await page.evaluate(() => {
    const selection = getSelection();
    return { text: selection?.anchorNode?.textContent, offset: selection?.anchorOffset };
  });
  expect(after).toEqual(before);
});

for (const reducedMotion of ['no-preference', 'reduce'] as const) {
  test(`block menu movement keeps the caret and indicates the destination with ${reducedMotion} motion`, async ({
    page,
  }) => {
    await page.emulateMedia({ reducedMotion });
    await openDocument(page, { texts: ['First', 'Middle', 'Last'] });
    const body = page.locator('.tiptap');
    const moved = body.locator('[data-blockid="paragraph-1"]');
    const caret = () =>
      page.evaluate(() => {
        const selection = getSelection();
        return [
          selection?.anchorNode?.parentElement?.closest('[data-blockid]')?.getAttribute('data-blockid'),
          selection?.anchorOffset,
        ];
      });
    await moved.click();
    await page.keyboard.press('End');
    const before = await caret();
    expect(before).toEqual(['paragraph-1', 6]);
    await page.locator('#block-menu-toggle').click();
    await page.getByRole('button', { name: '下移块', exact: true }).click();
    await expect(body.locator(':scope > p')).toHaveText(['First', 'Last', 'Middle']);
    await expect(moved).toHaveClass(/block-move-target/);
    await expect(moved).toHaveCSS('outline-style', 'solid');
    await expect(moved).toHaveCSS('animation-name', reducedMotion === 'reduce' ? 'none' : 'block-move-arrival');
    expect(await caret()).toEqual(before);
    await page.keyboard.press('ControlOrMeta+z');
    await expect(body.locator(':scope > p')).toHaveText(['First', 'Middle', 'Last']);
    await expect(body.locator('.block-move-target')).toHaveCount(0);
  });
}

test('title handoff moves focus to the first editable position in the current session', async ({ page }) => {
  await openDocument(page, { texts: ['第一段', '第二段'] });
  const title = page.locator('#focus-test-title');
  await page.evaluate(() => {
    const field = document.createElement('input');
    field.id = 'focus-test-title';
    document.body.prepend(field);
    field.focus();
  });
  const request = (session: string) =>
    page.evaluate(session => window.dontsappReceive({ type: 'focusBody', session }), session);
  expect(await request('previous')).not.toBe(true);
  await expect(title).toBeFocused();
  expect(await request('test')).toBe(true);
  const body = page.locator('.tiptap');
  await expect(body).toBeFocused();
  await page.keyboard.insertText('正文开头：');
  await expect(body.locator('p')).toHaveText(['正文开头：第一段', '第二段']);
  await expect(body.locator('p').first()).toHaveAttribute('data-blockid', firstBlock);
  await title.focus();
  await page.evaluate(() => window.dontsappReceive({ type: 'snapshot', session: 'test', requestId: 1, freeze: true }));
  expect(await request('test')).toBe(false);
  await expect(title).toBeFocused();
});

test('table operations add rows and columns, toggle headers and undo a deletion', async ({ page }) => {
  await openDocument(page);
  await page.locator('.tiptap').focus();
  await page.getByRole('button', { name: '表格', exact: true }).click();
  const table = page.locator('.tiptap table');
  await table.locator('tr').first().locator('th').first().click();
  const toolbar = page.getByRole('group', { name: '表格操作' });
  await expect(table.locator('[data-placeholder]')).toHaveCount(0);
  await expect
    .poll(() =>
      toolbar.evaluate(node => {
        const panel = node.getBoundingClientRect();
        const table = document.querySelector('.tiptap table')!.getBoundingClientRect();
        return panel.bottom <= table.top || panel.top >= table.bottom;
      }),
    )
    .toBe(true);
  await toolbar.getByRole('button', { name: '下方插入行' }).click();
  await expect(table.locator('tr')).toHaveCount(4);
  await toolbar.getByRole('button', { name: '右侧插入列' }).click();
  await expect(table.locator('tr').first().locator('th, td')).toHaveCount(4);
  const more = toolbar.getByText('更多', { exact: true });
  await page.setViewportSize({ width: 360, height: 390 });
  await more.click();
  await expect(toolbar.locator('.table-toolbar-more')).toBeInViewport({ ratio: 1 });
  await expect(toolbar.getByRole('separator')).toHaveCount(1);
  await expect(toolbar.locator('button svg')).toHaveCount(11);
  await page.keyboard.press('Escape');
  await expect(toolbar.locator('.table-toolbar-more')).toBeHidden();
  await more.click();
  await toolbar.getByRole('button', { name: '切换表头行' }).click();
  await expect(table.locator('tr').first().locator('th')).toHaveCount(0);
  await more.click();
  await toolbar.getByRole('button', { name: '删除表格', exact: true }).click();
  await expect(table).toHaveCount(0);
  await page.locator('.tiptap').press('ControlOrMeta+z');
  await expect(table.locator('tr')).toHaveCount(4);
});

test('block actions preserve identity when converting or moving an existing block', async ({ page }) => {
  await openDocument(page, { texts: ['原段落', '第二段'] });
  const body = page.locator('.tiptap');
  await body.getByText('第二段').click();
  const actions = page.getByRole('button', { name: '块操作' });
  await actions.click();
  await page.getByRole('button', { name: '二级标题' }).click();
  const heading = body.getByRole('heading', { name: '第二段', level: 2 });
  await expect(heading).toHaveAttribute('data-blockid', 'paragraph-1');
  await actions.click();
  await page.getByRole('button', { name: '上移块' }).click();
  await expect(body.locator(`[data-blockid="${firstBlock}"], [data-blockid="paragraph-1"]`)).toHaveText([
    '第二段',
    '原段落',
  ]);
  await actions.click();
  await page.getByRole('button', { name: '复制块' }).click();
  await expect(body.getByRole('heading', { name: '第二段', level: 2 })).toHaveCount(2);
  await expect(body.locator('[data-blockid="paragraph-1"]')).toHaveCount(1);
});

for (const [query, label, language] of [
  ['chart', '数据图表', 'dontsapp-chart'],
  ['metrics', '指标卡', 'dontsapp-metrics'],
  ['timeline', '时间线', 'dontsapp-timeline'],
  ['tabs', '分栏视图', 'dontsapp-tabs'],
]) {
  test(`native slash command creates ${language} with its original block identity`, async ({ page }) => {
    await openDocument(page, { texts: [''] });
    const body = page.locator('.tiptap');
    await body.click();
    await page.keyboard.type('/' + query);
    const option = page.getByRole('option', { name: new RegExp(label!) });
    await expect(option).toBeVisible();
    if (query === 'metrics') await page.keyboard.press('Enter');
    else await option.click();
    const block = body.locator(`[data-language="${language}"][data-blockid="${firstBlock}"]`);
    await expect(block).toHaveCount(1);
    expect(JSON.parse((await block.locator('code').textContent()) ?? '')).toEqual(expect.any(Object));
    await body.press('ControlOrMeta+z');
    await expect(body.locator('p').first()).toHaveAttribute('data-blockid', firstBlock);
  });
}

test('the desktop format bar stays on one line across sidebar and inspector widths', async ({ page }) => {
  await openDocument(page);
  const format = page.getByRole('navigation', { name: '正文格式' });
  const controls = format.getByRole('button');
  await expect(controls).toHaveCount(9);
  await expect(format.locator('svg[aria-hidden="true"]')).toHaveCount(9);
  for (const width of [320, 356, 410, 530, 601, 701, 759, 760, 950]) {
    await page.setViewportSize({ width, height: 520 });
    const bounds = await controls.evaluateAll(buttons =>
      buttons.map(button => {
        const { top, left, right, width } = button.getBoundingClientRect();
        return { top, left, right, width };
      }),
    );
    expect(new Set(bounds.map(button => button.top)).size, String(width)).toBe(1);
    expect(
      bounds.every(b => b.width >= 30 && b.left >= 0 && b.right <= width),
      String(width),
    ).toBe(true);
    await expect(format.getByRole('button', { name: '查找与替换' })).toBeInViewport();
  }
});

test('format toggles follow the editor selection and remain usable after a resize', async ({ page }) => {
  await openDocument(page);
  const format = page.getByRole('navigation', { name: '正文格式' });
  const bold = format.getByRole('button', { name: '加粗' });
  const body = page.locator('.tiptap');
  await body.focus();
  await expect(bold).toHaveAttribute('aria-pressed', 'false');
  await bold.locator('svg').click();
  await expect(bold).toHaveAttribute('aria-pressed', 'true');
  await page.keyboard.type('Test');
  await expect(body.locator('strong')).toHaveText('Test');
  await page.setViewportSize({ width: 394, height: 540 });
  await expect(bold).toHaveAttribute('aria-pressed', 'true');
  await body.press('ArrowRight');
  await expect(bold).toHaveAttribute('aria-pressed', 'false');
  const list = format.getByRole('button', { name: '列表' });
  await list.click();
  await expect(list).toHaveAttribute('aria-pressed', 'true');
  await expect(body.locator('ul')).toBeVisible();
  await format.getByRole('button', { name: '块操作' }).press('Enter');
  await expect(page.getByRole('group', { name: '当前块操作' })).toBeVisible();
});

test.describe('touch formatting', () => {
  test.use({ hasTouch: true, viewport: { width: 320, height: 530 } });
  test('icons retain their accessible names and 44px targets', async ({ page }) => {
    await openDocument(page);
    const format = page.getByRole('navigation', { name: '正文格式' });
    const bounds = await format.getByRole('button').evaluateAll(buttons =>
      buttons.map(button => {
        const { width, height, right } = button.getBoundingClientRect();
        return { width, height, right };
      }),
    );
    expect(bounds.length).toBe(9);
    expect(bounds.every(b => b.width >= 44 && b.height >= 44 && b.right <= 320)).toBe(true);
    await format.getByRole('button', { name: '查找与替换' }).tap();
    await expect(page.getByRole('textbox', { name: '查找', exact: true })).toBeFocused();
  });
});

test('a tall table keeps its active row visible when the window is short', async ({ page }) => {
  await openDocument(page);
  await page.locator('.tiptap').focus();
  await page.getByRole('button', { name: '表格', exact: true }).click();
  const table = page.locator('.tiptap table');
  await table.locator('th').first().click();
  const toolbar = page.getByRole('group', { name: '表格操作' });
  for (let row = 0; row < 10; row++) {
    await toolbar.getByRole('button', { name: '下方插入行' }).click();
  }
  await expect(table.locator('tr')).toHaveCount(13);
  await page.setViewportSize({ width: 360, height: 320 });
  const row = table.locator('tr').nth(6);
  await row.evaluate(node => node.scrollIntoView({ block: 'center' }));
  await row.locator('td').first().click();
  await expect(row).toBeInViewport({ ratio: 1 });
  await expect(toolbar).toBeInViewport({ ratio: 1 });
  await expect
    .poll(async () => {
      const [active, bar] = await Promise.all([row.boundingBox(), toolbar.boundingBox()]);
      if (!active || !bar) return false;
      return bar.y + bar.height <= active.y || bar.y >= active.y + active.height;
    })
    .toBe(true);
});

test('macOS Edit menu undoes a structural edit and surrounding typing as separate steps', async ({ page }) => {
  await openDocument(page);
  const body = page.locator('.tiptap');
  await body.focus();
  await page.getByRole('button', { name: '表格', exact: true }).click();
  const header = body.locator('th').first();
  await header.click();
  await page.keyboard.insertText('场景');
  await page.getByRole('button', { name: '下方插入行' }).click();
  await expect(body.locator('tr')).toHaveCount(4);
  await expect(body).toBeFocused();
  await page.keyboard.insertText('一');
  await expect(header).toHaveText('场景一');
  expect(await systemHistory(page, 'undo')).toBe(true);
  await expect(header).toHaveText('场景');
  await expect(body.locator('tr')).toHaveCount(4);
  expect(await systemHistory(page, 'undo')).toBe(true);
  await expect(body.locator('tr')).toHaveCount(3);
  await expect(header).toHaveText('场景');
  expect(await systemHistory(page, 'redo')).toBe(true);
  await expect(body.locator('tr')).toHaveCount(4);
  await expect(body).toBeFocused();
});

test('macOS Edit menu leaves composition and the find query to WebKit', async ({ page }) => {
  await openDocument(page);
  const body = page.locator('.tiptap');
  await body.focus();
  await page.keyboard.insertText('河岸');
  await body.press('Meta+f');
  await expect(page.locator('#find-query')).toBeFocused();
  expect(await systemHistory(page, 'undo')).toBe(false);
  await page.keyboard.press('Escape');
  await body.focus();
  await body.dispatchEvent('compositionstart', { data: '书' });
  expect(await systemHistory(page, 'undo')).toBe(false);
  await expect(body).toContainText('河岸');
  await body.dispatchEvent('compositionend', { data: '书' });
});

for (const cell of ['first', 'last'] as const) {
  test(`narrowing a Mac window keeps the table below the text when editing the ${cell} cell`, async ({ page }) => {
    await page.setViewportSize({ width: 950, height: 754 });
    await openDocument(page, { texts: [...Array.from({ length: 10 }, () => '保存流程和文档的恢复'), ''] });
    const body = page.locator('.tiptap');
    await body.locator('p').last().click();
    await page.getByRole('button', { name: '表格', exact: true }).click();
    const table = body.locator('table');
    const target = cell === 'first' ? table.locator('th').first() : table.locator('td').last();
    await target.click();
    const toolbar = page.getByRole('group', { name: '表格操作' });
    await expect(toolbar).toBeVisible();
    const height = cell === 'first' ? 467 : 390;
    await page.setViewportSize({ width: 530, height });
    await expect
      .poll(
        async () => {
          const [bounds, bar] = await Promise.all([table.boundingBox(), toolbar.boundingBox()]);
          if (!bounds || !bar) return false;
          return bounds.y >= 0 && bar.y >= bounds.y + bounds.height + 6 && bar.y + bar.height <= height - 7;
        },
        { timeout: 2200 },
      )
      .toBe(true);
    await expect(body).toBeFocused();

    const row = cell === 'first' ? table.locator('tr').first() : table.locator('tr').last();
    await toolbar.getByLabel('更多表格操作').click();
    const menu = toolbar.locator('.table-toolbar-more');
    await expect(menu).toBeInViewport({ ratio: 1 });
    await expect
      .poll(async () => {
        const [active, actions] = await Promise.all([row.boundingBox(), menu.boundingBox()]);
        return !!active && !!actions && actions.y + actions.height <= active.y;
      })
      .toBe(true);
    if (cell === 'first') {
      await expect
        .poll(() =>
          menu.evaluate(panel => {
            const { bottom } = panel.getBoundingClientRect();
            return [...panel.querySelectorAll('button')].every(item => {
              const box = item.getBoundingClientRect();
              return box.top >= bottom - 1 || box.bottom <= bottom + 1;
            });
          }),
        )
        .toBe(true);
      expect(await menu.evaluate(panel => panel.scrollHeight > panel.clientHeight)).toBe(true);
      await menu.evaluate(panel => (panel.scrollTop = panel.scrollHeight));
      await expect(menu.getByRole('button', { name: '删除表格', exact: true })).toBeInViewport({ ratio: 1 });
      await page.keyboard.press('Escape');
      await toolbar.getByLabel('更多表格操作').click();
      await expect(menu).toBeVisible();
      expect(await menu.evaluate(panel => panel.scrollTop)).toBe(0);
    }
    await page.keyboard.press('Escape');
    await expect(menu).toBeHidden();

    // A manual scroll away from the table must take priority over the caret.
    await page.evaluate(() => scrollTo(0, 0));
    await expect(table).not.toBeInViewport();
    await page.setViewportSize({ width: 515, height: 360 });
    await expect(toolbar).toBeHidden();
    expect(await page.evaluate(() => scrollY)).toBe(0);
  });
}

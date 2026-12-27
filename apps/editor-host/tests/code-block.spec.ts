import { systemHistory } from './system-history';
import { readFile } from 'node:fs/promises';
import { expect, type Page, test } from '@playwright/test';

const entry =
  process.env.DONTSAPP_EDITOR_FIXTURE ?? new URL('../../flutter_client/assets/editor/index.html', import.meta.url).href;
const blockId = '7c41b335-ff82-488b-b3cc-58aae63ba225';
async function open(page: Page, language: string | null, source: string, readOnly = false) {
  await page.addInitScript(() => {
    Object.defineProperty(window, 'webkit', {
      configurable: true,
      value: {
        messageHandlers: {
          editor: {
            postMessage: (value: string) => {
              document.dispatchEvent(new CustomEvent('test-editor-message', { detail: value }));
            },
          },
        },
      },
    });
    Object.defineProperty(navigator, 'clipboard', {
      configurable: true,
      value: {
        writeText: async (value: string) => {
          document.documentElement.dataset.copied = value;
        },
      },
    });
  });
  await page.goto(entry);
  await page.evaluate(
    ({ language, source, readOnly, blockId }) => {
      document.addEventListener('test-editor-message', event => {
        document.documentElement.dataset.lastMessage = (event as CustomEvent<string>).detail;
      });
      window.dontsappReceive({
        type: 'open',
        session: 'test',
        readOnly,
        content: {
          type: 'doc',
          content: [
            {
              type: 'codeBlock',
              attrs: { blockId, language, widthPercent: 80, alignment: 'center', blockHeight: null },
              content: [{ type: 'text', text: source }],
            },
          ],
        },
      });
    },
    { language, source, readOnly, blockId },
  );
}

test('ordinary documents do not load either optional engine', async ({ page }) => {
  await page.goto(entry);
  await page.evaluate(() =>
    window.dontsappReceive({
      type: 'open',
      session: 'test',
      content: { type: 'doc', content: [{ type: 'paragraph', attrs: { blockId: 'p1' } }] },
    }),
  );
  await expect(page.locator('script[src$="syntax.js"]')).toHaveCount(0);
  await expect(page.locator('script[src$="mermaid.js"]')).toHaveCount(0);
  await expect(page.locator('script[src$="mindmap.js"]')).toHaveCount(0);
});

test('language and highlighter preserve block identity and code, with undo', async ({ page }) => {
  await open(page, 'javascript', 'const hello = 42;');
  const block = page.getByRole('group', { name: '代码块' });
  await expect(block).toHaveAttribute('data-blockid', blockId);
  await expect(block.locator('.hljs-keyword')).toHaveText('const');
  await expect(page.locator('script[src$="mermaid.js"]')).toHaveCount(0);
  await expect(block.locator('select')).toHaveCount(0);
  const languageTrigger = block.getByRole('combobox', { name: '代码语言' });
  await languageTrigger.click();
  const languageMenu = page.getByRole('listbox', { name: '代码语言' });
  await expect(languageMenu).toBeVisible();
  await languageMenu.getByRole('option', { name: 'Python', exact: true }).click();
  await expect(languageMenu).toBeHidden();
  await page.evaluate(() => window.dontsappReceive({ type: 'snapshot', session: 'test', requestId: 3 }));
  const snapshot = await page.evaluate(() => JSON.parse(document.documentElement.dataset.lastMessage!));
  expect(snapshot.content.content[0].attrs).toMatchObject({
    blockId,
    language: 'python',
    widthPercent: 80,
    alignment: 'center',
  });
  expect(snapshot.content.content[0].content[0].text).toBe('const hello = 42;');
  await block.locator('code').click();
  await page.keyboard.press('ControlOrMeta+z');
  await expect(languageTrigger).toHaveAttribute('data-value', 'javascript');
  await expect(languageTrigger).toContainText('JavaScript');
});

test('long code can collapse, wrap, copy and expand without mutation', async ({ page }) => {
  const source = Array.from({ length: 20 }, (_, i) => `line ${i}`).join('\n');
  await open(page, null, source);
  const block = page.getByRole('group', { name: '代码块' });
  await block.getByRole('button', { name: '自动换行' }).click();
  await expect(block.getByRole('button', { name: '自动换行' })).toHaveAttribute('aria-pressed', 'true');
  await block.getByRole('button', { name: '复制代码' }).click();
  await expect(page.locator('html')).toHaveAttribute('data-copied', source);
  await block.getByRole('button', { name: '收起代码' }).click();
  await expect(block.locator('pre')).toBeHidden();
  await block.getByRole('button', { name: '展开代码' }).click();
  await expect(block.locator('code')).toHaveText(source);
});

test('Mermaid uses an isolated image and readonly retains source toggle', async ({ page }) => {
  const remote: string[] = [];
  page.on('request', request => {
    if (/^https?:/.test(request.url())) remote.push(request.url());
  });
  await open(page, 'mermaid', 'flowchart LR\n A[Start] --> B[End]\n click A "https://example.invalid/track"', true);
  const block = page.getByRole('group', { name: '代码块' });
  await expect(block.locator('.native-mermaid-preview img')).toBeVisible({ timeout: 15000 });
  await expect(page.locator('script[src$="mermaid.js"]')).toHaveCount(1);
  expect(remote).toEqual([]);
  await expect(block.getByRole('combobox', { name: '代码语言' })).toBeHidden();
  await block.getByRole('button', { name: '查看源码' }).click();
  await expect(block.locator('code')).toContainText('flowchart LR');
  await block.getByRole('button', { name: '查看图表' }).click();
  await expect(block.locator('.native-mermaid-preview img')).toBeVisible({ timeout: 15000 });
  expect(remote).toEqual([]);
});

test('Mermaid directives cannot enable external images or execute page script', async ({ page }) => {
  const remote: string[] = [];
  page.on('request', request => {
    if (/^https?:/.test(request.url())) remote.push(request.url());
  });
  await open(
    page,
    'mermaid',
    `%%{init: {"securityLevel":"loose", "htmlLabels":true}}%%\nflowchart LR\n A["<img src='https://example.invalid/tracker' onerror='window.pwned=1'>"] --> B[Done]`,
    true,
  );
  const preview = page.locator('.native-mermaid-preview');
  await expect
    .poll(async () => (await preview.locator('img').count()) > 0 || (await preview.textContent())?.includes('无法渲染'))
    .toBeTruthy();
  await page.waitForTimeout(200);
  expect(remote).toEqual([]);
  expect(await page.evaluate(() => Object.hasOwn(window, 'pwned'))).toBe(false);
});

test('code body remains editable and undoable without losing its node identity', async ({ page }) => {
  await open(page, 'javascript', 'const x = 1;');
  const block = page.getByRole('group', { name: '代码块' });
  const code = block.locator('code');
  await code.click();
  await page.keyboard.press(process.platform === 'darwin' ? 'Meta+ArrowRight' : 'End');
  await page.keyboard.insertText(' // note');
  await expect(code).toHaveText('const x = 1; // note');
  await page.keyboard.press('ControlOrMeta+z');
  await expect(code).toHaveText('const x = 1;');
  await expect(block).toHaveAttribute('data-blockid', blockId);
});

test('dontsapp-chart renders interactive SVG/table preview without mermaid or external requests', async ({ page }) => {
  const remote: string[] = [];
  page.on('request', request => {
    if (/^https?:/.test(request.url())) remote.push(request.url());
  });
  const payload = JSON.stringify({
    type: 'bar',
    title: '月度留存对比',
    unit: '%',
    data: [
      { label: '一月', value: 64 },
      { label: '二月', value: 72 },
    ],
  });
  await open(page, 'dontsapp-chart', payload, true);
  const block = page.getByRole('group', { name: '代码块' });
  await expect(block).toHaveAttribute('data-blockid', blockId);
  await expect(block).toHaveAttribute('data-rich', 'true');
  await expect(block.locator('.rich-chart-svg')).toBeVisible();
  await expect(block.locator('.rich-chart-bar').first()).toHaveCSS('fill', 'rgb(21, 95, 196)');
  await expect(block.getByRole('heading', { name: '月度留存对比' })).toBeVisible();
  await expect(page.locator('script[src$="mermaid.js"]')).toHaveCount(0);
  expect(remote).toEqual([]);

  await block.getByRole('button', { name: '数据表' }).click();
  await expect(block.locator('.rich-chart-table')).toBeVisible();
  await expect(block.getByRole('cell', { name: '一月' })).toBeVisible();

  await block.getByRole('button', { name: '查看源码' }).click();
  await expect(block.locator('code')).toContainText('月度留存对比');
  await block.getByRole('button', { name: '查看视图' }).click();
  await expect(block.locator('.rich-chart-svg')).toBeVisible();
  expect(remote).toEqual([]);
});

test('dontsapp-tabs switches panels inside native editor without blocking pointer events', async ({ page }) => {
  const payload = JSON.stringify({
    title: '实施路线',
    tabs: [
      { label: '架构视角', summary: '共享纯 DOM 渲染逻辑。', items: ['零 innerHTML', 'CSP 兼容'] },
      { label: '验证视角', body: '通过 Playwright 端到端检验。' },
    ],
  });
  await open(page, 'dontsapp-tabs', payload, false);
  const block = page.getByRole('group', { name: '代码块' });
  await expect(block.locator('.rich-tab-summary')).toHaveText('共享纯 DOM 渲染逻辑。');
  await block.getByRole('tab', { name: '验证视角' }).click();
  await expect(block.locator('.rich-tab-body')).toHaveText('通过 Playwright 端到端检验。');
});

test('dontsapp-timeline suppresses ProseMirror ordered list markers and preserves dot inset', async ({ page }) => {
  const payload = JSON.stringify({
    title: '阶段里程碑',
    items: [
      { time: 'Phase 1', title: 'Web 与扩展落地', status: 'done' },
      { time: 'Phase 2', title: 'Flutter 与内嵌编辑器', status: 'active' },
    ],
  });
  await open(page, 'dontsapp-timeline', payload, false);
  const block = page.getByRole('group', { name: '代码块' });
  const list = block.locator('.rich-timeline-list');
  await expect(list).toBeVisible();
  await expect(list).toHaveCSS('list-style-type', 'none');
  await expect(block.locator('.rich-timeline-item').first()).toHaveCSS('padding-left', '22px');
});

test('mermaid-render.html rasterizes Chinese multiline flowchart to PNG without external requests', async ({
  page,
}) => {
  const remote: string[] = [];
  const baseUrl = 'https://appassets.androidplatform.net/assets/flutter_assets/assets/editor/';
  // The image decoder reads a local blob URL. Only intercept network requests.
  await page.route(/^https?:\/\//, async route => {
    const url = route.request().url();
    if (url === `${baseUrl}mermaid-render.html`) {
      const body = await readFile(new URL('../../flutter_client/assets/editor/mermaid-render.html', import.meta.url));
      await route.fulfill({ status: 200, contentType: 'text/html; charset=utf-8', body });
      return;
    }
    if (url === `${baseUrl}mermaid.js`) {
      const body = await readFile(new URL('../../flutter_client/assets/editor/mermaid.js', import.meta.url));
      await route.fulfill({ status: 200, contentType: 'application/javascript; charset=utf-8', body });
      return;
    }
    if (/^https?:/.test(url)) remote.push(url);
    await route.abort();
  });

  await page.goto(`${baseUrl}mermaid-render.html`);
  const source = [
    'flowchart TD',
    '  A["1. 市场洞察与人群定位<br/>需求挖掘 / 受众分层"] --> B["2. 选品与定价策略"]',
    '  B --> C["3. 创意策划与物料生产<br/>核心卖点 / 短视频脚本"]',
    '  C -.->|"校准目标人群画像"| A',
  ].join('\n');

  const rendered = await page.evaluate(async src => {
    const fn = (
      window as unknown as {
        dontsappMermaidRenderPng: (
          source: string,
          theme?: 'light' | 'dark',
          pixelRatio?: number,
        ) => Promise<{ pngBase64: string; width: number; height: number }>;
      }
    ).dontsappMermaidRenderPng;
    return fn(src, 'dark', 2);
  }, source);

  expect(rendered.width).toBeGreaterThan(0);
  expect(rendered.height).toBeGreaterThan(0);
  expect(rendered.pngBase64.startsWith('iVBORw0KGgo')).toBe(true);
  expect(rendered.pngBase64.length).toBeGreaterThan(1000);
  expect(remote).toEqual([]);
});

test('code blocks adapt surface, chrome, and syntax highlight colors between light and dark themes', async ({
  page,
}) => {
  await open(page, 'typescript', 'const count: number = 42;\nconst label = "Native";');
  const block = page.getByRole('group', { name: '代码块' });
  const toolbar = block.locator('.native-code-toolbar');
  const languageTrigger = block.getByRole('combobox', { name: '代码语言' });
  await expect(block.locator('.hljs-keyword').first()).toHaveText('const');

  // Light theme: neutral surface with WCAG AA light syntax tokens
  await page.evaluate(() => {
    document.documentElement.dataset.theme = 'light';
  });
  await expect(block).toHaveCSS('background-color', 'rgb(247, 247, 247)');
  await expect(block).toHaveCSS('color', 'rgb(24, 24, 24)');
  await expect(toolbar).toHaveCSS('background-color', 'rgb(240, 240, 240)');
  await expect(languageTrigger).toHaveCSS('background-color', 'rgb(247, 247, 247)');
  await expect(languageTrigger).toHaveCSS('color', 'rgb(24, 24, 24)');
  await expect(block.locator('.hljs-keyword').first()).toHaveCSS('color', 'rgb(121, 63, 160)');
  await expect(block.locator('.hljs-string').first()).toHaveCSS('color', 'rgb(43, 107, 70)');
  await expect(block.locator('.hljs-number').first()).toHaveCSS('color', 'rgb(154, 93, 16)');

  // Dark theme: charcoal surface with pastel syntax tokens
  await page.evaluate(() => {
    document.documentElement.dataset.theme = 'dark';
  });
  await expect(block).toHaveCSS('background-color', 'rgb(16, 16, 16)');
  await expect(block).toHaveCSS('color', 'rgb(237, 237, 237)');
  await expect(toolbar).toHaveCSS('background-color', 'rgb(33, 33, 33)');
  await expect(languageTrigger).toHaveCSS('background-color', 'rgb(16, 16, 16)');
  await expect(languageTrigger).toHaveCSS('color', 'rgb(237, 237, 237)');
  await expect(block.locator('.hljs-keyword').first()).toHaveCSS('color', 'rgb(200, 164, 237)');
  await expect(block.locator('.hljs-string').first()).toHaveCSS('color', 'rgb(124, 196, 160)');
  await expect(block.locator('.hljs-number').first()).toHaveCSS('color', 'rgb(243, 203, 132)');
});

test('dontsapp-mindmap loads mindmap.js on demand, edits node note, switches layout, and expands outline with single undo', async ({
  page,
}) => {
  const remote: string[] = [];
  page.on('request', request => {
    if (/^https?:/.test(request.url())) remote.push(request.url());
  });
  await open(page, 'dontsapp-mindmap', '# 技术复盘\n## 背景\n- 线上现象\n  > 原备注\n## 改进');
  const block = page.getByRole('group', { name: '代码块' });
  await expect(page.locator('script[src$="mindmap.js"]')).toHaveCount(1);
  await expect(block.locator('.da-mm-host .me-root .me-tpc')).toContainText('技术复盘', { timeout: 10000 });
  expect(remote).toEqual([]);

  // Click a branch node, edit its note, and verify persistence in snapshot while keeping block identity
  await block.locator('.da-mm-host .me-tpc', { hasText: '线上现象' }).first().click();
  const noteInput = block.getByRole('textbox', { name: '节点备注' });
  await expect(noteInput).toHaveValue('原备注');
  await noteInput.fill('补充最新监控截图');
  await noteInput.blur();

  await page.evaluate(() => window.dontsappReceive({ type: 'snapshot', session: 'test', requestId: 41 }));
  const afterNote = await page.evaluate(() => JSON.parse(document.documentElement.dataset.lastMessage!));
  expect(afterNote.content.content[0].attrs).toMatchObject({
    blockId,
    language: 'dontsapp-mindmap',
    widthPercent: 80,
    alignment: 'center',
  });
  expect(afterNote.content.content[0].content[0].text).toContain('> 补充最新监控截图');

  // Switch layout to both, confirm frontmatter serialization, and undo cleanly
  await expect(block.getByRole('button', { name: '展开为正文大纲' })).toHaveCount(0);
  const branchOnLeft = () =>
    block.locator('.da-mm-host').evaluate(host => {
      const root = host.querySelector('.me-root .me-tpc')!.getBoundingClientRect();
      return Array.from(host.querySelectorAll('.me-tpc')).some(node => node.getBoundingClientRect().right < root.left);
    });
  await expect.poll(branchOnLeft).toBe(false);
  await block.getByRole('button', { name: '切换思维导图布局' }).click();
  await expect(block.locator('pre')).toBeHidden();
  await expect.poll(branchOnLeft).toBe(true);
  await page.evaluate(() => window.dontsappReceive({ type: 'snapshot', session: 'test', requestId: 42 }));
  const afterLayout = await page.evaluate(() => JSON.parse(document.documentElement.dataset.lastMessage!));
  expect(afterLayout.content.content[0].content[0].text).toContain('layout: both');

  // Undo immediately, while the layout button still owns focus.
  await page.keyboard.press('ControlOrMeta+z');
  await expect.poll(branchOnLeft).toBe(false);
  await expect(block.locator('pre')).toBeHidden();
  await page.keyboard.press('ControlOrMeta+Shift+z');
  await expect.poll(branchOnLeft).toBe(true);
  await block.locator('.da-mm-host').click({ position: { x: 12, y: 12 } });
  await page.keyboard.press('ControlOrMeta+z');
  await page.evaluate(() => window.dontsappReceive({ type: 'snapshot', session: 'test', requestId: 44 }));
  const afterUndo = await page.evaluate(() => JSON.parse(document.documentElement.dataset.lastMessage!));
  expect(afterUndo.content.content[0].content[0].text).not.toContain('layout: both');
  expect(afterUndo.content.content[0].content[0].text).toContain('补充最新监控截图');
  await expect.poll(branchOnLeft).toBe(false);
});

test('mind map fits after a desktop resize and preserves manual zoom', async ({ page }) => {
  await page.setViewportSize({ width: 1100, height: 830 });
  await open(
    page,
    'dontsapp-mindmap',
    '# 漫步路线\n## 水岸\n- 槐树下的长椅\n- 旧水塔\n## 街角\n- 报刊亭\n- 旧书店\n## 下一站\n- 小剧场',
  );
  const block = page.getByRole('group', { name: '代码块' });
  const canvas = block.locator('.da-mm-host');
  const zoom = block.getByRole('button', { name: '重置缩放为 100%' });
  await expect(canvas.locator('.me-tpc')).toHaveCount(9);
  await block.getByRole('button', { name: '切换思维导图布局' }).click();
  const inside = () =>
    canvas.evaluate(host => {
      const area = host.getBoundingClientRect();
      return Array.from(host.querySelectorAll('.me-tpc')).every(node => {
        const box = node.getBoundingClientRect();
        return box.left >= area.left - 1 && box.right <= area.right + 1;
      });
    });
  await expect.poll(inside).toBe(true);
  await page.setViewportSize({ width: 480, height: 610 });
  await expect.poll(inside).toBe(true);
  const fitted = await zoom.innerText();
  await block.getByRole('button', { name: '放大画布' }).click();
  await expect(zoom).not.toHaveText(fitted);
  const manual = await zoom.innerText();
  await page.setViewportSize({ width: 920, height: 660 });
  await expect.poll(() => canvas.evaluate(node => node.clientWidth)).toBeGreaterThan(440);
  await page.evaluate(
    () => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve(true)))),
  );
  await expect(zoom).toHaveText(manual);
  await block.getByRole('button', { name: '适应画布居中' }).click();
  await expect.poll(inside).toBe(true);
});

test('mind map fits a fullscreen dialog, routes menu history and restores focus', async ({ page }) => {
  await page.setViewportSize({ width: 480, height: 650 });
  await open(page, 'dontsapp-mindmap', '# 漫步路线\\n## 水岸\\n- 槐树下的长椅\\n## 街角\\n- 旧书店');
  const fullscreen = page.getByRole('button', { name: '全屏编辑或查看' });
  await fullscreen.click();
  const dialog = page.getByRole('dialog', { name: '全屏思维导图' });
  await expect(dialog.getByRole('button', { name: '关闭全屏思维导图' })).toBeFocused();
  await expect(dialog).not.toHaveCSS('background-color', 'rgba(0, 0, 0, 0)');
  await expect(page.locator('#format')).toBeHidden();
  const trigger = dialog.getByRole('button', { name: '切为双向发散' });
  await trigger.click();
  const toggle = dialog.getByRole('button', { name: '切为向右大纲' });
  await expect(toggle).toBeVisible();
  // A pointer click on the native Mac button can leave focus on the dialog.
  await dialog.focus();
  await expect(dialog).toBeFocused();
  expect(await systemHistory(page, 'undo')).toBe(true);
  await expect(trigger).toBeVisible();
  expect(await systemHistory(page, 'redo')).toBe(true);
  await expect(toggle).toBeVisible();
  await dialog.locator('.me-tpc', { hasText: '旧书店' }).first().click();
  const input = dialog.getByRole('textbox', { name: '节点备注' });
  await input.focus();
  expect(await systemHistory(page, 'undo')).toBe(false);
  await expect(toggle).toBeVisible();
  await input.dispatchEvent('keydown', { key: 'Escape', isComposing: true, keyCode: 229 });
  await expect(dialog).toBeVisible();
  await toggle.focus();
  await page.keyboard.press('Escape');
  await expect(dialog).toHaveCount(0);
  await expect(fullscreen).toBeFocused();
  await expect(page.getByRole('button', { name: '切换思维导图布局' })).toHaveText('双向发散');
});

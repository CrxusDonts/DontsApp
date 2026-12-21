import { expect, test, type Page } from '@playwright/test';

const entry = new URL('../../flutter_client/assets/editor/index.html', import.meta.url).href;
const targetDocument = '4f9bdb07-007b-4986-b6bb-04f3c5f7e98c';
const targetBlock = '目标/段落?一';

async function openFixture(page: Page, blockLinksEnabled: boolean) {
  const events: Record<string, unknown>[] = [];
  await page.exposeFunction('recordBlockEvent', (json: string) => events.push(JSON.parse(json)));
  await page.addInitScript(() => {
    Object.defineProperty(window, 'webkit', {
      configurable: true,
      value: {
        messageHandlers: {
          editor: {
            postMessage: (json: string) =>
              (window as unknown as { recordBlockEvent: (json: string) => void }).recordBlockEvent(json),
          },
        },
      },
    });
  });
  await page.goto(entry);
  await page.evaluate(
    ({ targetDocument, targetBlock, blockLinksEnabled }) =>
      window.dontsappReceive({
        type: 'open',
        session: 'block-link-test',
        blockLinksEnabled,
        content: {
          type: 'doc',
          content: [
            {
              type: 'paragraph',
              attrs: { blockId: 'source' },
              content: [
                { type: 'text', text: '阅读 ' },
                {
                  type: 'internalLink',
                  attrs: { targetDocumentId: targetDocument, targetBlockId: targetBlock, label: '参考段落' },
                },
              ],
            },
            ...Array.from({ length: 25 }, (_, index) => ({
              type: 'paragraph',
              attrs: { blockId: `filler-${index}` },
              content: [{ type: 'text', text: '前面的正文' }],
            })),
            { type: 'paragraph', attrs: { blockId: targetBlock }, content: [{ type: 'text', text: '定位到我' }] },
          ],
        },
      }),
    { targetDocument, targetBlock, blockLinksEnabled },
  );
  return (type: string) => events.filter(event => event.type === type);
}

test('block menu copies the selected block through the native host', async ({ page }) => {
  const events = await openFixture(page, true);
  await page.locator('[data-blockid="source"]').click({ position: { x: 1, y: 8 } });
  await page.locator('#block-menu-toggle').click();
  await page.getByRole('button', { name: '复制块链接', exact: true }).click();
  await expect.poll(() => events('copyBlockLink')).toEqual([expect.objectContaining({ blockId: 'source' })]);
  await expect(page.locator('#block-menu-toggle')).toBeFocused();
  await expect(page.locator('[data-blockid="source"]')).toHaveText('阅读 参考段落');
});

test('copy block link is unavailable outside document editors', async ({ page }) => {
  await openFixture(page, false);
  await page.locator('[data-blockid="source"]').click({ position: { x: 1, y: 8 } });
  await page.locator('#block-menu-toggle').click();
  await expect(page.getByRole('button', { name: '复制块链接', exact: true })).toHaveCount(0);
});

test('a normal click opens an internal block reference and highlighting preserves the document', async ({ page }) => {
  const events = await openFixture(page, true);
  const referenceLink = page.getByRole('link', { name: '参考段落' });
  await expect(referenceLink).toHaveCSS('cursor', 'pointer');
  await referenceLink.click();
  await expect
    .poll(() => events('openInternalLink'))
    .toEqual([
      expect.objectContaining({
        documentId: targetDocument,
        blockId: targetBlock,
      }),
    ]);
  const target = page.getByText('定位到我', { exact: true });
  await expect(target).not.toBeInViewport();
  const focus = (blockId: string) =>
    page.evaluate(
      blockId =>
        window.dontsappReceive({
          type: 'focusBlock',
          session: 'block-link-test',
          blockId,
          highlight: true,
        }),
      blockId,
    );
  await focus(targetBlock);
  await expect(target).toBeInViewport();
  await expect(target).toHaveClass(/block-target-flash/);
  await expect(target).not.toHaveClass(/block-target-flash/);
  await focus('已删除');
  await expect.poll(() => events('blockTargetMissing')).toEqual([expect.objectContaining({ blockId: '已删除' })]);
  expect(events('changed')).toEqual([]);
});

test('a read-only document follows ordinary block links inside the native preview', async ({ page }) => {
  const events = await openFixture(page, false);
  const origin = 'https://kb.example.test';
  const links = [
    { text: '相对', href: `/documents/${targetDocument}?block=alpha` },
    { text: '同源', href: `${origin}/documents/${targetDocument}#block-beta` },
    { text: '外部', href: `https://other.example.test/documents/${targetDocument}` },
  ];
  await page.evaluate(
    ({ origin, links }) =>
      window.dontsappReceive({
        type: 'open',
        session: 'preview',
        origin,
        readOnly: true,
        documentLinksEnabled: true,
        content: {
          type: 'doc',
          content: links.map(({ href, text }, i) => ({
            type: 'paragraph',
            attrs: { blockId: 'p' + i },
            content: [{ type: 'text', text, marks: [{ type: 'link', attrs: { href } }] }],
          })),
        },
      }),
    { origin, links },
  );
  for (const { text } of links) await page.getByRole('link', { name: text }).click();
  await expect
    .poll(() => events('openInternalLink'))
    .toMatchObject([
      { documentId: targetDocument, blockId: 'alpha' },
      { documentId: targetDocument, blockId: 'beta' },
    ]);
  await expect.poll(() => events('openLink')).toMatchObject([{ href: links[2]!.href }]);
});

test('focusBlock smooth-scrolls headings without scroll-spy bounce, respects reduced motion, and ignores non-headings', async ({
  page,
}) => {
  await page.setViewportSize({ width: 720, height: 360 });
  const events = await openFixture(page, true);
  await page.evaluate(() =>
    window.dontsappReceive({
      type: 'open',
      session: 'outline-scroll-test',
      content: {
        type: 'doc',
        content: [
          { type: 'heading', attrs: { blockId: 'h-top', level: 1 }, content: [{ type: 'text', text: '顶部章节' }] },
          ...Array.from({ length: 18 }, (_, index) => ({
            type: 'paragraph',
            attrs: { blockId: `p-a-${index}` },
            content: [{ type: 'text', text: '用于撑开滚动高度的第一段占位段落。' }],
          })),
          { type: 'heading', attrs: { blockId: 'h-mid', level: 2 }, content: [{ type: 'text', text: '中间章节' }] },
          ...Array.from({ length: 18 }, (_, index) => ({
            type: 'paragraph',
            attrs: { blockId: `p-b-${index}` },
            content: [{ type: 'text', text: '用于撑开滚动高度的第二段占位段落。' }],
          })),
          { type: 'heading', attrs: { blockId: 'h-bottom', level: 2 }, content: [{ type: 'text', text: '底部章节' }] },
        ],
      },
    }),
  );

  await expect.poll(() => events('activeHeading').at(-1)).toMatchObject({ blockId: 'h-top' });

  const recordedBehaviors: (string | undefined)[] = [];
  await page.exposeFunction('recordScrollBehavior', (behavior: string | undefined) => recordedBehaviors.push(behavior));
  await page.evaluate(() => {
    const original = Element.prototype.scrollIntoView;
    Element.prototype.scrollIntoView = function (arg?: boolean | ScrollIntoViewOptions) {
      const behavior = typeof arg === 'object' && arg !== null ? arg.behavior : undefined;
      (window as unknown as { recordScrollBehavior: (b: string | undefined) => void }).recordScrollBehavior(behavior);
      return original.call(this, arg);
    };
  });

  await page.emulateMedia({ reducedMotion: 'no-preference' });
  const beforeJumpCount = events('activeHeading').length;
  await page.evaluate(() =>
    window.dontsappReceive({
      type: 'focusBlock',
      session: 'outline-scroll-test',
      blockId: 'h-bottom',
      highlight: true,
    }),
  );
  await expect.poll(() => recordedBehaviors.at(-1)).toBe('smooth');
  await expect(page.locator('[data-blockid="h-bottom"]')).toBeInViewport();
  // Smooth scroll passing h-mid must not bounce activeHeading back to h-top or h-mid.
  const emittedDuringJump = events('activeHeading')
    .slice(beforeJumpCount)
    .map(event => event.blockId);
  expect(emittedDuringJump).toEqual(['h-bottom']);

  // Focusing a non-heading paragraph without highlight must not emit it as an active heading.
  const beforeParagraphCount = events('activeHeading').length;
  await page.evaluate(() =>
    window.dontsappReceive({
      type: 'focusBlock',
      session: 'outline-scroll-test',
      blockId: 'p-b-5',
      highlight: false,
    }),
  );
  await page.waitForTimeout(60);
  expect(
    events('activeHeading')
      .slice(beforeParagraphCount)
      .some(event => event.blockId === 'p-b-5'),
  ).toBe(false);

  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.evaluate(() =>
    window.dontsappReceive({
      type: 'focusBlock',
      session: 'outline-scroll-test',
      blockId: 'h-top',
      highlight: false,
    }),
  );
  await expect.poll(() => recordedBehaviors.at(-1)).toBe('auto');
  await expect.poll(() => events('activeHeading').at(-1)).toMatchObject({ blockId: 'h-top' });
});

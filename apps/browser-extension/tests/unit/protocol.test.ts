import { readFileSync } from 'node:fs';
import { expect, it } from 'vitest';
import { CaptureQueue } from '../../src/capture-queue';
import { parseMessage } from '../../src/messages';
import { toCaptureInput } from '../../src/page-metadata';
import { ExtensionSessionStore } from '../../src/session-store';
import { area, locks } from '../support/storage';

it('does not adopt legacy extension sessions or queued requests into the Java account', async () => {
  const local = area();
  local.data.session = { version: 1, origin: 'https://kb.example', state: 'active', refreshToken: 'legacy-sensitive' };
  local.data.captureQueue = { version: 1, epoch: 0, jobs: [{ id: 'legacy-job' }] };
  const store = new ExtensionSessionStore(local, locks());
  expect(await store.read()).toBeNull();
  const queue = new CaptureQueue(local, locks());
  expect(await queue.pendingCount()).toBe(0);
  expect(local.data.session).toMatchObject({ refreshToken: 'legacy-sensitive' });
  expect(local.data.captureQueue).toMatchObject({ jobs: [{ id: 'legacy-job' }] });
});

it('assembles v2 clientSnapshot with entry/tags and never sends removed v1 fields', () => {
  const value = toCaptureInput(
    {
      url: 'https://example.com/article',
      title: '真实页面标题',
      description: '摘要',
      siteName: '站点',
      author: '作者',
      coverImageUrl: 'https://example.com/cover.png',
      readableMarkdown: '# 真实页面标题\n\n正文段落',
      selection: '摘录',
    },
    { entry: '追记', tags: ['标签A'] },
    crypto.randomUUID(),
  );
  expect(value).toMatchObject({
    rawText: '摘录',
    sourceUrl: 'https://example.com/article',
    entry: '追记',
    tags: ['标签A'],
    clientSnapshot: {
      title: '真实页面标题',
      description: '摘要',
      siteName: '站点',
      author: '作者',
      coverImageUrl: 'https://example.com/cover.png',
      readableMarkdown: '# 真实页面标题\n\n正文段落',
    },
  });
  for (const retired of ['source', 'note', 'userTitle', 'browserPreview']) {
    expect(value).not.toHaveProperty(retired);
  }
});

function readOpenApiLimits(schemaName: string): Record<string, { maxLength?: number; maxItems?: number }> {
  const yaml = readFileSync(new URL('../../../../packages/api-client/backend-openapi.yaml', import.meta.url), 'utf8');
  const lines = yaml.split(/\r?\n/);
  const start = lines.findIndex(line => line === `    ${schemaName}:`);
  expect(start).toBeGreaterThan(-1);
  const limits: Record<string, { maxLength?: number; maxItems?: number }> = {};
  let currentField: string | undefined;
  let inItems = false;
  for (let i = start + 1; i < lines.length; i += 1) {
    const line = lines[i]!;
    if (/^ {4}[A-Za-z0-9_]+:/.test(line)) break;
    const field = /^ {8}([A-Za-z0-9_]+):$/.exec(line);
    if (field) {
      currentField = field[1];
      inItems = false;
      limits[currentField!] = {};
      continue;
    }
    if (/^ {10}items:$/.test(line)) {
      inItems = true;
      continue;
    }
    const maxLen = /^ {10}maxLength: (\d+)$/.exec(line);
    if (maxLen && currentField && !inItems) limits[currentField]!.maxLength = Number(maxLen[1]);
    const maxItems = /^ {10}maxItems: (\d+)$/.exec(line);
    if (maxItems && currentField) limits[currentField]!.maxItems = Number(maxItems[1]);
  }
  return limits;
}

it('keeps extension capture and snapshot field bounds within authoritative OpenAPI limits', () => {
  const captureLimits = readOpenApiLimits('CaptureCreateRequest');
  const snapshotLimits = readOpenApiLimits('ClientSnapshotRequest');

  const input = toCaptureInput(
    {
      url: `https://example.com/${'a'.repeat(4000)}`,
      title: '标'.repeat(500),
      description: '述'.repeat(2500),
      siteName: '站'.repeat(300),
      author: '作'.repeat(300),
      coverImageUrl: `https://example.com/${'c'.repeat(4000)}`,
      readableMarkdown: '文'.repeat(120_000),
      selection: '选'.repeat(20_000),
    },
    { entry: '追'.repeat(10_000), tags: Array.from({ length: 20 }, (_, i) => `t${i}`.padEnd(50, 'x')) },
    crypto.randomUUID(),
  );

  expect([...input.rawText!].length).toBeLessThanOrEqual(captureLimits.rawText!.maxLength!);
  expect([...input.sourceUrl!].length).toBeLessThanOrEqual(captureLimits.sourceUrl!.maxLength!);
  expect([...input.entry!].length).toBeLessThanOrEqual(captureLimits.entry!.maxLength!);
  expect(input.tags!.length).toBeLessThanOrEqual(captureLimits.tags!.maxItems!);
  expect([...input.clientSnapshot!.title!].length).toBeLessThanOrEqual(snapshotLimits.title!.maxLength!);
  expect([...input.clientSnapshot!.description!].length).toBeLessThanOrEqual(snapshotLimits.description!.maxLength!);
  expect([...input.clientSnapshot!.siteName!].length).toBeLessThanOrEqual(snapshotLimits.siteName!.maxLength!);
  expect([...input.clientSnapshot!.author!].length).toBeLessThanOrEqual(snapshotLimits.author!.maxLength!);
  expect(input.clientSnapshot!.readableMarkdown!.length).toBeLessThanOrEqual(
    snapshotLimits.readableMarkdown!.maxLength!,
  );

  const expected = { server: 'https://kb.example', identity: { id: 'u', email: 'a@b.test' } };
  expect(parseMessage({ type: 'CAPTURE_CURRENT_PAGE', input, expected })).not.toBeNull();
  expect(
    parseMessage({
      type: 'CAPTURE_CURRENT_PAGE',
      input: { ...input, rawText: 'x'.repeat(captureLimits.rawText!.maxLength! + 1) },
      expected,
    }),
  ).toBeNull();
  expect(
    parseMessage({
      type: 'CAPTURE_CURRENT_PAGE',
      input: { ...input, entry: 'x'.repeat(captureLimits.entry!.maxLength! + 1) },
      expected,
    }),
  ).toBeNull();
  expect(
    parseMessage({
      type: 'CAPTURE_CURRENT_PAGE',
      input: { ...input, tags: Array.from({ length: captureLimits.tags!.maxItems! + 1 }, (_, i) => `t${i}`) },
      expected,
    }),
  ).toBeNull();
});

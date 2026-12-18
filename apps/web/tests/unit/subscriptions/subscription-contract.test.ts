import { describe, expect, it } from 'vitest';
import type { SubscriptionDetail, SubscriptionEntry } from '../../../src/features/subscriptions/subscription-api';
import { parseSubscriptionSearch } from '../../../src/features/subscriptions/subscription-location';
import {
  estimateReadingMinutes,
  leadingMarkdownExcerpt,
  needsSubscriptionExcerpt,
  normalizeSubscriptionInputUrl,
  safeSubscriptionLink,
  selectedMarkdownExcerpt,
  splitMarkdownParagraphs,
  validSubscriptionExcerpt,
} from '../../../src/features/subscriptions/subscription-reading-session';
import { mergeEntryFields, partitionTimeline } from '../../../src/features/subscriptions/subscription-timeline';

const sourceId = '47000000-0000-4000-8000-000000000100';
const groupId = '47000000-0000-4000-8000-000000000200';

const entry: SubscriptionEntry = {
  id: '47000000-0000-4000-8000-000000000001',
  sourceId,
  sourceTitle: '工程手记',
  title: '一次请求为什么执行了两遍？',
  author: null,
  url: 'https://journal.example.test/a',
  publishedAt: null,
  discoveredAt: '2026-12-13T02:00:00Z',
  preview: '',
  contentKind: 'body',
  read: false,
  starred: false,
  captureId: null,
  captureTrashed: false,
};

describe('subscription reader contracts', () => {
  it('normalizes source and group scopes to mutually exclusive UUIDs', () => {
    expect(parseSubscriptionSearch({ view: 'all', sourceId, groupId, archived: 'true', entry: entry.id })).toEqual({
      view: 'all',
      sourceId,
      archived: true,
      entry: entry.id,
    });
    expect(parseSubscriptionSearch({ view: 'old', sourceId: '/x', groupId, archived: 'false', entry: false })).toEqual({
      view: 'unread',
      groupId,
    });
  });

  it('accepts only absolute external HTTP(S) links without credentials', () => {
    const origin = 'https://notes.example.test';
    expect(safeSubscriptionLink(entry.url, origin)).toBe(entry.url);
    expect(safeSubscriptionLink('javascript:alert(1)', origin)).toBeUndefined();
    expect(safeSubscriptionLink('//journal.example.test/a', origin)).toBeUndefined();
    expect(safeSubscriptionLink('https://name:password@journal.example.test/a', origin)).toBeUndefined();
    expect(safeSubscriptionLink(origin + '/documents/1', origin)).toBeUndefined();
  });

  it('uses the Java snapshot and excerpt limits and requires a nonempty contiguous excerpt', () => {
    const detail: SubscriptionDetail = {
      entry,
      version: entry.id,
      markdown: '',
      contentKind: 'summary',
      extractedMarkdown: null,
    };
    expect(needsSubscriptionExcerpt('😀'.repeat(20_001), 'feed', detail)).toBe(true);
    expect(needsSubscriptionExcerpt('😀'.repeat(20_000), 'feed', detail)).toBe(false);
    expect(needsSubscriptionExcerpt('😀'.repeat(10001), 'extracted', detail)).toBe(false);
    expect(
      needsSubscriptionExcerpt('字'.repeat(20_001), 'feed', {
        ...detail,
        contentKind: 'body',
        entry: { ...entry, url: null },
      }),
    ).toBe(true);
    expect(needsSubscriptionExcerpt('字'.repeat(120_000), 'feed', { ...detail, contentKind: 'body' })).toBe(false);
    expect(validSubscriptionExcerpt('前第一段。后', '第一段。')).toBe(true);
    expect(validSubscriptionExcerpt('前第一段。后', '第一段后')).toBe(false);
    expect(validSubscriptionExcerpt('  ', '  ')).toBe(false);
    expect(selectedMarkdownExcerpt('甲\r\n乙\n丙', 1, 4)).toBe('\r\n乙\n');
  });

  it('holds arriving rows even when Java Instant has fractional seconds and deduplicates page overlap', () => {
    const arrival = { ...entry, id: groupId, discoveredAt: '2026-12-13T02:00:00.000001Z' };
    expect(partitionTimeline([arrival, entry, arrival], '2026-12-13T02:00:00', new Set())).toEqual({
      visible: [entry],
      arrivals: [arrival],
    });
    expect(partitionTimeline([arrival, entry], '2026-12-13T02:00:00', new Set([arrival.id]))).toEqual({
      visible: [arrival, entry],
      arrivals: [],
    });
  });

  it('keeps an independently confirmed receipt when a late read confirmation arrives', () => {
    expect(mergeEntryFields({ ...entry, captureId: groupId }, { ...entry, read: true }, ['read'])).toMatchObject({
      captureId: groupId,
      read: true,
    });
  });

  it('normalizes bare domain input URLs, parses search queries, and builds paragraph excerpt helpers', () => {
    expect(normalizeSubscriptionInputUrl('example.org/blog', 'https://notes.example.test')).toBe(
      'https://example.org/blog',
    );
    expect(normalizeSubscriptionInputUrl('ftp://example.org', 'https://notes.example.test')).toBeUndefined();
    expect(parseSubscriptionSearch({ view: 'all', q: '  postgres  ' })).toEqual({ view: 'all', q: 'postgres' });

    expect(estimateReadingMinutes('字'.repeat(640))).toBe(2);

    const md = '第一段内容。\n\n第二段内容。\n\n第三段内容。';
    const slices = splitMarkdownParagraphs(md);
    expect(slices).toHaveLength(3);
    expect(md.slice(slices[0]!.start, slices[1]!.end)).toBe('第一段内容。\n\n第二段内容。');
    expect(leadingMarkdownExcerpt('甲'.repeat(100), 20)).toBe('甲'.repeat(20));
  });
});

import type { CaptureInput, ClientSnapshotInput } from '@dontsapp/sdk';
import { type PageMetadata, readPageMetadata } from './dom-extractor';

export type { PageMetadata };
export { readPageMetadata };

interface CaptureInputOptions {
  entry?: string;
  tags?: string[];
  title?: string;
}

export function isSafeHttpUrl(raw: string | null | undefined, base?: string): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  try {
    const parsed = base ? new URL(trimmed, base) : new URL(trimmed);
    if (
      !['http:', 'https:'].includes(parsed.protocol) ||
      parsed.username ||
      parsed.password ||
      !parsed.hostname ||
      /[\s\u0000-\u001F\u007F]/u.test(parsed.href) ||
      parsed.href.length > 4096 ||
      [...parsed.href].length > 4096
    )
      return null;
    return parsed.href;
  } catch {
    return null;
  }
}

function stripInvalidChars(text: string): string {
  return text.replace(/[\u0000\uD800-\uDFFF]/gu, '');
}

function clampCodePoints(text: string | null | undefined, limit: number): string | null {
  if (!text) return null;
  const trimmed = stripInvalidChars(text).trim();
  if (!trimmed) return null;
  const chars = [...trimmed];
  return chars.length <= limit ? trimmed : chars.slice(0, limit).join('').trim() || null;
}

function clampMarkdown(text: string | null | undefined, limit = 100_000): string | null {
  if (!text) return null;
  const trimmed = stripInvalidChars(text).trim();
  if (!trimmed) return null;
  if (trimmed.length <= limit) return trimmed;
  let end = limit;
  const last = trimmed.charCodeAt(end - 1);
  if (last >= 0xd800 && last <= 0xdbff) end -= 1;
  return trimmed.slice(0, end).trimEnd() || null;
}

function normalizeTagToken(raw: string): string | null {
  const trimmed = raw.trim();
  if (!trimmed) return null;
  const tag = trimmed.replace(/^#+/u, '').trim();
  if (!tag || [...tag].length > 50 || /[\s\u0000-\u001F\u007F\uD800-\uDFFF]/u.test(tag)) {
    throw new Error('INVALID_TAG');
  }
  return tag;
}

export function parseTagsText(raw: string): string[] {
  return normalizeTags(raw.split(/[\s,，]+/).filter(part => part.trim().length > 0));
}

function normalizeTags(rawTags: string[] | undefined): string[] {
  if (!rawTags?.length) return [];
  const deduped: string[] = [];
  const seen = new Set<string>();
  for (const raw of rawTags) {
    const tag = normalizeTagToken(raw);
    if (!tag) continue;
    const lower = tag.toLowerCase();
    if (seen.has(lower)) continue;
    seen.add(lower);
    deduped.push(tag);
    if (deduped.length > 20) throw new Error('TOO_MANY_TAGS');
  }
  return deduped;
}

export function toCaptureInput(
  page: PageMetadata,
  entryOrOptions: string | CaptureInputOptions,
  clientOperationId: string,
): CaptureInput {
  if (!isSafeHttpUrl(page.url)) throw new Error('PAGE_UNAVAILABLE');
  const rawSelection = page.selection ? stripInvalidChars(page.selection) : '';
  if ([...rawSelection].length > 20000) throw new Error('SELECTION_TOO_LONG');

  const options: CaptureInputOptions =
    typeof entryOrOptions === 'string' ? { entry: entryOrOptions } : (entryOrOptions ?? {});
  const trimmedEntry = options.entry ? stripInvalidChars(options.entry).trim() : undefined;
  if (trimmedEntry && [...trimmedEntry].length > 10000) throw new Error('ENTRY_TOO_LONG');
  const customTitle = clampCodePoints(options.title, 300);
  const tags = normalizeTags(options.tags);

  const snapshotTitle = clampCodePoints(page.title, 300);
  const snapshotDescription = clampCodePoints(page.description, 2000);
  const snapshotSiteName = clampCodePoints(page.siteName, 200);
  const snapshotAuthor = clampCodePoints(page.author, 200);
  const snapshotCover = isSafeHttpUrl(page.coverImageUrl, page.url);
  const snapshotMarkdown = clampMarkdown(page.readableMarkdown, 100_000);

  const clientSnapshot: ClientSnapshotInput = {
    ...(snapshotTitle ? { title: snapshotTitle } : {}),
    ...(snapshotDescription ? { description: snapshotDescription } : {}),
    ...(snapshotSiteName ? { siteName: snapshotSiteName } : {}),
    ...(snapshotAuthor ? { author: snapshotAuthor } : {}),
    ...(snapshotCover ? { coverImageUrl: snapshotCover } : {}),
    ...(snapshotMarkdown ? { readableMarkdown: snapshotMarkdown } : {}),
  };

  return {
    clientOperationId,
    sourceUrl: page.url,
    rawText: rawSelection,
    ...(customTitle ? { title: customTitle } : {}),
    ...(trimmedEntry ? { entry: trimmedEntry } : {}),
    ...(tags.length > 0 ? { tags } : {}),
    ...(Object.keys(clientSnapshot).length > 0 ? { clientSnapshot } : {}),
  };
}

/** 仅从弹窗激活或用户明确触发的选区菜单调用。 */
export async function readTabMetadata(tabId: number, frameId?: number) {
  const results = await chrome.scripting.executeScript({
    target: { tabId, ...(frameId !== undefined ? { frameIds: [frameId] } : {}) },
    func: readPageMetadata,
  });
  const page = results[0]?.result;
  if (!page) throw new Error('PAGE_UNAVAILABLE');
  return page;
}

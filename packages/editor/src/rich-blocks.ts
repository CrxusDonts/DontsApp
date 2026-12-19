import {
  isPlainObject,
  parseChartBlock,
  parseMetricsBlock,
  parseTabsBlock,
  parseTimelineBlock,
} from './rich-blocks/json-blocks';
import { parseMindMapMarkdown } from './rich-blocks/mindmap-markdown';
import {
  isDontsAppRichBlockLanguage,
  normalizeRichBlockLanguage,
  type ParsedRichBlock,
  type ParseMindMapOptions,
} from './rich-blocks/types';

export * from './rich-blocks/chart-geometry';
export * from './rich-blocks/mindmap-markdown';
export * from './rich-blocks/types';

export function parseRichBlock(lang: string, source: string, options?: ParseMindMapOptions): ParsedRichBlock {
  const normalizedLang = normalizeRichBlockLanguage(lang);
  if (!isDontsAppRichBlockLanguage(normalizedLang)) {
    return { ok: false, language: normalizedLang, error: '不支持的可视化块语言' };
  }

  if (normalizedLang === 'dontsapp-mindmap') {
    const parsedMindMap = parseMindMapMarkdown(source, options);
    if (!parsedMindMap.ok) {
      return {
        ok: false,
        language: normalizedLang,
        error: parsedMindMap.error,
        ...(parsedMindMap.pending ? { pending: true } : {}),
      };
    }
    return {
      ok: true,
      language: 'dontsapp-mindmap',
      data: parsedMindMap.data,
    };
  }

  const trimmed = source.trim();
  if (!trimmed) {
    return { ok: false, language: normalizedLang, error: '内容为空，请输入 JSON 数据' };
  }

  let parsed: unknown;
  try {
    parsed = JSON.parse(trimmed);
  } catch {
    return { ok: false, language: normalizedLang, error: 'JSON 语法无效，无法解析' };
  }

  if (!isPlainObject(parsed)) {
    return { ok: false, language: normalizedLang, error: '根节点必须是 JSON 对象' };
  }

  switch (normalizedLang) {
    case 'dontsapp-chart':
      return parseChartBlock(parsed);
    case 'dontsapp-metrics':
      return parseMetricsBlock(parsed);
    case 'dontsapp-timeline':
      return parseTimelineBlock(parsed);
    case 'dontsapp-tabs':
      return parseTabsBlock(parsed);
  }
}

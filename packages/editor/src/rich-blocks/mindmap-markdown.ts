import {
  MINDMAP_MAX_BYTES,
  MINDMAP_MAX_DEPTH,
  MINDMAP_MAX_NODES,
  MINDMAP_MAX_NOTE_LENGTH,
  MINDMAP_MAX_TEXT_LENGTH,
  type MindMapBlockData,
  type MindMapLayout,
  type MindMapNode,
  type ParseMindMapOptions,
  type ParseMindMapResult,
} from './types';

function sanitizeMindMapText(raw: string): string {
  const collapsed = raw.replace(/\s+/g, ' ').trim();
  if (!collapsed) return '';
  return collapsed.length > MINDMAP_MAX_TEXT_LENGTH ? collapsed.slice(0, MINDMAP_MAX_TEXT_LENGTH) : collapsed;
}

function sanitizeMindMapNote(lines: string[]): string | undefined {
  let start = 0;
  let end = lines.length;
  while (start < end && lines[start]!.trim() === '') start += 1;
  while (end > start && lines[end - 1]!.trim() === '') end -= 1;
  if (start >= end) return undefined;
  const joined = lines
    .slice(start, end)
    .map(line => line.trimEnd())
    .join('\n')
    .trim();
  if (!joined) return undefined;
  return joined.length > MINDMAP_MAX_NOTE_LENGTH ? joined.slice(0, MINDMAP_MAX_NOTE_LENGTH) : joined;
}

function measureIndent(prefix: string): number {
  let width = 0;
  for (const ch of prefix) {
    width += ch === '\t' ? 2 : 1;
  }
  return width;
}

function utf8ByteLength(value: string): number {
  return new TextEncoder().encode(value).length;
}

export function mindMapBranchSide(layout: MindMapLayout, index: number, total: number): 'left' | 'right' {
  if (layout === 'right') return 'right';
  if (layout === 'left') return 'left';
  if (total <= 1) return 'right';
  return index < Math.ceil(total / 2) ? 'right' : 'left';
}

interface RawMindMapNode {
  text: string;
  noteLines: string[];
  children: RawMindMapNode[];
  headingLevel?: number;
}

function isStandaloneHtmlComment(trimmed: string): boolean {
  return /^<!--[\s\S]*-->$/.test(trimmed);
}

function isIncompleteStreamingTail(line: string): boolean {
  const trimmed = line.trim();
  if (!trimmed) return true;
  if (/^#{1,6}$/.test(trimmed)) return true;
  if (/^(?:[-*+]|\d+\.?)$/.test(trimmed)) return true;
  if (/^>$/.test(trimmed)) return true;
  return false;
}

export function parseMindMapMarkdown(source: string, options?: ParseMindMapOptions): ParseMindMapResult {
  const streaming = Boolean(options?.streaming);
  if (utf8ByteLength(source) > MINDMAP_MAX_BYTES) {
    return { ok: false, error: '思维导图源码超过 64 KiB 上限，请精简内容' };
  }

  const normalized = source.replace(/\r\n?/g, '\n');
  if (!normalized.trim()) {
    return {
      ok: false,
      error: streaming ? '正在生成思维导图…' : '内容为空，请输入 Markdown 大纲',
      ...(streaming ? { pending: true } : {}),
    };
  }

  const lines = normalized.split('\n');
  let startIndex = 0;
  let layout: MindMapLayout = 'right';

  if (lines[0]?.trim() === '---') {
    let closeIndex = -1;
    for (let i = 1; i < lines.length; i += 1) {
      if (lines[i]!.trim() === '---') {
        closeIndex = i;
        break;
      }
    }
    if (closeIndex === -1) {
      if (streaming) {
        return { ok: false, error: '正在生成思维导图…', pending: true };
      }
      return { ok: false, error: '头部配置缺少结束分隔线 ---' };
    }
    for (let i = 1; i < closeIndex; i += 1) {
      const entry = lines[i]!.trim();
      if (!entry || entry.startsWith('#')) continue;
      const colon = entry.indexOf(':');
      if (colon === -1) {
        return { ok: false, error: `第 ${i + 1} 行头部配置无效，应为 key: value 格式` };
      }
      const key = entry.slice(0, colon).trim().toLowerCase();
      const value = entry
        .slice(colon + 1)
        .trim()
        .toLowerCase();
      if (key === 'layout') {
        if (value !== 'right' && value !== 'left' && value !== 'both') {
          return { ok: false, error: `第 ${i + 1} 行头部配置 layout 仅支持 right、left 或 both` };
        }
        layout = value;
      }
    }
    startIndex = closeIndex + 1;
  }

  const effectiveEnd = lines.length;
  const virtualRoot: RawMindMapNode = { text: '思维导图', noteLines: [], children: [] };
  const headingStack: { level: number; node: RawMindMapNode }[] = [];
  const listStack: { indent: number; node: RawMindMapNode }[] = [];
  let lastNode: RawMindMapNode | null = null;
  let noteBroken = true;

  for (let i = startIndex; i < effectiveEnd; i += 1) {
    const rawLine = lines[i]!;
    const trimmed = rawLine.trim();
    const isLastLine = i === effectiveEnd - 1;

    if (!trimmed || isStandaloneHtmlComment(trimmed)) {
      noteBroken = true;
      continue;
    }

    if (streaming && isLastLine && isIncompleteStreamingTail(rawLine)) {
      continue;
    }

    const headingMatch = /^(#{1,6})[ \t]+(.+)$/.exec(rawLine);
    if (headingMatch) {
      const level = headingMatch[1]!.length;
      const text = sanitizeMindMapText(headingMatch[2]!);
      if (!text) {
        if (streaming && isLastLine) continue;
        return { ok: false, error: `第 ${i + 1} 行标题内容为空` };
      }
      listStack.length = 0;
      while (headingStack.length > 0 && headingStack[headingStack.length - 1]!.level >= level) {
        headingStack.pop();
      }
      const node: RawMindMapNode = { text, noteLines: [], children: [], headingLevel: level };
      if (headingStack.length > 0) {
        headingStack[headingStack.length - 1]!.node.children.push(node);
      } else if (level === 1 && virtualRoot.children.length === 1 && virtualRoot.children[0]!.headingLevel === 1) {
        virtualRoot.children[0]!.children.push(node);
      } else {
        virtualRoot.children.push(node);
      }
      headingStack.push({ level, node });
      lastNode = node;
      noteBroken = false;
      continue;
    }

    const listMatch = /^([ \t]*)(?:[-*+]|\d+\.)[ \t]+(.+)$/.exec(rawLine);
    if (listMatch) {
      const indent = measureIndent(listMatch[1]!);
      const text = sanitizeMindMapText(listMatch[2]!);
      if (!text) {
        if (streaming && isLastLine) continue;
        return { ok: false, error: `第 ${i + 1} 行列表节点内容为空` };
      }
      while (listStack.length > 0 && listStack[listStack.length - 1]!.indent >= indent) {
        listStack.pop();
      }
      const parent =
        listStack.length > 0
          ? listStack[listStack.length - 1]!.node
          : headingStack.length > 0
            ? headingStack[headingStack.length - 1]!.node
            : virtualRoot;
      const node: RawMindMapNode = { text, noteLines: [], children: [] };
      parent.children.push(node);
      listStack.push({ indent, node });
      lastNode = node;
      noteBroken = false;
      continue;
    }

    const noteMatch = /^[ \t]*>(?:[ \t]?(.*))?$/.exec(rawLine);
    if (noteMatch) {
      if (lastNode !== null && !noteBroken) {
        lastNode.noteLines.push(noteMatch[1] ?? '');
      }
      continue;
    }

    if (streaming && isLastLine) {
      continue;
    }
    return { ok: false, error: `第 ${i + 1} 行无法识别为节点或备注，请以 #、- 或 > 开头` };
  }

  if (virtualRoot.children.length === 0) {
    return {
      ok: false,
      error: streaming ? '正在生成思维导图…' : '未解析出有效节点，请至少包含一个 # 标题或 - 列表项',
      ...(streaming ? { pending: true } : {}),
    };
  }

  const chosenRoot = virtualRoot.children.length === 1 ? virtualRoot.children[0]! : virtualRoot;
  let nodeCount = 0;
  let maxDepth = 0;

  function finalize(raw: RawMindMapNode, id: string, depth: number): MindMapNode {
    nodeCount += 1;
    if (depth > maxDepth) maxDepth = depth;
    const note = sanitizeMindMapNote(raw.noteLines);
    return {
      id,
      text: raw.text,
      ...(note ? { note } : {}),
      children: raw.children.map((child, idx) =>
        finalize(child, id === 'root' ? String(idx) : `${id}-${idx}`, depth + 1),
      ),
    };
  }

  const root = finalize(chosenRoot, 'root', 1);
  if (nodeCount > MINDMAP_MAX_NODES) {
    return { ok: false, error: `思维导图节点数超过上限（最多 ${MINDMAP_MAX_NODES} 个），请拆分导图` };
  }
  if (maxDepth > MINDMAP_MAX_DEPTH) {
    return { ok: false, error: `思维导图层级超过上限（最多 ${MINDMAP_MAX_DEPTH} 层），请精简层级` };
  }

  return {
    ok: true,
    data: { layout, root, nodeCount },
  };
}

export function serializeMindMapMarkdown(data: MindMapBlockData): string {
  const output: string[] = [];
  if (data.layout !== 'right') {
    output.push('---', `layout: ${data.layout}`, '---');
  }

  function visit(node: MindMapNode, depth: number): void {
    const text = sanitizeMindMapText(node.text) || '未命名节点';
    if (depth === 0) {
      output.push(`# ${text}`);
    } else if (depth === 1) {
      output.push(`## ${text}`);
    } else {
      output.push(`${'  '.repeat(depth - 2)}- ${text}`);
    }

    const note = node.note ? sanitizeMindMapNote(node.note.replace(/\r\n?/g, '\n').split('\n')) : undefined;
    if (note) {
      const prefix = depth <= 1 ? '> ' : `${'  '.repeat(depth - 1)}> `;
      for (const line of note.split('\n')) {
        output.push(line ? `${prefix}${line}` : prefix.trimEnd());
      }
    }

    for (const child of node.children) {
      visit(child, depth + 1);
    }
  }

  visit(data.root, 0);
  return output.join('\n');
}

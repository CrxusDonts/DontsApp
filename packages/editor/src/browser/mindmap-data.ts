import type { MindElixirData, NodeObj } from 'mind-elixir';
import {
  MINDMAP_MAX_NOTE_LENGTH,
  MINDMAP_MAX_TEXT_LENGTH,
  type MindMapBlockData,
  type MindMapLayout,
  type MindMapNode,
  mindMapBranchSide,
} from '../rich-blocks';

export function layoutToDirection(layout: MindMapLayout): 0 | 1 | 2 {
  if (layout === 'left') return 0;
  if (layout === 'right') return 1;
  return 2;
}

export function noteTags(note: string | undefined): NodeObj['tags'] {
  if (!note || !note.trim()) return undefined;
  return [{ text: '注', className: 'da-mm-note-badge' }];
}

export function toMindElixirData(data: MindMapBlockData): MindElixirData {
  const totalTop = data.root.children.length;

  function convert(node: MindMapNode, depth: number, topIndex?: number): NodeObj {
    const direction =
      depth === 1 && typeof topIndex === 'number'
        ? mindMapBranchSide(data.layout, topIndex, totalTop) === 'left'
          ? 0
          : 1
        : undefined;
    const tags = noteTags(node.note);
    return {
      id: node.id,
      topic: node.text,
      ...(node.note ? { note: node.note } : {}),
      ...(tags ? { tags } : {}),
      ...(direction !== undefined ? { direction } : {}),
      children: node.children.map((child, idx) => convert(child, depth + 1, depth === 0 ? idx : undefined)),
    };
  }

  return {
    direction: layoutToDirection(data.layout),
    nodeData: convert(data.root, 0),
  };
}

export function sanitizeEditableText(value: unknown): string {
  const collapsed = String(value ?? '')
    .replace(/\s+/g, ' ')
    .trim();
  if (!collapsed) return '未命名节点';
  return collapsed.length > MINDMAP_MAX_TEXT_LENGTH ? collapsed.slice(0, MINDMAP_MAX_TEXT_LENGTH) : collapsed;
}

export function sanitizeEditableNote(value: unknown): string | undefined {
  if (typeof value !== 'string') return undefined;
  const trimmed = value.replace(/\r\n?/g, '\n').trim();
  if (!trimmed) return undefined;
  return trimmed.length > MINDMAP_MAX_NOTE_LENGTH ? trimmed.slice(0, MINDMAP_MAX_NOTE_LENGTH) : trimmed;
}

export function fromMindElixirData(raw: MindElixirData, layout: MindMapLayout): MindMapBlockData {
  let nodeCount = 0;

  function convert(node: NodeObj, pathId: string): MindMapNode {
    nodeCount += 1;
    const note = sanitizeEditableNote(node.note);
    return {
      id: pathId,
      text: sanitizeEditableText(node.topic),
      ...(note ? { note } : {}),
      children: (node.children ?? []).map((child, idx) =>
        convert(child, pathId === 'root' ? String(idx) : `${pathId}-${idx}`),
      ),
    };
  }

  const root = convert(raw.nodeData, 'root');
  return { layout, root, nodeCount };
}

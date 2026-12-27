import { trackEditorPanel } from '@dontsapp/editor/browser/anchored-panel';
import { blockMenuIndex } from '@dontsapp/editor/browser/block-menu-keyboard';
import { Sparkles, Trash2 } from 'lucide';
import { editorIcon } from './toolbar-controls';
import { isNodeRangeSelection } from '@dontsapp/editor';
import { type Editor, isNodeSelection } from '@tiptap/core';
import { EDITOR_AI_INTENTS } from '@dontsapp/editor/browser/editor-ai-intents';
import { isImeComposing } from '@dontsapp/editor/browser/ime';

const actions = [
  ['在上方插入块', commands => commands.insertSiblingBlock('before')],
  ['在下方插入块', commands => commands.insertSiblingBlock('after')],
  ['上移块', commands => commands.moveSelectedBlocks('up')],
  ['下移块', commands => commands.moveSelectedBlocks('down')],
  ['增加缩进', commands => commands.indentSelectedBlocks()],
  ['减少缩进', commands => commands.outdentSelectedBlocks()],
  ['取消折叠，保留内容', commands => commands.unsetDetails()],
  ['正文', commands => commands.convertSelectedBlocks('paragraph')],
  ['一级标题', commands => commands.convertSelectedBlocks('heading', 1)],
  ['二级标题', commands => commands.convertSelectedBlocks('heading', 2)],
  ['三级标题', commands => commands.convertSelectedBlocks('heading', 3)],
  ['无序列表', commands => commands.convertSelectedBlocks('bulletList')],
  ['有序列表', commands => commands.convertSelectedBlocks('orderedList')],
  ['任务列表', commands => commands.convertSelectedBlocks('taskList')],
  ['引用', commands => commands.convertSelectedBlocks('blockquote')],
  ['复制块', commands => commands.duplicateSelectedBlocks()],
  ['删除块', commands => commands.deleteSelectedBlocks()],
] satisfies [string, (commands: Editor['commands']) => boolean][];

function blockExcerpt(editor: Editor) {
  const { selection, doc } = editor.state;
  const selectedNode = isNodeSelection(selection)
    ? selection.node
    : isNodeRangeSelection(selection)
      ? doc.nodeAt(selection.from)
      : null;
  if (selectedNode?.attrs.blockId !== undefined) {
    const from = selection.from;
    const to = from + selectedNode.nodeSize;
    return { node: selectedNode, from, to, text: doc.textBetween(from, to, '\n').trim() };
  }
  const { $from } = selection;
  for (let depth = $from.depth; depth > 0; depth--) {
    if ($from.node(depth).attrs.blockId !== undefined) {
      const from = $from.before(depth);
      const to = $from.after(depth);
      return { node: $from.node(depth), from, to, text: doc.textBetween(from, to, '\n').trim() };
    }
  }
  return null;
}

function diagramBlockId(editor: Editor): string | undefined {
  const node = blockExcerpt(editor)?.node;
  const id = node?.attrs.blockId;
  if (typeof id !== 'string' || !id || id.length > 200) return;
  if (node?.type.name === 'diagram' && typeof node.attrs.sourceAssetId === 'string' && node.attrs.sourceAssetId)
    return id;
  if (node?.type.name === 'codeBlock' && String(node.attrs.language).toLowerCase() === 'mermaid') return id;
}

export function bindBlockToolbar(
  editor: () => Editor | undefined,
  isComposing: () => boolean,
  agentEnabled: () => boolean,
  askAgent: (text: string, from: number, to: number, prompt?: string) => void,
  askAgentDiagram: (blockId: string) => void,
  canCopyLink: () => boolean,
  copyLink: (blockId: string) => void,
) {
  const toggle = document.querySelector<HTMLButtonElement>('#block-menu-toggle');
  const menu = document.querySelector<HTMLElement>('#block-menu');
  if (!toggle || !menu) throw new Error('Missing block controls.');

  let stopPositioning: (() => void) | undefined;

  function close(restoreFocus = false) {
    if (!menu || !toggle || menu.inert) return;
    stopPositioning?.();
    stopPositioning = undefined;
    menu.inert = true;
    toggle.setAttribute('aria-expanded', 'false');
    if (restoreFocus) toggle.focus();
  }

  const buttons = actions.map(([text, command]) => {
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = text;
    if (text === '删除块') {
      button.classList.add('danger');
      button.prepend(editorIcon(Trash2, 15));
    }
    button.addEventListener('pointerdown', event => event.preventDefault());
    button.addEventListener('click', () => {
      const current = editor();
      if (!current?.isEditable || isComposing() || !command(current.can())) return;
      command(current.commands);
      close();
      current.view.focus();
    });
    menu.append(button);
    return button;
  });
  const conversion = document.createElement('div');
  conversion.className = 'block-section';
  conversion.textContent = '转换为';
  buttons[actions.findIndex(([label]) => label === '正文')]!.before(conversion);

  const agent = document.createElement('div');
  agent.className = 'block-section';
  agent.append(editorIcon(Sparkles, 14), '让 AI 处理此块');
  menu.append(agent);
  const agentButtons = [
    { label: '附加此块' },
    ...EDITOR_AI_INTENTS.map(({ label, blockLabel, prompt }) => ({ label: blockLabel ?? label, prompt })),
  ].map(({ label, prompt }: { label: string; prompt?: string }) => {
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = label;
    button.addEventListener('pointerdown', event => event.preventDefault());
    button.addEventListener('click', () => {
      const current = editor();
      if (!current?.isEditable || isComposing() || !agentEnabled()) return;
      const excerpt = blockExcerpt(current);
      if (excerpt) askAgent(excerpt.text, excerpt.from, excerpt.to, prompt);
      close();
    });
    menu.append(button);
    return button;
  });
  const draw = document.createElement('button');
  draw.type = 'button';
  draw.textContent = '让 Agent 重画此图';
  draw.addEventListener('pointerdown', event => event.preventDefault());
  draw.addEventListener('click', () => {
    const current = editor();
    if (!current?.isEditable || isComposing() || !agentEnabled()) return;
    const id = diagramBlockId(current);
    if (id) askAgentDiagram(id);
    close();
  });
  menu.prepend(draw);
  const link = document.createElement('button');
  link.type = 'button';
  link.textContent = '复制块链接';
  link.addEventListener('pointerdown', event => event.preventDefault());
  link.addEventListener('click', () => {
    const current = editor();
    if (!current?.isEditable || isComposing() || current.view.composing || !canCopyLink()) return;
    const id = blockExcerpt(current)?.node.attrs.blockId;
    if (typeof id !== 'string' || !id.trim()) return;
    copyLink(id);
    close(true);
  });
  buttons[1].after(link);
  const orderedButtons = [...menu.querySelectorAll('button')];

  toggle.addEventListener('click', () => {
    const current = editor();
    if (!current?.isEditable || isComposing()) return;
    if (!menu.inert) {
      close();
      return;
    }
    const can = current.can();
    actions.forEach(([, command], index) => (buttons[index].disabled = !command(can)));
    const hasText = agentEnabled() && Boolean(blockExcerpt(current)?.text);
    const id = blockExcerpt(current)?.node.attrs.blockId;
    link.hidden = !canCopyLink() || typeof id !== 'string' || !id.trim();
    agent.hidden = !hasText;
    for (const button of agentButtons) button.hidden = !hasText;
    draw.hidden = !agentEnabled() || !diagramBlockId(current);
    menu.inert = false;
    toggle.setAttribute('aria-expanded', 'true');
    menu.style.removeProperty('height');
    menu.scrollTop = 0;
    stopPositioning = trackEditorPanel(toggle, menu);
    orderedButtons.find(button => !button.disabled && !button.hidden)?.focus({ preventScroll: true });
  });
  menu.addEventListener('keydown', event => {
    if (isImeComposing(event)) return;
    if (event.key === 'Escape') {
      event.preventDefault();
      close(true);
      return;
    }
    const enabled = orderedButtons.filter(button => !button.disabled && !button.hidden);
    const next = blockMenuIndex(
      event.key,
      enabled.indexOf(document.activeElement as HTMLButtonElement),
      enabled.length,
    );
    if (next === null) return;
    event.preventDefault();
    enabled[next]?.focus();
  });
  document.addEventListener('focusin', event => {
    if (event.target instanceof Node && !menu.contains(event.target) && event.target !== toggle) close();
  });
  document.addEventListener('pointerdown', event => {
    if (event.target instanceof Node && !menu.contains(event.target) && !toggle.contains(event.target)) close();
  });
  return { close };
}

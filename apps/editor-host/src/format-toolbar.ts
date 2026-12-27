import type { Editor } from '@tiptap/core';
import { Bold, Image, Italic, List, ListTodo, Paperclip, Search, SquareMenu, Table2 } from 'lucide';
import { editorIcon } from './toolbar-controls';

const icons = {
  bold: Bold,
  italic: Italic,
  list: List,
  task: ListTodo,
  table: Table2,
  image: Image,
  asset: Paperclip,
  block: SquareMenu,
  find: Search,
};
const toggles = new Map([
  ['bold', 'bold'],
  ['italic', 'italic'],
  ['list', 'bulletList'],
  ['task', 'taskList'],
]);

/** Keep one set of buttons, selection and keyboard order across pane resizes. */
export function prepareFormatToolbar(toolbar: HTMLElement | null) {
  const active = new Map<HTMLButtonElement, string>();
  toolbar?.querySelectorAll('button').forEach(button => {
    const action = button.dataset.action;
    if (!action || !Object.hasOwn(icons, action)) return;
    const label = button.textContent.trim();
    button.setAttribute('aria-label', label);
    button.title ||= label;
    const icon = editorIcon(icons[action as keyof typeof icons]);
    const text = document.createElement('span');
    text.textContent = label;
    button.replaceChildren(icon, text);
    const mark = toggles.get(action);
    if (mark) active.set(button, mark);
  });

  return (editor: Editor) => {
    if (!editor.isEditable) return;
    for (const [button, mark] of active) {
      const pressed = String(editor.isActive(mark));
      if (button.getAttribute('aria-pressed') !== pressed) button.setAttribute('aria-pressed', pressed);
    }
  };
}

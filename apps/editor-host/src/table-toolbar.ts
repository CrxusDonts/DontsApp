import { runTableAction, type TableAction, tableActions } from '@dontsapp/editor/browser/table-actions';
import { tableToolbarAnchor } from '@dontsapp/editor/browser/table-toolbar-anchor';
import type { Editor } from '@tiptap/core';
import BubbleMenu from '@tiptap/extension-bubble-menu';
import { CellSelection } from '@tiptap/pm/tables';
import {
  Ellipsis,
  BetweenHorizontalEnd,
  BetweenHorizontalStart,
  BetweenVerticalEnd,
  BetweenVerticalStart,
  Columns3,
  Rows3,
  TableCellsMerge,
  TableCellsSplit,
  Trash2,
} from 'lucide';
import { editorIcon, toolbarPanels, toolbarPlacement } from './toolbar-controls';

const icons = {
  BetweenHorizontalEnd,
  BetweenHorizontalStart,
  BetweenVerticalEnd,
  BetweenVerticalStart,
  Columns3,
  Rows3,
  TableCellsMerge,
  TableCellsSplit,
  Trash2,
};

export function bindTableToolbar(editor: () => Editor | undefined, isComposing: () => boolean) {
  const group = document.createElement('div');
  group.className = 'table-toolbar';
  group.setAttribute('role', 'group');
  group.setAttribute('aria-label', '表格操作');
  const more = document.createElement('details');
  const summary = document.createElement('summary');
  summary.append(editorIcon(Ellipsis), '更多');
  summary.setAttribute('aria-label', '更多表格操作');
  const menu = document.createElement('div');
  menu.className = 'table-toolbar-more';
  more.append(summary, menu);
  const panels = toolbarPanels(group, () => (isComposing() ? undefined : editor()));
  panels.bind(more, summary, menu);
  const buttons = new Map<TableAction[0], HTMLButtonElement>();
  function action([command, label, icon]: TableAction) {
    const button = document.createElement('button');
    button.type = 'button';
    button.title = label;
    button.setAttribute('aria-label', label);
    button.append(editorIcon(icons[icon]), label);
    if (command.startsWith('delete')) button.classList.add('danger');
    button.addEventListener('pointerdown', event => event.preventDefault());
    button.addEventListener('click', () => {
      const current = editor();
      if (!current || isComposing()) return;
      runTableAction(current, command);
      panels.close();
    });
    buttons.set(command, button);
    return button;
  }
  const separator = document.createElement('div');
  separator.setAttribute('role', 'separator');
  menu.append(...tableActions.edit.map(action), separator, ...tableActions.remove.map(action));
  group.append(...tableActions.primary.map(action), more);

  function refresh() {
    const current = editor();
    if (!current?.isEditable || !current.isActive('table')) return;
    const allowed = current.can();
    for (const [command, button] of buttons) button.disabled = !allowed[command]();
  }

  return {
    extension: BubbleMenu.configure({
      element: group,
      pluginKey: 'tableControls',
      getReferencedVirtualElement: () => tableToolbarAnchor(editor()),
      updateDelay: 0,
      shouldShow: ({ editor, view }) =>
        editor.isEditable &&
        editor.isActive('table') &&
        (editor.state.selection.empty || editor.state.selection instanceof CellSelection) &&
        !isComposing() &&
        (view.hasFocus() || group.contains(document.activeElement)),
      options: {
        ...toolbarPlacement('bottom'),
        onShow: refresh,
        onHide: panels.close,
        onDestroy: panels.close,
      },
    }),
    refresh,
  };
}

import type { Editor } from '@tiptap/core';
import { closeHistory } from '@tiptap/pm/history';

// Both hosts render the same commands with their own Lucide adapter.
export const tableActions = {
  primary: [
    ['addRowAfter', '下方插入行', 'BetweenHorizontalStart'],
    ['addColumnAfter', '右侧插入列', 'BetweenVerticalStart'],
  ],
  edit: [
    ['mergeCells', '合并单元格', 'TableCellsMerge'],
    ['splitCell', '拆分单元格', 'TableCellsSplit'],
    ['addRowBefore', '上方插入行', 'BetweenHorizontalEnd'],
    ['addColumnBefore', '左侧插入列', 'BetweenVerticalEnd'],
    ['toggleHeaderRow', '切换表头行', 'Rows3'],
    ['toggleHeaderColumn', '切换表头列', 'Columns3'],
  ],
  remove: [
    ['deleteRow', '删除当前行', 'Trash2'],
    ['deleteColumn', '删除当前列', 'Trash2'],
    ['deleteTable', '删除表格', 'Trash2'],
  ],
} as const;
export type TableAction = (typeof tableActions)[keyof typeof tableActions][number];

/** Keep a structural edit undoable independently of text entered on either side. */
export function runTableAction(editor: Editor, command: TableAction[0]) {
  if (editor.isDestroyed || !editor.isEditable || editor.view.composing || !editor.can()[command]()) return;
  editor
    .chain()
    .command(({ tr }) => {
      closeHistory(tr);
      return true;
    })
    [command]()
    .run();
  editor.view.dispatch(closeHistory(editor.state.tr).setMeta('addToHistory', false));
  editor.view.focus();
}

import Details from '@tiptap/extension-details';
import { findParentNode } from '@tiptap/core';
import { Fragment } from '@tiptap/pm/model';
import { TextSelection } from '@tiptap/pm/state';
import { detailsOpenClass, renderDetailsToggle } from '../browser/reveal-details';

/** summary 转为普通段落时保留原有 ID。 */
export const EditorDetails = Details.extend({
  addCommands() {
    return {
      ...this.parent!(),
      unsetDetails:
        () =>
        ({ state, tr, dispatch }) => {
          const details = findParentNode(node => node.type.name === 'details')(state.selection);
          if (!details) return false;
          const summary = details.node.child(0);
          const paragraph = state.schema.nodes.paragraph!.create(
            { blockId: summary.attrs.blockId, textAlign: summary.attrs.textAlign },
            summary.content,
          );
          const content = Fragment.from(paragraph).append(details.node.child(1).content);
          const $pos = state.doc.resolve(details.pos);
          if (!$pos.parent.canReplace($pos.index(), $pos.index() + 1, content)) return false;
          if (dispatch) {
            tr.replaceWith(details.pos, details.pos + details.node.nodeSize, content);
            tr.setSelection(TextSelection.near(tr.doc.resolve(details.pos + 1)));
          }
          return true;
        },
    };
  },
}).configure({
  persist: false,
  openClassName: detailsOpenClass,
  renderToggleButton: renderDetailsToggle,
});

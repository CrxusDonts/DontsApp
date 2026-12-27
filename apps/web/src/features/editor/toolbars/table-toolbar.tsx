import { fitMenuRows } from '@dontsapp/editor/browser/fit-menu-rows';
import { keepToolbarSelection, toolbarPanelRect } from '@dontsapp/editor/browser/selection-target';
import { runTableAction, type TableAction, tableActions } from '@dontsapp/editor/browser/table-actions';
import { activeTableElements, tableToolbarAnchor } from '@dontsapp/editor/browser/table-toolbar-anchor';
import { editorOverlayPadding } from './editor-overlay-padding';
import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button as ToolbarButton } from '@dontsapp/ui/kit/button';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { autoUpdate, computePosition, flip, offset, shift, size } from '@floating-ui/dom';
import { CellSelection } from '@tiptap/pm/tables';
import { type Editor, useEditorState } from '@tiptap/react';
import { BubbleMenu } from '@tiptap/react/menus';
import {
  BetweenHorizontalEnd,
  BetweenHorizontalStart,
  BetweenVerticalEnd,
  BetweenVerticalStart,
  Columns3,
  Ellipsis,
  Rows3,
  TableCellsMerge,
  TableCellsSplit,
  Trash2,
} from 'lucide-react';
import { motion } from 'motion/react';
import { useEffect, useRef, useState } from 'react';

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

export function TableToolbar({ editor, isComposing }: { editor: Editor; isComposing: () => boolean }) {
  const boundary = editor.view.dom.closest<HTMLElement>('.workspace-main');
  const padding = editorOverlayPadding(boundary);
  const [moreOpen, setMoreOpen] = useState(false);
  const morePanel = useRef<HTMLDivElement>(null);
  const options = useRef<HTMLDivElement>(null);
  const more = useRef<HTMLDetailsElement>(null);
  const reduced = usePrefersReducedMotion();
  useEditorState({
    editor,
    selector: ({ editor: current }) => ({ from: current.state.selection.from, size: current.state.doc.content.size }),
  });
  useEffect(() => {
    const close = () => {
      if (more.current) more.current.open = false;
    };
    editor.on('selectionUpdate', close);
    return () => {
      editor.off('selectionUpdate', close);
    };
  }, [editor]);
  useEffect(() => {
    const anchor = more.current?.querySelector('summary');
    const panel = morePanel.current;
    if (!moreOpen || !anchor || !panel) return;
    const padding = editorOverlayPadding(boundary);
    let active = true;
    const row = activeTableElements(editor)?.row;
    const reference = {
      contextElement: anchor,
      getBoundingClientRect: () => toolbarPanelRect(anchor, anchor, row),
    };
    const cleanup = autoUpdate(anchor, panel, () => {
      void computePosition(reference, panel, {
        // Keep both coordinates relative to <details>, including inside a blurred toolbar in WebKit.
        strategy: 'absolute',
        placement: 'bottom-end',
        middleware: [
          offset(8),
          flip({ padding }),
          shift({ padding }),
          size({
            padding,
            apply({ availableHeight, elements }) {
              elements.floating.style.setProperty('--menu-viewport-height', Math.max(0, availableHeight - 14) + 'px');
              if (options.current) fitMenuRows(options.current, 'button');
            },
          }),
        ],
      }).then(({ x, y }) => {
        if (!active) return;
        Object.assign(panel.style, { left: `${x}px`, top: `${y}px` });
        panel.toggleAttribute('data-positioned', true);
      });
    });
    return () => {
      active = false;
      cleanup();
      panel.removeAttribute('data-positioned');
    };
  }, [boundary, editor, moreOpen]);
  const button = ([command, label, icon]: TableAction) => {
    const Icon = icons[icon];
    return (
      <ToolbarButton
        variant="ghost"
        size="sm"
        key={label}
        type="button"
        aria-label={label}
        disabled={!editor.can()[command]()}
        className={`h-7 justify-start rounded-da-ribbon px-2.5 text-[12.5px] ${command.startsWith('delete') ? 'text-da-danger hover:bg-da-danger-tint hover:text-da-danger' : 'text-da-ink-2 hover:bg-da-hover hover:text-da-ink'}`}
        title={label}
        onPointerDown={event => event.preventDefault()}
        onClick={() => {
          if (!isComposing()) runTableAction(editor, command);
          if (more.current) more.current.open = false;
        }}
      >
        <Icon size={16} aria-hidden />
        {label}
      </ToolbarButton>
    );
  };
  return (
    <BubbleMenu
      onPointerDown={keepToolbarSelection}
      editor={editor}
      pluginKey="tableControls"
      getReferencedVirtualElement={() => tableToolbarAnchor(editor, padding)}
      className="table-toolbar flex w-max max-w-[calc(100vw-24px)] items-center gap-0.5 rounded-da-tile da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] p-1 font-da-ui text-da-ink transition-none"
      updateDelay={0}
      aria-label="表格操作"
      role="group"
      shouldShow={({ editor: current, view, element }) =>
        current.isEditable &&
        current.isActive('table') &&
        (current.state.selection.empty || current.state.selection instanceof CellSelection) &&
        !isComposing() &&
        (view.hasFocus() || element.contains(document.activeElement))
      }
      options={{
        placement: 'bottom',
        offset: 10,
        flip: { padding, fallbackPlacements: ['top'] },
        shift: { padding },
        hide: { strategy: 'referenceHidden' },
        scrollTarget: boundary?.querySelector('main') ?? window,
      }}
    >
      <motion.div
        data-slot="table-toolbar-surface"
        onPointerDown={keepToolbarSelection}
        initial={reduced ? false : { opacity: 0, scale: 0.97 }}
        animate={{ opacity: 1, scale: 1 }}
        transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
        className="flex items-center gap-0.5"
      >
        {tableActions.primary.map(button)}
        <details
          className="relative"
          ref={more}
          onToggle={event => setMoreOpen(event.currentTarget.open)}
          onKeyDown={event => {
            if (isImeComposing(event)) return;
            if (event.key === 'Escape' && more.current?.open) {
              event.preventDefault();
              event.stopPropagation();
              more.current.open = false;
              more.current.querySelector('summary')?.focus();
            }
          }}
        >
          <summary
            aria-label="更多表格操作"
            className="flex h-7 cursor-pointer list-none items-center gap-1 rounded-da-control px-2.5 text-[12.5px] text-da-ink-2 hover:bg-da-hover hover:text-da-ink pointer-coarse:min-h-11 [&::-webkit-details-marker]:hidden"
          >
            <Ellipsis size={16} aria-hidden />
            更多
          </summary>
          <div
            ref={morePanel}
            className="table-more-actions invisible absolute w-44 rounded-da-panel da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] p-1.5 font-da-ui text-da-ink transition-none data-[positioned]:visible"
          >
            <motion.div
              ref={options}
              data-slot="table-more-surface"
              initial={false}
              animate={moreOpen || reduced ? { opacity: 1, scale: 1 } : { opacity: 0, scale: 0.97 }}
              transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
              className="grid max-h-[min(18rem,45vh,var(--menu-viewport-height,45vh))] gap-0.5 overflow-auto [&>button]:rounded-da-ribbon"
            >
              {tableActions.edit.map(button)}
              <div role="separator" className="my-1 h-[0.5px] bg-da-hairline" />
              {tableActions.remove.map(button)}
            </motion.div>
          </div>
        </details>
      </motion.div>
    </BubbleMenu>
  );
}

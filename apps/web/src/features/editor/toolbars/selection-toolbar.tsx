import { editorOverlayPadding } from './editor-overlay-padding';
import { keepToolbarSelection, showSelectionTarget } from '@dontsapp/editor/browser/selection-target';
import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { Button } from '@dontsapp/ui/kit/button';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@dontsapp/ui/kit/dropdown-menu';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { Tooltip, TooltipProvider } from '@dontsapp/ui/kit/tooltip';
import { type Editor, isTextSelection, useEditorState } from '@tiptap/react';
import { BubbleMenu, type BubbleMenuProps } from '@tiptap/react/menus';
import { Bold, ChevronDown, Code, Italic, Link, Quote, Sparkles, Strikethrough, Underline } from 'lucide-react';
import { motion } from 'motion/react';
import { useContext, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { copyText } from '../../../ui/copy-text';
import { AskAgentContext } from '../selection/ask-agent-context';
import { InlineAiPopover } from './inline-ai-popover';
import { LinkPopover } from './link-popover';
import { restoreEditorFocusOnClose } from './restore-editor-focus';
import { SelectionColorPopover } from './selection-color-popover';
import { SelectionToolbarMore } from './selection-toolbar-more';

interface SelectionToolbarProps {
  editor: Editor;
  isComposing: () => boolean;
  documentId?: string | undefined;
}
export const selectionButtonClass =
  'h-7 min-w-7 shrink-0 rounded-da-ribbon px-2 text-[12.5px] text-da-ink-2 hover:bg-da-hover hover:text-da-ink aria-pressed:bg-da-well aria-pressed:text-da-accent-fg';
const toolbarDividerClass = 'mx-0.5 h-3.5 w-[0.5px] shrink-0 bg-da-hairline';
const paragraphTypes = [
  ['正文', 'paragraph'],
  ['一级标题', 'heading', 1],
  ['二级标题', 'heading', 2],
  ['三级标题', 'heading', 3],
  ['无序列表', 'bulletList'],
  ['有序列表', 'orderedList'],
  ['待办列表', 'taskList'],
  ['引用', 'blockquote'],
  ['代码块', 'codeBlock'],
] as const;
const selectionToolbarPluginKey = 'selectionToolbar';
const compactToolbarWidth = 26 * 16;
type BubbleMenuOptions = NonNullable<BubbleMenuProps['options']>;
export function selectionToolbarOptions(
  boundary: HTMLElement | null,
  coarsePointer: boolean,
  onHide?: () => void,
): BubbleMenuOptions {
  const padding = editorOverlayPadding(boundary);
  const boundaryOption = boundary === null ? {} : { boundary };
  const scrollTarget = boundary?.querySelector<HTMLElement>('main') ?? window;
  return {
    strategy: 'fixed',
    placement: coarsePointer ? 'bottom-start' : 'top',
    offset: coarsePointer ? 20 : 10,
    flip: {
      ...boundaryOption,
      padding,
      fallbackPlacements: coarsePointer ? ['bottom-start', 'top-start'] : ['top', 'bottom'],
    },
    shift: { ...boundaryOption, padding },
    size: {
      ...boundaryOption,
      padding,
      apply: ({ availableWidth, elements }) => {
        if (availableWidth <= 0) {
          elements.floating.style.removeProperty('--selection-toolbar-available-width');
          elements.floating.removeAttribute('data-compact');
          return;
        }
        const constrainedWidth = Math.max(0, Math.floor(availableWidth));
        elements.floating.style.setProperty('--selection-toolbar-available-width', `${constrainedWidth}px`);
        elements.floating.toggleAttribute('data-compact', constrainedWidth <= compactToolbarWidth);
      },
    },
    scrollTarget,
    ...(onHide ? { onHide } : {}),
  };
}
function isInsideToolbarOverlay(node: EventTarget | null, toolbar: HTMLElement | null): boolean {
  if (!(node instanceof Node)) return false;
  if (toolbar?.contains(node)) return true;
  const element = node instanceof Element ? node : node.parentElement;
  return element?.closest('[data-selection-toolbar-overlay]') !== null;
}
export function SelectionToolbar({ editor, isComposing }: SelectionToolbarProps) {
  const agent = useContext(AskAgentContext);
  const reduced = usePrefersReducedMotion();
  const [quoteNotice, setQuoteNotice] = useState('');
  const [linkOpen, setLinkOpen] = useState(false);
  const [colorOpen, setColorOpen] = useState(false);
  const [menuOpen, setMenuOpen] = useState(false);
  const [moreOpen, setMoreOpen] = useState(false);
  const [aiOpen, setAiOpen] = useState(false);
  const composingRef = useRef(false);
  const toolbarRef = useRef<HTMLDivElement | null>(null);
  const lastPointerTargetRef = useRef<EventTarget | null>(null);
  const externalComposingRef = useRef(isComposing);
  externalComposingRef.current = isComposing;
  const dismissedSelectionRef = useRef('');
  useLayoutEffect(() => {
    if (linkOpen || aiOpen) return showSelectionTarget(editor);
  }, [aiOpen, editor, linkOpen]);
  const anySubmenuOpen = menuOpen || moreOpen || linkOpen || colorOpen || aiOpen;
  const anySubmenuOpenRef = useRef(false);
  anySubmenuOpenRef.current = anySubmenuOpen;
  const wasSubmenuOpenRef = useRef(false);
  const closeAllSubmenusRef = useRef<() => void>(() => {});
  closeAllSubmenusRef.current = () => {
    setLinkOpen(false);
    setColorOpen(false);
    setMenuOpen(false);
    setMoreOpen(false);
    setAiOpen(false);
  };
  const [workspaceMain, setWorkspaceMain] = useState<HTMLElement | null>(
    () => editor.view.dom.closest<HTMLElement>('.workspace-main') ?? null,
  );
  useLayoutEffect(() => {
    const resolved = editor.view.dom.closest<HTMLElement>('.workspace-main') ?? null;
    if (resolved !== workspaceMain) setWorkspaceMain(resolved);
  }, [editor, workspaceMain]);
  const portalContainer = workspaceMain ?? editor.view.dom.parentElement;
  const coarsePointer = globalThis.matchMedia?.('(pointer: coarse)').matches ?? false;
  const bubbleOptions = useMemo(
    () => selectionToolbarOptions(workspaceMain, coarsePointer, () => closeAllSubmenusRef.current()),
    [workspaceMain, coarsePointer],
  );
  const state = useEditorState({
    editor,
    selector: ({ editor: current }) => {
      const textColorAttr = current.getAttributes('textColor').color;
      const highlightAttr = current.getAttributes('highlight').color;
      return {
        editable: current.isEditable,
        bold: current.isActive('bold'),
        italic: current.isActive('italic'),
        underline: current.isActive('underline'),
        strike: current.isActive('strike'),
        code: current.isActive('code'),
        highlight: current.isActive('highlight'),
        highlightColor: typeof highlightAttr === 'string' ? highlightAttr : null,
        textColor: typeof textColorAttr === 'string' ? textColorAttr : null,
        link: current.isActive('link'),
        quote: current.isActive('blockquote'),
        paragraph:
          [...paragraphTypes]
            .reverse()
            .find(([, type, level]) => current.isActive(type, level ? { level } : {}))?.[0] ?? '正文',
        from: current.state.selection.from,
        to: current.state.selection.to,
      };
    },
  });
  const selectionKey = `${state.from}:${state.to}`;
  useEffect(() => {
    dismissedSelectionRef.current = '';
  }, [selectionKey]);
  useEffect(() => {
    if (!quoteNotice) return;
    const timer = setTimeout(() => setQuoteNotice(''), 2500);
    return () => clearTimeout(timer);
  }, [quoteNotice]);
  const run = (command: () => unknown) => {
    if (editor.isEditable && !editor.isDestroyed && !isComposing()) command();
  };
  useEffect(() => {
    const start = () => {
      composingRef.current = true;
      setLinkOpen(false);
      setColorOpen(false);
      setMenuOpen(false);
      setMoreOpen(false);
      setAiOpen(false);
      if (!editor.isDestroyed) {
        editor.view.dispatch(editor.state.tr.setMeta(selectionToolbarPluginKey, 'hide'));
      }
    };
    const end = () => {
      composingRef.current = false;
      if (editor.isDestroyed || externalComposingRef.current()) return;
      const { selection, doc } = editor.state;
      const { from, to } = selection;
      if (
        isTextSelection(selection) &&
        from < to &&
        doc.textBetween(from, to).trim().length > 0 &&
        dismissedSelectionRef.current !== `${from}:${to}` &&
        (editor.view.hasFocus() || !editor.isEditable)
      ) {
        editor.view.dispatch(editor.state.tr.setMeta(selectionToolbarPluginKey, 'show'));
      }
    };
    const dom = editor.view.dom;
    dom.addEventListener('compositionstart', start);
    dom.addEventListener('compositionend', end);
    return () => {
      dom.removeEventListener('compositionstart', start);
      dom.removeEventListener('compositionend', end);
    };
  }, [editor]);
  useEffect(() => {
    const keydown = (event: KeyboardEvent) => {
      if (isImeComposing(event) || isComposing()) {
        if (event.key === 'Escape' && editor.view.hasFocus()) event.stopPropagation();
        return;
      }
      if (event.key === 'Escape' && editor.view.hasFocus() && state.from < state.to) {
        event.preventDefault();
        event.stopPropagation();
        dismissedSelectionRef.current = selectionKey;
        setLinkOpen(false);
        setColorOpen(false);
        setMenuOpen(false);
        setMoreOpen(false);
        setAiOpen(false);
        if (!editor.isDestroyed) {
          editor.view.dispatch(editor.state.tr.setMeta(selectionToolbarPluginKey, 'hide'));
        }
        editor.view.focus();
      }
    };
    document.addEventListener('keydown', keydown, true);
    return () => document.removeEventListener('keydown', keydown, true);
  }, [editor, isComposing, selectionKey, state.from, state.to]);
  useEffect(() => {
    if (workspaceMain === null || globalThis.ResizeObserver === undefined) return;
    let frame = 0;
    const updatePosition = () => {
      cancelAnimationFrame(frame);
      frame = requestAnimationFrame(() => {
        if (!editor.isDestroyed)
          editor.view.dispatch(editor.state.tr.setMeta(selectionToolbarPluginKey, 'updatePosition'));
      });
    };
    const observer = new ResizeObserver(updatePosition);
    observer.observe(workspaceMain);
    const topbar = workspaceMain.querySelector<HTMLElement>('[data-shell-top-bar]');
    if (topbar) observer.observe(topbar);
    return () => {
      cancelAnimationFrame(frame);
      observer.disconnect();
    };
  }, [editor, workspaceMain]);
  useEffect(() => {
    const dom = editor.view.dom;
    const onPointerDown = (event: PointerEvent) => {
      lastPointerTargetRef.current = event.target;
    };
    const onEditorBlur = (event: FocusEvent) => {
      const toolbar = toolbarRef.current;
      if (!toolbar?.isConnected) return;
      const toOverlay =
        isInsideToolbarOverlay(event.relatedTarget, toolbar) ||
        (event.relatedTarget === null && isInsideToolbarOverlay(lastPointerTargetRef.current, toolbar));
      if (toOverlay) toolbar.dispatchEvent(new MouseEvent('mousedown'));
    };
    document.addEventListener('pointerdown', onPointerDown, true);
    dom.addEventListener('blur', onEditorBlur, true);
    return () => {
      document.removeEventListener('pointerdown', onPointerDown, true);
      dom.removeEventListener('blur', onEditorBlur, true);
    };
  }, [editor]);
  useEffect(() => {
    const wasOpen = wasSubmenuOpenRef.current;
    wasSubmenuOpenRef.current = anySubmenuOpen;
    if (!wasOpen || anySubmenuOpen) return;
    const frame = requestAnimationFrame(() => {
      if (
        !anySubmenuOpenRef.current &&
        !editor.isDestroyed &&
        !editor.view.hasFocus() &&
        !isInsideToolbarOverlay(document.activeElement, toolbarRef.current)
      ) {
        editor.view.dispatch(editor.state.tr.setMeta(selectionToolbarPluginKey, 'hide'));
      }
    });
    return () => cancelAnimationFrame(frame);
  }, [anySubmenuOpen, editor]);
  const button = (label: string, icon: React.ReactNode, active: boolean, command: () => unknown, shortcut?: string) => (
    <Tooltip content={label} {...(shortcut ? { shortcut } : {})}>
      <Button
        variant="ghost"
        size="sm"
        className={selectionButtonClass}
        aria-label={label}
        aria-pressed={active}
        onPointerDown={event => event.preventDefault()}
        onClick={() => run(command)}
      >
        {icon}
      </Button>
    </Tooltip>
  );
  return (
    <TooltipProvider>
      <BubbleMenu
        onPointerDown={keepToolbarSelection}
        ref={toolbarRef}
        editor={editor}
        pluginKey={selectionToolbarPluginKey}
        {...(workspaceMain === null ? {} : { appendTo: workspaceMain })}
        className="selection-toolbar fixed! z-[26] flex w-max max-w-[min(var(--selection-toolbar-available-width,calc(100vw-1rem)),calc(100vw-1rem))] items-center gap-0.5 rounded-da-tile da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] p-1 font-da-ui text-da-ink transition-none max-sm:max-w-[calc(100vw-1rem)] max-sm:flex-nowrap max-sm:justify-start max-sm:overflow-x-auto [-ms-overflow-style:none] [scrollbar-width:none] [&::-webkit-scrollbar]:hidden sm:flex-wrap sm:justify-center"
        role="toolbar"
        aria-label={editor.isEditable ? '文字格式' : '引用选区'}
        updateDelay={120}
        resizeDelay={100}
        shouldShow={({ element, from, state: current, to, view }) =>
          isTextSelection(current.selection) &&
          from < to &&
          current.doc.textBetween(from, to).trim().length > 0 &&
          dismissedSelectionRef.current !== `${from}:${to}` &&
          !composingRef.current &&
          !isComposing() &&
          (view.hasFocus() ||
            element.contains(document.activeElement) ||
            anySubmenuOpenRef.current ||
            (!editor.isEditable && view.dom.contains(window.getSelection()?.anchorNode ?? null)))
        }
        options={bubbleOptions}
      >
        <motion.div
          data-slot="selection-toolbar-surface"
          onPointerDown={keepToolbarSelection}
          initial={reduced ? false : { opacity: 0, scale: 0.97 }}
          animate={{ opacity: 1, scale: 1 }}
          transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
          className="flex w-max max-w-full items-center gap-0.5 max-sm:flex-nowrap max-sm:justify-start sm:flex-wrap sm:justify-center"
        >
          {editor.isEditable ? (
            <>
              <DropdownMenu
                modal={false}
                onOpenChange={open => {
                  if (!open || !isComposing()) setMenuOpen(open);
                }}
                open={menuOpen}
              >
                <Tooltip content="段落类型">
                  <DropdownMenuTrigger asChild>
                    <Button variant="ghost" size="sm" className={selectionButtonClass} aria-label="段落类型">
                      {state.paragraph}
                      <ChevronDown aria-hidden />
                    </Button>
                  </DropdownMenuTrigger>
                </Tooltip>
                <DropdownMenuContent
                  aria-label="段落类型"
                  collisionPadding={8}
                  portalContainer={portalContainer}
                  data-selection-toolbar-overlay=""
                  onCloseAutoFocus={event => restoreEditorFocusOnClose(event, editor, isComposing)}
                  onKeyDownCapture={event => {
                    if (isImeComposing(event) || isComposing()) event.stopPropagation();
                  }}
                >
                  {paragraphTypes.map(([label, type, level]) => (
                    <DropdownMenuItem
                      key={label}
                      className={state.paragraph === label ? 'bg-da-well font-medium text-da-accent-fg' : undefined}
                      onSelect={() =>
                        run(() => {
                          return type === 'codeBlock'
                            ? editor.chain().focus().setCodeBlock().run()
                            : editor.chain().focus().convertSelectedBlocks(type, level).run();
                        })
                      }
                    >
                      {label}
                    </DropdownMenuItem>
                  ))}
                </DropdownMenuContent>
              </DropdownMenu>
              <span role="separator" className={toolbarDividerClass} />
              {button('加粗', <Bold aria-hidden />, state.bold, () => editor.chain().focus().toggleBold().run(), '⌘B')}
              {button(
                '斜体',
                <Italic aria-hidden />,
                state.italic,
                () => editor.chain().focus().toggleItalic().run(),
                '⌘I',
              )}
              {button(
                '下划线',
                <Underline aria-hidden />,
                state.underline,
                () => editor.chain().focus().toggleUnderline().run(),
                '⌘U',
              )}
              {button(
                '删除线',
                <Strikethrough aria-hidden />,
                state.strike,
                () => editor.chain().focus().toggleStrike().run(),
                '⌘⇧X',
              )}
              {button(
                '行内代码',
                <Code aria-hidden />,
                state.code,
                () => editor.chain().focus().toggleCode().run(),
                '⌘E',
              )}
              <span role="separator" className={toolbarDividerClass} />
              <SelectionColorPopover
                editor={editor}
                open={colorOpen}
                onOpenChange={setColorOpen}
                isComposing={isComposing}
                textColor={state.textColor}
                highlight={state.highlight}
                highlightColor={state.highlightColor}
                buttonClassName={selectionButtonClass}
                portalContainer={portalContainer}
                run={run}
              />
              <LinkPopover
                editor={editor}
                open={linkOpen}
                onOpenChange={open => {
                  if (!open || !isComposing()) setLinkOpen(open);
                }}
                isComposing={isComposing}
                portalContainer={portalContainer}
              >
                <Button
                  variant="ghost"
                  size="sm"
                  className={selectionButtonClass}
                  aria-label={state.link ? '编辑链接' : '添加链接'}
                  aria-pressed={state.link}
                >
                  <Link aria-hidden />
                </Button>
              </LinkPopover>
              {button('引用', <Quote aria-hidden />, state.quote, () =>
                editor.chain().focus().toggleBlockquote().run(),
              )}
              <SelectionToolbarMore
                editor={editor}
                isComposing={isComposing}
                open={moreOpen}
                onOpenChange={setMoreOpen}
                portalContainer={portalContainer}
              />
              {agent ? (
                <>
                  <span role="separator" className={toolbarDividerClass} />
                  <InlineAiPopover
                    editor={editor}
                    open={aiOpen}
                    onOpenChange={open => {
                      if (!open || !isComposing()) setAiOpen(open);
                    }}
                    isComposing={isComposing}
                    portalContainer={portalContainer}
                  >
                    <Button
                      size="sm"
                      variant="ghost"
                      className={`${selectionButtonClass} bg-da-accent-soft text-da-accent-fg hover:bg-da-action/40 hover:text-da-ink`}
                      aria-label="问 Agent"
                      aria-expanded={aiOpen}
                      onPointerDown={event => event.preventDefault()}
                    >
                      <Sparkles aria-hidden />
                    </Button>
                  </InlineAiPopover>
                </>
              ) : null}
            </>
          ) : (
            <Tooltip content="引用选区">
              <Button
                size="sm"
                variant="ghost"
                className={selectionButtonClass}
                aria-label="引用选区"
                onPointerDown={event => event.preventDefault()}
                onClick={async () => {
                  if (isComposing()) return;
                  const copied = await copyText(
                    editor.state.doc
                      .textBetween(state.from, state.to, '\n')
                      .split('\n')
                      .map(line => `> ${line}`)
                      .join('\n'),
                  );
                  setQuoteNotice(copied ? '已复制引用' : '无法复制引用，请检查剪贴板权限');
                }}
              >
                <Quote aria-hidden />
                引用选区
              </Button>
            </Tooltip>
          )}
          {quoteNotice ? (
            <span role="status" className="max-w-full px-2 text-xs text-da-ink-2">
              {quoteNotice}
            </span>
          ) : null}
        </motion.div>
      </BubbleMenu>
    </TooltipProvider>
  );
}

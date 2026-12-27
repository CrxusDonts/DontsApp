import {
  editorCodeHighlighter,
  normalizeSyntaxLanguage,
  syntaxLanguages,
} from '@dontsapp/editor/browser/syntax-languages';
import { Button } from '@dontsapp/ui/kit/button';
import CodeBlockLowlight from '@tiptap/extension-code-block-lowlight';
import { closeHistory } from '@tiptap/pm/history';
import { NodeSelection, Plugin } from '@tiptap/pm/state';
import { NodeViewContent, type NodeViewProps, NodeViewWrapper, ReactNodeViewRenderer } from '@tiptap/react';
import { ChevronRight as CaretRightIcon } from 'lucide-react';
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { useCopyState } from '../../../ui/copy-text';
import { downloadFile } from '../../../ui/download-file';
import { ImagePresentationFrame } from '../../assets/image-controls';
import {
  isDontsAppRichBlockLanguage,
  type MindMapBlockData,
  type MindMapLayout,
  parseMindMapMarkdown,
  RichBlockView,
  richBlockKindLabel,
  serializeMindMapMarkdown,
} from '../../rich-blocks';
import { useEditorEditable } from '../editability-context';
import { CodeBlockToolbar } from './code-block-toolbar';
import { MermaidPreview } from './mermaid-preview';
import '../editor-content.css';

type CopyStatus = 'copied' | 'failed' | null;

export function CodeBlockNodeView({ node, updateAttributes, editor, getPos }: NodeViewProps) {
  const editable = useEditorEditable(editor);
  const { state: copyState, copy: copyCodeText, reset: resetCopyStatus } = useCopyState(2500);
  const copyStatus: CopyStatus = copyState === 'copied' ? 'copied' : copyState === 'error' ? 'failed' : null;
  const [wrap, setWrap] = useState(false);
  const [collapsed, setCollapsed] = useState(false);
  const lineCount = node.textContent.split('\n').length;
  const canCollapse = lineCount > 16;
  const isCollapsed = canCollapse && collapsed;
  const language = normalizeSyntaxLanguage(node.attrs.language);
  const knownLanguage = syntaxLanguages.some(item => item.value === language);
  const isMermaid = language.toLowerCase() === 'mermaid';
  const isRichBlock = isDontsAppRichBlockLanguage(language);
  const isMindMap = language === 'dontsapp-mindmap';
  const isVisualBlock = isMermaid || isRichBlock;
  const visualKindLabel = isMermaid ? 'Mermaid' : isRichBlock ? richBlockKindLabel(language) : '代码块';
  const [view, setView] = useState<'source' | 'diagram'>(() => (node.textContent.trim() ? 'diagram' : 'source'));
  const showDiagram = isVisualBlock && view === 'diagram';
  const [svgUrl, setSvgUrl] = useState<string | null>(null);
  const [sourceDrawer, setSourceDrawer] = useState(false);
  const [viewInteracted, setViewInteracted] = useState(false);
  const focusSource = useRef(false);
  const blockRootRef = useRef<HTMLDivElement | null>(null);
  const preRef = useRef<HTMLPreElement | null>(null);
  const [scrollCue, setScrollCue] = useState({ left: false, right: false });

  const parsedMindMap = useMemo(
    () => (isMindMap ? parseMindMapMarkdown(node.textContent) : null),
    [isMindMap, node.textContent],
  );

  const commitMindMapSource = useCallback(
    (nextData: MindMapBlockData) => {
      const position = getPos();
      if (!editor.isEditable || typeof position !== 'number') return;
      const current = editor.state.doc.nodeAt(position);
      if (!current || current.type.name !== 'codeBlock' || current.attrs.blockId !== node.attrs.blockId) return;
      const nextSource = serializeMindMapMarkdown(nextData);
      if (nextSource === current.textContent) return;
      const tr = closeHistory(editor.state.tr).replaceWith(
        position + 1,
        position + current.nodeSize - 1,
        editor.state.schema.text(nextSource),
      );
      editor.view.dispatch(tr);
      editor.view.dispatch(closeHistory(editor.state.tr));
    },
    [editor, getPos, node.attrs.blockId],
  );

  const handleMindMapLayoutChange = useCallback(
    (layout: MindMapLayout) => {
      if (!parsedMindMap?.ok) return;
      commitMindMapSource({ ...parsedMindMap.data, layout });
    },
    [parsedMindMap, commitMindMapSource],
  );

  const handleExportMindMapSvg = useCallback(async () => {
    if (!parsedMindMap?.ok) return;
    const [{ renderMindMapToSvg }, { resolveWorkspaceMindMapTheme }] = await Promise.all([
      import('@dontsapp/editor/browser/mindmap-svg-export'),
      import('@dontsapp/editor/browser/mindmap-adapter'),
    ]);
    const { tokens } = resolveWorkspaceMindMapTheme(blockRootRef.current);
    const svg = renderMindMapToSvg(parsedMindMap.data, tokens);
    downloadFile(svg, 'mindmap.svg');
  }, [parsedMindMap]);

  useLayoutEffect(() => {
    if (!focusSource.current || showDiagram || isCollapsed) return;
    focusSource.current = false;
    const position = getPos();
    if (editor.isEditable && typeof position === 'number') {
      editor.commands.setTextSelection(position + 1);
      editor.view.focus();
    }
  }, [editor, getPos, showDiagram, isCollapsed]);

  useEffect(() => {
    const revealSelection = () => {
      const position = getPos();
      const { selection } = editor.state;
      if (
        editor.isEditable &&
        editor.view.hasFocus() &&
        editor.view.dom.ownerDocument.activeElement === editor.view.dom &&
        typeof position === 'number' &&
        selection.$from.parent.type.name === 'codeBlock' &&
        selection.to > position &&
        selection.from < position + node.nodeSize
      ) {
        setCollapsed(false);
        if (isVisualBlock && !sourceDrawer) setView('source');
      }
    };
    editor.on('selectionUpdate', revealSelection);
    editor.on('focus', revealSelection);
    return () => {
      editor.off('selectionUpdate', revealSelection);
      editor.off('focus', revealSelection);
    };
  }, [editor, getPos, isVisualBlock, node.nodeSize, sourceDrawer]);

  const syncScrollCue = useCallback(() => {
    const pre = preRef.current;
    if (!pre || wrap || (showDiagram && !sourceDrawer) || (!isVisualBlock && isCollapsed)) {
      setScrollCue(prev => (prev.left || prev.right ? { left: false, right: false } : prev));
      return;
    }
    const left = pre.scrollLeft > 1;
    const right = pre.scrollLeft + pre.clientWidth < pre.scrollWidth - 1;
    setScrollCue(prev => (prev.left === left && prev.right === right ? prev : { left, right }));
  }, [wrap, showDiagram, sourceDrawer, isVisualBlock, isCollapsed]);

  useLayoutEffect(() => {
    syncScrollCue();
  }, [syncScrollCue, node.textContent]);

  useEffect(() => {
    const pre = preRef.current;
    if (!pre || typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver(syncScrollCue);
    observer.observe(pre);
    if (pre.firstElementChild) observer.observe(pre.firstElementChild);
    return () => observer.disconnect();
  }, [syncScrollCue]);

  const changeView = (next: 'source' | 'diagram') => {
    setViewInteracted(true);
    focusSource.current = next === 'source';
    if (next === 'source') setCollapsed(false);
    setSourceDrawer(false);
    setView(next);
    const position = getPos();
    if (editor.isEditable && typeof position === 'number') {
      // Never leave a text cursor in a hidden contentDOM.
      if (next === 'diagram') {
        editor.commands.setNodeSelection(position);
        // When a toolbar button owns focus, WebKit leaves the native caret
        // in the old source. Don't let the next click restore that hidden caret.
        const pre = preRef.current;
        const range = pre?.ownerDocument.getSelection();
        if (pre && range?.isCollapsed && pre.contains(range.anchorNode)) range.removeAllRanges();
      }
    }
  };

  useEffect(() => resetCopyStatus(), [node.textContent, resetCopyStatus]);

  const toggleSourceDrawer = () => {
    setViewInteracted(true);
    const position = getPos();
    if (sourceDrawer && editor.isEditable && typeof position === 'number') editor.commands.setNodeSelection(position);
    setSourceDrawer(value => !value);
  };

  const toggleCollapsed = () => {
    setViewInteracted(true);
    const position = getPos();
    if (!isCollapsed && editor.isEditable && typeof position === 'number') {
      editor.commands.setNodeSelection(position);
    }
    if (isCollapsed) focusSource.current = true;
    setCollapsed(!isCollapsed);
  };

  const copyCode = () => copyCodeText(node.textContent);

  return (
    <NodeViewWrapper
      className="code-block-node"
      data-collapsed={isCollapsed}
      data-wrap={wrap}
      data-blockid={node.attrs.blockId}
      data-language={language || undefined}
      role="group"
      aria-label="代码块"
    >
      <ImagePresentationFrame
        gestureKey={`${node.attrs.blockId}:${language}`}
        label={visualKindLabel}
        width={node.attrs.widthPercent ?? 100}
        alignment={node.attrs.alignment ?? 'left'}
        height={node.attrs.blockHeight}
        allowEditing
        editable={editable}
        editor={editor}
        getPos={getPos}
        onChange={attrs => {
          const position = getPos();
          if (typeof position !== 'number' || !editor.isEditable) return;
          const current = editor.state.doc.nodeAt(position);
          if (!current || current.attrs.blockId !== node.attrs.blockId) return;
          const transaction = closeHistory(editor.state.tr).setNodeMarkup(position, undefined, {
            ...current.attrs,
            ...attrs,
          });
          transaction.setSelection(NodeSelection.create(transaction.doc, position));
          editor.view.dispatch(transaction);
          editor.view.dispatch(closeHistory(editor.state.tr));
        }}
      >
        <div
          ref={blockRootRef}
          className={`code-block overflow-hidden rounded-da-tile border-[0.5px] border-solid ${isVisualBlock ? 'mermaid-block border-da-hairline bg-da-reading-surface-solid text-da-ink' : 'border-da-hairline bg-da-code-bg text-da-code-fg'}`}
          data-view-interacted={viewInteracted || undefined}
          data-collapsed={isCollapsed}
          data-wrap={wrap}
          data-language={language || undefined}
        >
          <CodeBlockToolbar
            editable={editable}
            language={language}
            knownLanguage={knownLanguage}
            isMermaid={isMermaid}
            isRichBlock={isRichBlock}
            isMindMap={isMindMap}
            isVisualBlock={isVisualBlock}
            visualKindLabel={visualKindLabel}
            showDiagram={showDiagram}
            sourceDrawer={sourceDrawer}
            wrap={wrap}
            canCollapse={canCollapse}
            isCollapsed={isCollapsed}
            copyStatus={copyStatus}
            svgUrl={svgUrl}
            mindMapData={parsedMindMap?.ok ? parsedMindMap.data : null}
            onLanguageChange={resolved => {
              const normalizedNext = normalizeSyntaxLanguage(resolved);
              const nextIsVisual = normalizedNext === 'mermaid' || isDontsAppRichBlockLanguage(normalizedNext);
              updateAttributes({ language: resolved });
              const position = getPos();
              if (nextIsVisual && view === 'diagram' && editor.isEditable && typeof position === 'number') {
                editor.commands.setNodeSelection(position);
              }
            }}
            onViewChange={changeView}
            onMindMapLayoutChange={handleMindMapLayoutChange}
            onExportMindMapSvg={() => void handleExportMindMapSvg()}
            onCopyCode={() => void copyCode()}
            onToggleWrap={() => setWrap(value => !value)}
            onToggleSourceDrawer={toggleSourceDrawer}
            onToggleCollapsed={toggleCollapsed}
          />
          {copyStatus === 'failed' ? (
            <p
              className="block-feedback flex min-h-32 flex-wrap items-center justify-center gap-3 m-0 rounded-da-tile border border-dashed p-4 text-sm wrap-anywhere border-da-danger bg-da-danger-tint text-da-danger"
              contentEditable={false}
              role="alert"
            >
              复制失败，请手动选择代码
            </p>
          ) : null}
          {isVisualBlock ? (
            <div
              className="state-switch-panel media-block-viewport"
              contentEditable={false}
              hidden={!showDiagram}
              // Image descendants are not treated as buttons by the node view's default
              // stopEvent. Keep their mousedown out of ProseMirror's selection handling.
              onMouseDownCapture={event => event.stopPropagation()}
            >
              {isMermaid ? (
                <MermaidPreview source={node.textContent} active={showDiagram} onRendered={setSvgUrl} />
              ) : (
                <RichBlockView
                  language={language}
                  source={node.textContent}
                  editable={isMindMap && editable}
                  fillHeight={isMindMap && node.attrs.blockHeight != null}
                  onMindMapChange={isMindMap && editable ? commitMindMapSource : undefined}
                  onMindMapUndo={
                    isMindMap && editable
                      ? () => {
                          editor.commands.undo();
                        }
                      : undefined
                  }
                  onMindMapRedo={
                    isMindMap && editable
                      ? () => {
                          editor.commands.redo();
                        }
                      : undefined
                  }
                  onMindMapLayoutChange={isMindMap && editable ? handleMindMapLayoutChange : undefined}
                />
              )}
            </div>
          ) : null}
          {(isMermaid && (!showDiagram || sourceDrawer)) || isRichBlock ? (
            <div className="mermaid-source-footer" contentEditable={false}>
              <Button
                variant="ghost"
                size="sm"
                type="button"
                aria-expanded={showDiagram ? sourceDrawer : true}
                onClick={() => (showDiagram ? toggleSourceDrawer() : changeView('diagram'))}
              >
                <CaretRightIcon
                  size={14}
                  aria-hidden="true"
                  className="transition-transform duration-(--da-spring-snappy-dur) ease-(--da-spring-snappy) motion-reduce:transition-none"
                />
                {isMermaid
                  ? showDiagram
                    ? sourceDrawer
                      ? '收起 Mermaid DSL 片段'
                      : '查看嵌入式 Mermaid DSL 片段'
                    : '返回图表预览'
                  : showDiagram
                    ? sourceDrawer
                      ? '收起源码片段'
                      : '编辑源码'
                    : '返回视图预览'}
              </Button>
              <span>
                {isMermaid ? `${lineCount} 行指令` : isMindMap ? `${lineCount} 行大纲` : `${lineCount} 行 JSON`}
              </span>
            </div>
          ) : null}
          <pre
            ref={preRef}
            className="state-switch-panel media-block-viewport"
            data-scroll-left={scrollCue.left || undefined}
            data-scroll-right={scrollCue.right || undefined}
            onScroll={syncScrollCue}
            hidden={(showDiagram && !sourceDrawer) || (!isVisualBlock && isCollapsed)}
          >
            <NodeViewContent<'code'>
              as="code"
              style={{ whiteSpace: wrap ? 'pre-wrap' : 'pre', overflowWrap: wrap ? 'anywhere' : 'normal' }}
            />
          </pre>
          {!isVisualBlock ? (
            <div
              className="code-block-footer flex min-w-0 items-center justify-between gap-1 border-t-[0.5px] border-da-hairline bg-da-code-head px-3 py-1 font-da-ui text-[11px] text-da-code-muted [&_button]:text-da-code-fg [&_button:hover]:bg-da-hover [&_button:hover]:text-da-code-fg"
              contentEditable={false}
            >
              <span className="tabular-nums">
                {lineCount} 行代码 · {new TextEncoder().encode(node.textContent).length} 字节 · UTF-8
              </span>
              {canCollapse ? (
                <Button variant="ghost" size="sm" type="button" aria-expanded={!isCollapsed} onClick={toggleCollapsed}>
                  {isCollapsed ? '展开代码' : '收起代码'}
                </Button>
              ) : null}
            </div>
          ) : null}
        </div>
      </ImagePresentationFrame>
    </NodeViewWrapper>
  );
}

const CodeBlockWithNodeView = CodeBlockLowlight.configure({
  lowlight: editorCodeHighlighter,
  enableTabIndentation: true,
  tabSize: 4,
}).extend({
  priority: 1_000,

  addKeyboardShortcuts() {
    return {
      ...this.parent?.(),
      Escape: () => this.editor.commands.exitCode(),
      'Mod-Enter': () => this.editor.commands.exitCode(),
    };
  },

  addProseMirrorPlugins() {
    return [
      ...(this.parent?.() ?? []),
      new Plugin({
        props: {
          createSelectionBetween(view, anchor, head) {
            // WebKit can report a selected visual block as the full text of
            // its hidden code. Keep the node selection until the source is
            // visible or the user actually moves the caret.
            const selection = view.state.selection;
            if (!(selection instanceof NodeSelection) || selection.node.type.name !== 'codeBlock') return null;
            const [start, end] = anchor.pos <= head.pos ? [anchor, head] : [head, anchor];
            if (start.pos !== selection.from + 1) return null;
            // Safari may normalize the far edge to offset 0 in the next paragraph.
            const nextStart = end.pos === selection.to + 1 && end.parentOffset === 0;
            if (end.pos !== selection.to - 1 && !nextStart) return null;
            const node = view.nodeDOM(selection.from);
            return node instanceof HTMLElement && node.querySelector('.mermaid-block > pre[hidden]') ? selection : null;
          },
        },
      }),
    ];
  },

  addNodeView() {
    return ReactNodeViewRenderer(CodeBlockNodeView, {
      stopEvent: ({ event }) => {
        const target = event.target;
        if (!(target instanceof Element)) return false;
        if (target.closest('[data-node-view-content]')) return false;
        if (target.closest('.da-mm-interactive')) return true;
        if (target.closest('.code-block-toolbar, .mermaid-source-footer, .block-feedback')) return true;
        return (
          target.closest(
            'button, input, textarea, select, a, [role="button"], [role="radio"], [role="menuitem"], [role="combobox"], [role="option"]',
          ) !== null
        );
      },
    });
  },
});

export function createCodeBlockNodeViewExtension() {
  return CodeBlockWithNodeView;
}

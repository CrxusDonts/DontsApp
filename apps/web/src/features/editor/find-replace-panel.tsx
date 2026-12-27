import { isFindShortcut } from '@dontsapp/editor/browser/find-shortcut';
import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { revealDetailsAt } from '@dontsapp/editor/browser/reveal-details';
import {
  keepFindPanelFocus,
  placeCaretAfterFindResult,
  revealFindResult,
} from '@dontsapp/editor/browser/reveal-find-result';
import { Button, IconButton } from '@dontsapp/ui/kit/button';
import { Checkbox } from '@dontsapp/ui/kit/checkbox';
import { Input } from '@dontsapp/ui/kit/input';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import { closeHistory } from '@tiptap/pm/history';
import { type Editor, useEditorState } from '@tiptap/react';
import { ChevronDown, ChevronUp, X } from 'lucide-react';
import { motion } from 'motion/react';
import { type RefObject, useEffect, useRef, useState } from 'react';

export function FindReplacePanel({
  editor,
  input,
  onClose,
  isComposing,
}: {
  editor: Editor;
  input: RefObject<HTMLInputElement | null>;
  onClose: () => void;
  isComposing: () => boolean;
}) {
  const [query, setQuery] = useState(() =>
    editor.state.selection.empty
      ? ''
      : editor.state.doc.textBetween(editor.state.selection.from, editor.state.selection.to, ' ').slice(0, 200),
  );
  const [replacement, setReplacement] = useState('');
  const [notice, setNotice] = useState('');
  const panel = useRef<HTMLElement>(null);
  const composing = useRef(false);
  const reduced = usePrefersReducedMotion();
  const state = useEditorState({
    editor,
    selector: ({ editor: current }) => ({
      results: current.storage.findAndReplace.results,
      index: current.storage.findAndReplace.currentIndex,
      caseSensitive: current.storage.findAndReplace.caseSensitive,
    }),
  });
  const deleting = replacement === '' && state.results.length > 0;
  const revealCurrent = (emphasize = false) => {
    if (panel.current) revealFindResult(editor, panel.current, emphasize);
  };
  const search = (value: string) => {
    // 取消组字也会收到 compositionend，重复设置相同关键词会跳回第一处。
    if (editor.storage.findAndReplace.searchTerm !== value) editor.commands.setSearchTerm(value);
    setNotice('');
    revealCurrent();
  };
  useEffect(() => {
    search(query);
    input.current?.focus({ preventScroll: true });
    input.current?.select();
    return () => {
      if (!editor.isDestroyed) editor.commands.clearSearch();
    };
  }, [editor]);
  const navigate = (direction: -1 | 1) => {
    if (composing.current || isComposing()) return;
    const { results, currentIndex } = editor.storage.findAndReplace;
    if (!results.length) return;
    const next = ((currentIndex ?? 0) + direction + results.length) % results.length;
    revealDetailsAt(editor, results[next]!.from);
    if (direction > 0) editor.commands.goToNextResult();
    else editor.commands.goToPreviousResult();
    revealCurrent(true);
    keepFindPanelFocus(editor, panel.current);
  };
  const replace = (all: boolean) => {
    if (!editor.isEditable || composing.current || isComposing() || !state.results.length) return;
    const count = all ? state.results.length : 1;
    editor.commands.setReplaceTerm(replacement);
    const chain = editor.chain().command(({ tr }) => {
      closeHistory(tr);
      return true;
    });
    if (all) chain.replaceAll().run();
    else chain.replace().run();
    editor.view.dispatch(closeHistory(editor.state.tr).setMeta('addToHistory', false));
    setNotice(`已${deleting ? '删除' : '替换'} ${count} 处，可撤销`);
    revealCurrent(true);
    keepFindPanelFocus(editor, panel.current);
  };
  const close = () => {
    if (composing.current || isComposing()) return;
    onClose();
    editor.view.focus();
  };
  const editHere = () => {
    if (composing.current || isComposing()) return;
    if (placeCaretAfterFindResult(editor)) close();
  };
  return (
    <section
      ref={panel}
      tabIndex={-1}
      data-find-replace
      className="find-replace-panel pointer-coarse:[&_button:not([role=checkbox])]:min-h-11 sticky top-2 z-30 mb-3 ml-auto w-[26rem] max-w-full max-h-[46dvh] overflow-y-auto rounded-da-panel da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] p-3 font-da-ui text-xs text-da-ink-2 transition-none"
      aria-label="查找与替换"
      onKeyDown={event => {
        if (isImeComposing(event) || composing.current || isComposing()) return;
        if (isFindShortcut(event)) {
          event.preventDefault();
          input.current?.focus({ preventScroll: true });
          input.current?.select();
        }
        if (event.key === 'Escape') {
          event.preventDefault();
          event.stopPropagation();
          close();
        }
        if (event.key === 'Enter' && event.target instanceof HTMLInputElement) {
          event.preventDefault();
          event.stopPropagation();
          if (event.metaKey || event.ctrlKey) editHere();
          else navigate(event.shiftKey ? -1 : 1);
        }
      }}
    >
      <motion.div
        data-slot="find-replace-surface"
        className="grid gap-2.5"
        initial={reduced ? false : { opacity: 0, scale: 0.97 }}
        animate={{ opacity: 1, scale: 1 }}
        transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
      >
        <div className="flex items-center gap-1">
          <Input
            ref={input}
            aria-label="查找"
            value={query}
            placeholder="查找当前文档"
            maxLength={500}
            onCompositionStart={() => {
              composing.current = true;
            }}
            onCompositionEnd={event => {
              composing.current = false;
              search(event.currentTarget.value);
            }}
            onChange={event => {
              setQuery(event.target.value);
              if (!composing.current) search(event.target.value);
            }}
          />
          <IconButton
            label="上一处"
            title="上一处"
            size="sm"
            icon={<ChevronUp />}
            disabled={!state.results.length}
            onClick={() => navigate(-1)}
          />
          <IconButton
            label="下一处"
            title="下一处"
            size="sm"
            icon={<ChevronDown />}
            disabled={!state.results.length}
            onClick={() => navigate(1)}
          />
          <IconButton label="关闭查找替换" title="关闭查找替换" size="sm" icon={<X />} onClick={close} />
        </div>
        <div className="flex items-center gap-1.5">
          <Input
            aria-label="替换为"
            value={replacement}
            placeholder="替换为"
            aria-description="留空时删除匹配文字"
            onCompositionStart={() => {
              composing.current = true;
            }}
            onCompositionEnd={() => {
              composing.current = false;
            }}
            onChange={event => setReplacement(event.target.value)}
          />
          <Button
            size="sm"
            variant={state.results.length > 0 && !deleting ? 'primary' : 'secondary'}
            disabled={!state.results.length}
            onClick={() => replace(false)}
          >
            {deleting ? '删除当前' : '替换当前'}
          </Button>
          <Button size="sm" disabled={!state.results.length} onClick={() => replace(true)}>
            {deleting ? '全部删除' : '全部替换'}
          </Button>
        </div>
        <div className="flex flex-wrap items-center justify-between gap-x-2 gap-y-1">
          <output
            hidden={!!notice && !state.results.length}
            aria-label="查找结果"
            aria-live="polite"
            className="tabular-nums"
          >
            {state.results.length
              ? `${(state.index ?? 0) + 1} / ${state.results.length}`
              : query
                ? '无匹配结果'
                : '输入查找内容'}
          </output>
          <span role="status" className="text-da-success empty:hidden">
            {notice}
          </span>
          <label className="flex items-center gap-1.5">
            <Checkbox
              checked={state.caseSensitive}
              onCheckedChange={checked => {
                if (composing.current || isComposing()) return;
                setNotice('');
                editor.commands.setCaseSensitive(checked === true);
                revealCurrent();
              }}
            />
            区分大小写
          </label>
          <Button
            variant="ghost"
            size="sm"
            title="从匹配文字后继续写（⌘/Ctrl+Enter）"
            aria-keyshortcuts="Meta+Enter Control+Enter"
            disabled={!state.results.length}
            onClick={editHere}
          >
            在此编辑
          </Button>
        </div>
      </motion.div>
    </section>
  );
}

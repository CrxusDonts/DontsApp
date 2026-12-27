import { documentLinkTarget, normalizeSafeLink } from '@dontsapp/editor';
import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { type ActiveLink, findLink } from '@dontsapp/editor/browser/link-range';
import { Button } from '@dontsapp/ui/kit/button';
import { Input } from '@dontsapp/ui/kit/input';
import { DA_SPRINGS, usePrefersReducedMotion } from '@dontsapp/ui/kit/motion';
import type { Editor } from '@tiptap/react';
import { Check, Copy, ExternalLink, Link2, Pencil, Unlink } from 'lucide-react';
import { motion } from 'motion/react';
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { copyText } from '../../../ui/copy-text';
import { useAnchoredPanel } from '../../../ui/use-anchored-panel';

interface LinkHoverCardProps {
  editor: Editor;
  isComposing: () => boolean;
  appOrigin?: string | undefined;
  onOpenDocument?: ((id: string, block?: string) => void) | undefined;
}

export function LinkHoverCard({ editor, isComposing, appOrigin, onOpenDocument }: LinkHoverCardProps) {
  const [activeLink, setActiveLink] = useState<ActiveLink | null>(null);
  const [editing, setEditing] = useState(false);
  const [draftUrl, setDraftUrl] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);
  const [copyFailed, setCopyFailed] = useState(false);
  const { refs, floatingStyles } = useAnchoredPanel(!!activeLink, activeLink?.anchor ?? null);
  const cardRef = refs.floating;
  const inputRef = useRef<HTMLInputElement>(null);
  const editButtonRef = useRef<HTMLButtonElement>(null);
  const returnToEditButton = useRef(false);
  const inputComposing = useRef(false);
  const activeLinkRef = useRef<ActiveLink | null>(null);
  const copyTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const reduced = usePrefersReducedMotion();
  activeLinkRef.current = activeLink;

  const close = useCallback(
    (refocusEditor = false) => {
      clearTimeout(copyTimer.current);
      setActiveLink(null);
      setEditing(false);
      setError(null);
      setCopied(false);
      setCopyFailed(false);
      if (refocusEditor && !editor.isDestroyed && !isComposing()) {
        editor.view.focus();
      }
    },
    [editor, isComposing],
  );

  useEffect(() => {
    return () => clearTimeout(copyTimer.current);
  }, []);

  useEffect(() => {
    const root = editor.view.dom;

    const handleClick = (event: MouseEvent) => {
      if (
        !editor.isEditable ||
        event.defaultPrevented ||
        event.button !== 0 ||
        event.metaKey ||
        event.ctrlKey ||
        event.shiftKey ||
        event.altKey ||
        isComposing() ||
        editor.view.composing
      ) {
        return;
      }

      const target =
        event.target instanceof Element
          ? event.target.closest<HTMLAnchorElement>('a[href]:not([data-internal-link])')
          : null;
      if (!target || !root.contains(target)) {
        if (activeLinkRef.current !== null) close();
        return;
      }

      const resolved = findLink(editor, target);
      if (!resolved) {
        close();
        return;
      }

      event.preventDefault();
      clearTimeout(copyTimer.current);
      setCopied(false);
      setCopyFailed(false);
      setEditing(false);
      setError(null);
      setDraftUrl(resolved.href);
      setActiveLink(resolved);
    };

    const handleCompositionStart = () => {
      if (activeLinkRef.current !== null) close();
    };

    root.addEventListener('click', handleClick);
    root.addEventListener('compositionstart', handleCompositionStart);
    return () => {
      root.removeEventListener('click', handleClick);
      root.removeEventListener('compositionstart', handleCompositionStart);
    };
  }, [editor, isComposing, close]);

  useEffect(() => {
    if (activeLink === null) return;

    const handleTransaction = ({ transaction }: { transaction: Editor['state']['tr'] }) => {
      if (!editor.isEditable || !editor.state.selection.empty) {
        close();
        return;
      }
      if (!transaction.docChanged) return;
      setActiveLink(current => {
        if (current === null) return null;
        const from = transaction.mapping.map(current.from, 1);
        const to = transaction.mapping.map(current.to, -1);
        if (from >= to || to > editor.state.doc.content.size) return null;
        return { ...current, from, to };
      });
    };

    const handlePointerDown = (event: PointerEvent) => {
      const target = event.target as Node | null;
      if (!target) return;
      if (cardRef.current?.contains(target)) return;
      if (activeLinkRef.current?.anchor.contains(target)) return;
      close();
    };

    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key !== 'Escape') return;
      if (isImeComposing(event) || inputComposing.current || isComposing()) return;
      event.preventDefault();
      event.stopPropagation();
      close(true);
    };

    const handleViewportChange = (event: Event) => {
      if (event.target instanceof Node && cardRef.current?.contains(event.target)) return;
      close();
    };

    editor.on('transaction', handleTransaction);
    document.addEventListener('pointerdown', handlePointerDown, true);
    document.addEventListener('keydown', handleKeyDown, true);
    // Resizing for a mobile keyboard may scroll the document while the address is being edited.
    if (!editing) window.addEventListener('scroll', handleViewportChange, true);
    return () => {
      editor.off('transaction', handleTransaction);
      document.removeEventListener('pointerdown', handlePointerDown, true);
      document.removeEventListener('keydown', handleKeyDown, true);
      window.removeEventListener('scroll', handleViewportChange, true);
    };
  }, [activeLink, editing, editor, isComposing, close, cardRef]);

  useLayoutEffect(() => {
    if (editing) {
      inputRef.current?.focus({ preventScroll: true });
      inputRef.current?.select();
    } else if (returnToEditButton.current) {
      returnToEditButton.current = false;
      editButtonRef.current?.focus({ preventScroll: true });
    }
  }, [editing]);

  if (activeLink === null || !editor.isEditable || isComposing()) return null;

  const safeHref = normalizeSafeLink(activeLink.href);
  const target = onOpenDocument && documentLinkTarget(activeLink.href, appOrigin);
  const handleCopy = async () => {
    if (isComposing()) return;
    clearTimeout(copyTimer.current);
    const ok = await copyText(activeLink.href);
    setCopied(ok);
    setCopyFailed(!ok);
    copyTimer.current = setTimeout(
      () => {
        if (ok) setCopied(false);
        else setCopyFailed(false);
      },
      ok ? 1500 : 2000,
    );
  };

  const handleUnlink = () => {
    if (!editor.isEditable || editor.isDestroyed || isComposing()) return;
    const linkType = editor.state.schema.marks.link;
    if (!linkType) return;
    const { from, to } = activeLink;
    if (from < to && to <= editor.state.doc.content.size) {
      editor.view.dispatch(editor.state.tr.removeMark(from, to, linkType));
    }
    close(true);
  };

  const handleSaveEdit = () => {
    if (!editor.isEditable || editor.isDestroyed || inputComposing.current || isComposing()) return;
    const normalized = normalizeSafeLink(draftUrl);
    if (normalized === null) {
      setError('请输入有效的 HTTP、HTTPS 或邮件链接');
      inputRef.current?.focus();
      return;
    }
    const linkType = editor.state.schema.marks.link;
    if (!linkType) return;
    const { from, to } = activeLink;
    if (from < to && to <= editor.state.doc.content.size) {
      editor.view.dispatch(
        editor.state.tr
          .removeMark(from, to, linkType)
          .addMark(from, to, linkType.create({ ...activeLink.mark.attrs, href: normalized })),
      );
    }
    close(true);
  };

  return createPortal(
    <div
      ref={refs.setFloating}
      role="dialog"
      aria-label="链接操作"
      className="link-hover-card max-h-(--available-height) overflow-auto fixed z-[85] box-border w-[min(360px,calc(100vw-16px))] rounded-da-panel da-glass-chrome [--da-elevation:var(--da-shadow-overlay)] p-3 font-da-ui text-[12.5px] text-da-ink transition-none"
      style={floatingStyles}
    >
      {editing ? (
        <motion.form
          key="edit"
          initial={reduced ? false : { opacity: 0, scale: 0.97 }}
          animate={{ opacity: 1, scale: 1 }}
          transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
          className="grid gap-2"
          onSubmit={event => {
            event.preventDefault();
            handleSaveEdit();
          }}
          onKeyDownCapture={event => {
            if (isImeComposing(event) || inputComposing.current || isComposing()) event.stopPropagation();
          }}
        >
          <label htmlFor="link-hover-card-input" className="text-[11px] font-medium text-da-fg-muted">
            编辑链接地址
          </label>
          <Input
            ref={inputRef}
            id="link-hover-card-input"
            type="text"
            inputMode="url"
            aria-label="链接地址"
            aria-invalid={error === null ? undefined : true}
            aria-describedby={error === null ? undefined : 'link-hover-card-error'}
            placeholder="https://example.com"
            value={draftUrl}
            onCompositionStart={() => {
              inputComposing.current = true;
            }}
            onCompositionEnd={() => {
              inputComposing.current = false;
            }}
            onChange={event => {
              setDraftUrl(event.currentTarget.value);
              setError(null);
            }}
          />
          {error ? (
            <p id="link-hover-card-error" role="alert" className="m-0 text-[11.5px] text-da-danger">
              {error}
            </p>
          ) : null}
          <div className="flex items-center justify-end gap-1.5">
            <Button
              size="sm"
              type="button"
              variant="ghost"
              className="h-7 rounded-da-ribbon px-2.5 text-[12px]"
              onClick={() => {
                returnToEditButton.current = true;
                setEditing(false);
                setError(null);
                setDraftUrl(activeLink.href);
              }}
            >
              取消
            </Button>
            <Button size="sm" type="submit" variant="primary" className="h-7 rounded-da-ribbon px-3 text-[12px]">
              保存
            </Button>
          </div>
        </motion.form>
      ) : (
        <motion.div
          key="view"
          initial={reduced ? false : { opacity: 0, scale: 0.97 }}
          animate={{ opacity: 1, scale: 1 }}
          transition={reduced ? { duration: 0 } : DA_SPRINGS.snappy}
          className="grid gap-2"
        >
          <div className="flex items-start gap-1.5 px-1">
            <Link2 aria-hidden className="mt-0.5 size-3.5 shrink-0 text-da-fg-faint" />
            <span className="min-w-0 flex-1 break-all font-mono text-[11.5px] leading-snug text-da-fg-muted">
              {activeLink.href}
            </span>
          </div>
          <div className="flex flex-wrap items-center gap-1 border-t-[0.5px] border-da-hairline pt-2">
            {safeHref ? (
              <a
                href={safeHref}
                target="_blank"
                rel="noopener noreferrer"
                className="inline-flex h-7 items-center gap-1 rounded-da-ribbon px-2.5 text-[12px] font-medium text-da-accent-fg no-underline transition-colors hover:bg-da-accent-soft"
                onClick={event => {
                  if (target && !event.metaKey && !event.ctrlKey && !event.shiftKey && !event.altKey) {
                    event.preventDefault();
                    onOpenDocument?.(target.documentId, target.block);
                  }
                  close();
                }}
              >
                <ExternalLink aria-hidden className="size-3.5" />
                打开
              </a>
            ) : null}
            <Button
              type="button"
              size="sm"
              variant="ghost"
              className="h-7 gap-1 rounded-da-ribbon px-2.5 text-[12px] text-da-ink-2 hover:bg-da-well hover:text-da-ink"
              aria-label="复制链接"
              onMouseDown={event => event.preventDefault()}
              onClick={() => void handleCopy()}
            >
              {copied ? (
                <Check aria-hidden className="size-3.5 text-da-success" />
              ) : (
                <Copy aria-hidden className="size-3.5" />
              )}
              {copied ? '已复制' : '复制链接'}
            </Button>
            <Button
              ref={editButtonRef}
              type="button"
              size="sm"
              variant="ghost"
              className="h-7 gap-1 rounded-da-ribbon px-2.5 text-[12px] text-da-ink-2 hover:bg-da-well hover:text-da-ink"
              aria-label="编辑"
              onMouseDown={event => event.preventDefault()}
              onClick={() => {
                setDraftUrl(activeLink.href);
                setError(null);
                setEditing(true);
              }}
            >
              <Pencil aria-hidden className="size-3.5" />
              编辑
            </Button>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              className="ml-auto h-7 gap-1 rounded-da-ribbon px-2.5 text-[12px] text-da-ink-2 hover:bg-da-danger-tint hover:text-da-danger"
              aria-label="取消链接"
              onMouseDown={event => event.preventDefault()}
              onClick={handleUnlink}
            >
              <Unlink aria-hidden className="size-3.5" />
              取消链接
            </Button>
          </div>
          {copyFailed ? (
            <span role="status" className="px-1 text-[11px] text-da-danger">
              无法复制链接，请检查剪贴板权限
            </span>
          ) : null}
        </motion.div>
      )}
    </div>,
    document.body,
  );
}

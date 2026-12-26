import { normalizeSafeLink } from '@dontsapp/editor';
import { trackEditorPanel } from '@dontsapp/editor/browser/anchored-panel';
import { isImeComposing } from '@dontsapp/editor/browser/ime';
import { type ActiveLink, findLink } from '@dontsapp/editor/browser/link-range';
import { type Editor, getMarkRange } from '@tiptap/core';
import { closeHistory } from '@tiptap/pm/history';
import type { Transaction } from '@tiptap/pm/state';
import { copyEditorText } from './copy-text';

export function externalEditorLink(href: string): string | null {
  if (href.trim().startsWith('/')) return null;
  const normalized = normalizeSafeLink(href);
  if (!normalized) return null;
  const url = new URL(normalized);
  return url.username || url.password || (url.protocol === 'mailto:' && url.host) ? null : normalized;
}

export function bindLinkCard(
  currentEditor: () => Editor | undefined,
  isComposing: () => boolean,
  openLink: (href: string) => void,
  isDocumentLink: (href: string) => boolean,
) {
  let active: ActiveLink | undefined;
  let inputComposing = false;
  let copyTimer: ReturnType<typeof setTimeout> | undefined;
  let copying = false;
  const card = document.createElement('div');
  card.className = 'editor-link-card';
  card.hidden = true;
  card.setAttribute('role', 'dialog');
  card.setAttribute('aria-label', '链接操作');
  const url = document.createElement('div');
  url.className = 'editor-link-url';
  const actions = document.createElement('div');
  actions.className = 'editor-link-actions';
  const form = document.createElement('form');
  form.hidden = true;
  const address = document.createElement('input');
  address.type = 'text';
  address.inputMode = 'url';
  address.maxLength = 2048;
  address.setAttribute('aria-label', '链接地址');
  const formActions = document.createElement('div');
  formActions.className = 'editor-link-actions';
  const status = document.createElement('div');
  status.setAttribute('role', 'status');

  function available(): Editor | undefined {
    const editor = currentEditor();
    if (editor?.isEditable && !editor.isDestroyed && !editor.view.composing && !isComposing() && !inputComposing) {
      return editor;
    }
  }

  let stopPositioning: (() => void) | undefined;

  function close(refocus = false) {
    if (!active) return;
    stopPositioning?.();
    stopPositioning = undefined;
    active = undefined;
    inputComposing = false;
    copying = false;
    clearTimeout(copyTimer);
    card.hidden = true;
    if (refocus) available()?.view.focus();
  }

  function setEditing(editing: boolean) {
    if (!active) return;
    url.hidden = actions.hidden = editing;
    form.hidden = !editing;
    status.textContent = '';
    address.removeAttribute('aria-invalid');
    if (editing) {
      address.value = active.href;
      address.focus({ preventScroll: true });
      address.select();
    }
  }

  function commit(remove: boolean) {
    const editor = available();
    if (!editor || !active) return;
    const value = address.value.trim();
    const href = remove ? null : isDocumentLink(value) ? value : externalEditorLink(value);
    if (!remove && !href) {
      status.textContent = '请输入有效的 HTTP、HTTPS 或邮件链接';
      address.setAttribute('aria-invalid', 'true');
      address.focus({ preventScroll: true });
      return;
    }
    const { from, to, mark } = active;
    const range = getMarkRange(editor.state.doc.resolve(from), mark.type, mark.attrs);
    if (range?.from !== from || range.to !== to) {
      close(true);
      return;
    }
    const transaction = closeHistory(editor.state.tr).removeMark(from, to, mark).setMeta('preventAutolink', true);
    if (href) transaction.addMark(from, to, mark.type.create({ ...mark.attrs, href }));
    close();
    editor.view.dispatch(transaction);
    editor.view.dispatch(closeHistory(editor.state.tr).setMeta('addToHistory', false));
    editor.view.focus();
  }

  function button(label: string, run?: () => void) {
    const control = document.createElement('button');
    control.type = run ? 'button' : 'submit';
    control.textContent = label;
    if (run) control.addEventListener('click', run);
    return control;
  }

  const open = button('打开', () => {
    const href = active?.href;
    if (href && available()) {
      close(true);
      openLink(href);
    }
  });
  const copy = button('复制链接', () => {
    const target = active;
    if (!target || !available() || copying) return;
    copying = true;
    clearTimeout(copyTimer);
    void copyEditorText(target.href)
      .then(() => announceCopy(target, '已复制'))
      .catch(() => announceCopy(target, '无法复制链接，请手动选择地址。'));
  });
  function announceCopy(target: ActiveLink, message: string) {
    if (active !== target) return;
    copying = false;
    if (!form.hidden) return;
    status.textContent = message;
    copyTimer = setTimeout(() => {
      status.textContent = '';
    }, 1800);
  }
  const edit = button('编辑', () => {
    if (available()) setEditing(true);
  });
  actions.append(
    open,
    copy,
    edit,
    button('取消链接', () => commit(true)),
  );
  actions.addEventListener('pointerdown', event => event.preventDefault());
  formActions.append(
    button('取消', () => {
      if (!available()) return;
      setEditing(false);
      edit.focus({ preventScroll: true });
    }),
    button('保存'),
  );
  form.append(address, formActions);
  form.addEventListener('submit', event => {
    event.preventDefault();
    commit(false);
  });
  address.addEventListener('compositionstart', () => {
    inputComposing = true;
  });
  address.addEventListener('compositionend', () => {
    inputComposing = false;
  });
  address.addEventListener('input', () => {
    address.removeAttribute('aria-invalid');
    status.textContent = '';
  });
  address.addEventListener('keydown', event => {
    if (event.key === 'Enter' && (isImeComposing(event) || inputComposing)) event.preventDefault();
  });
  card.append(url, actions, form, status);
  document.body.append(card);

  document.addEventListener(
    'pointerdown',
    event => {
      if (
        active &&
        event.target instanceof Node &&
        !card.contains(event.target) &&
        !active.anchor.contains(event.target)
      )
        close();
    },
    true,
  );
  document.addEventListener(
    'keydown',
    event => {
      if (active && event.key === 'Escape' && !isImeComposing(event) && available()) {
        event.preventDefault();
        event.stopPropagation();
        close(true);
      }
    },
    true,
  );
  window.addEventListener(
    'scroll',
    event => {
      if (form.hidden && !(event.target instanceof Node && card.contains(event.target))) close();
    },
    true,
  );

  return {
    close,
    show(anchor: HTMLAnchorElement, event: MouseEvent) {
      const editor = available();
      if (!editor || event.button !== 0 || event.altKey || event.shiftKey) return;
      close();
      active = findLink(editor, anchor);
      if (!active) return;
      card.hidden = false;
      url.textContent = active.href;
      open.hidden = !isDocumentLink(active.href) && !externalEditorLink(active.href);
      setEditing(false);
      stopPositioning = trackEditorPanel(anchor, card);
      if (event.detail === 0) (open.hidden ? copy : open).focus({ preventScroll: true });
    },
    refresh(transaction: Transaction) {
      if (!active) return;
      const editor = currentEditor();
      if (!editor?.isEditable || !editor.state.selection.empty) {
        close();
      } else if (transaction.docChanged) {
        const from = transaction.mapping.map(active.from, 1);
        const to = transaction.mapping.map(active.to, -1);
        const link = findLink(editor, active.anchor);
        if (link?.from !== from || link.to !== to || !link.mark.eq(active.mark)) close();
        else {
          active.from = from;
          active.to = to;
        }
      }
    },
  };
}

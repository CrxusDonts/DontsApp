import { isImeComposing } from '@dontsapp/editor/browser/ime';
import {
  type MindMapCanvasController,
  type MindMapSelectedNode,
  resolveWorkspaceMindMapTheme,
} from '@dontsapp/editor/browser/mindmap-adapter';
import { BUNDLED_MINDMAP_CSS, mountBundledMindMapCanvas } from '@dontsapp/editor/browser/mindmap-bundled';
import { MINDMAP_MAX_NOTE_LENGTH, type MindMapBlockData, type MindMapLayout } from '@dontsapp/editor/rich-blocks';
import { HOST_CHROME_CSS } from './mindmap-chrome-css';

export interface NativeMindMapMountOptions {
  data: MindMapBlockData;
  editable: boolean;
  fixedHeight: boolean;
  onChange: (next: MindMapBlockData) => void;
  onUndo: () => void;
  onRedo: () => void;
  onLayoutChange: (layout: MindMapLayout) => void;
}

export interface NativeMindMapInstance {
  updateData: (next: MindMapBlockData) => void;
  refreshTheme: () => void;
  setEditable: (editable: boolean) => void;
  setFixedHeight: (fixed: boolean) => void;
  destroy: () => void;
}

function ensureStylesInjected(): void {
  if (document.getElementById('dontsapp-mindmap-style')) return;
  const style = document.createElement('style');
  style.id = 'dontsapp-mindmap-style';
  style.textContent = `${BUNDLED_MINDMAP_CSS}\n${HOST_CHROME_CSS}`;
  document.head.append(style);
}

function makeButton(label: string, ariaLabel?: string, className?: string): HTMLButtonElement {
  const btn = document.createElement('button');
  btn.type = 'button';
  btn.textContent = label;
  if (ariaLabel) btn.setAttribute('aria-label', ariaLabel);
  if (className) btn.className = className;
  return btn;
}

function createSurface(
  target: HTMLElement,
  state: {
    data: MindMapBlockData;
    editable: boolean;
    touchScrollPass: boolean;
    fullscreen: boolean;
  },
  callbacks: {
    onChange: (next: MindMapBlockData) => void;
    onUndo: () => void;
    onRedo: () => void;
    onToggleFullscreen: () => void;
  },
) {
  let destroyed = false;
  let controller: MindMapCanvasController | null = null;
  let selected: MindMapSelectedNode | null = null;
  let noteTimer: ReturnType<typeof setTimeout> | null = null;
  let pendingNote: string | null = null;

  const stage = document.createElement('div');
  stage.className = 'native-mm-stage';
  if (state.fullscreen) {
    stage.style.flex = '1 1 auto';
    stage.style.height = 'auto';
  }
  const canvasEl = document.createElement('div');
  canvasEl.className = 'native-mm-canvas';
  canvasEl.setAttribute('role', 'region');
  canvasEl.setAttribute('aria-label', '思维导图画布');

  const zoomBar = document.createElement('div');
  zoomBar.className = 'native-mm-zoom';
  const zoomOutBtn = makeButton('−', '缩小画布');
  const zoomLabelBtn = makeButton('100%', '重置缩放为 100%');
  const zoomInBtn = makeButton('+', '放大画布');
  const fitBtn = makeButton('适应', '适应画布居中');
  const fullBtn = makeButton('全屏', '全屏编辑或查看');
  zoomBar.append(zoomOutBtn, zoomLabelBtn, zoomInBtn, fitBtn);
  if (!state.fullscreen) zoomBar.append(fullBtn);
  stage.append(canvasEl, zoomBar);

  const footer = document.createElement('div');
  footer.className = 'native-mm-footer';
  const touchBar = document.createElement('div');
  touchBar.className = 'native-mm-touch-bar';
  const addChildBtn = makeButton('+ 子节点', '新增子节点');
  const addSiblingBtn = makeButton('+ 同级', '新增同级节点');
  const editNodeBtn = makeButton('编辑', '编辑节点文字');
  const focusNoteBtn = makeButton('备注', '编辑节点备注');
  const removeNodeBtn = makeButton('删除', '删除选中节点', 'is-danger');
  touchBar.append(addChildBtn, addSiblingBtn, editNodeBtn, focusNoteBtn, removeNodeBtn);

  const noteRow = document.createElement('div');
  noteRow.className = 'native-mm-note-row';
  const nodeChip = document.createElement('span');
  nodeChip.className = 'native-mm-node-chip';
  const noteInput = document.createElement('input');
  noteInput.type = 'text';
  noteInput.className = 'native-mm-note-input';
  noteInput.maxLength = MINDMAP_MAX_NOTE_LENGTH;
  noteInput.placeholder = '给当前节点添加一句行文备注…';
  noteInput.setAttribute('aria-label', '节点备注');
  const readOnlyNoteText = document.createElement('span');
  readOnlyNoteText.className = 'native-mm-hint';
  readOnlyNoteText.style.color = 'var(--da-ink-2)';
  readOnlyNoteText.style.whiteSpace = 'normal';
  const emptyHint = document.createElement('span');
  emptyHint.className = 'native-mm-hint';
  emptyHint.textContent = '点击节点可选中 · Tab 加子节点 · Enter 加同级 · 双击改字';

  noteRow.append(nodeChip, noteInput, readOnlyNoteText, emptyHint);
  footer.append(touchBar, noteRow);
  target.replaceChildren(stage, footer);

  function flushNote(): void {
    if (noteTimer !== null) {
      clearTimeout(noteTimer);
      noteTimer = null;
    }
    if (pendingNote !== null && controller) {
      const value = pendingNote;
      pendingNote = null;
      controller.updateSelectedNote(value);
    }
  }

  function renderFooter(): void {
    const sel = selected;
    if (state.editable) {
      footer.hidden = false;
      const hasSel = sel !== null;
      touchBar.classList.toggle('is-visible', hasSel);
      addSiblingBtn.hidden = !sel || sel.isRoot;
      removeNodeBtn.hidden = !sel || sel.isRoot;
      nodeChip.hidden = !hasSel;
      noteInput.hidden = !hasSel;
      readOnlyNoteText.hidden = true;
      emptyHint.hidden = hasSel;
      if (sel) {
        nodeChip.textContent = sel.text;
        if (document.activeElement !== noteInput) {
          noteInput.value = sel.note;
        }
      }
    } else {
      const hasNote = sel !== null && sel.note.trim().length > 0;
      footer.hidden = !hasNote;
      touchBar.classList.remove('is-visible');
      nodeChip.hidden = !hasNote;
      noteInput.hidden = true;
      emptyHint.hidden = true;
      readOnlyNoteText.hidden = !hasNote;
      if (hasNote && sel) {
        nodeChip.textContent = sel.text;
        readOnlyNoteText.textContent = sel.note;
      }
    }
  }

  zoomOutBtn.addEventListener('click', () => controller?.zoomOut());
  zoomInBtn.addEventListener('click', () => controller?.zoomIn());
  zoomLabelBtn.addEventListener('click', () => controller?.resetZoom());
  fitBtn.addEventListener('click', () => controller?.fit());
  fullBtn.addEventListener('click', () => {
    flushNote();
    callbacks.onToggleFullscreen();
  });

  addChildBtn.addEventListener('click', () => void controller?.addChildToSelected());
  addSiblingBtn.addEventListener('click', () => void controller?.addSiblingToSelected());
  editNodeBtn.addEventListener('click', () => void controller?.beginEditSelected());
  focusNoteBtn.addEventListener('click', () => noteInput.focus());
  removeNodeBtn.addEventListener('click', () => void controller?.removeSelected());

  const scheduleNote = (value: string, composing: boolean) => {
    if (!state.editable || !selected || composing) return;
    pendingNote = value;
    if (noteTimer !== null) clearTimeout(noteTimer);
    noteTimer = setTimeout(() => {
      noteTimer = null;
      flushNote();
    }, 250);
  };
  noteInput.addEventListener('input', event =>
    scheduleNote(noteInput.value, Boolean((event as InputEvent).isComposing)),
  );
  noteInput.addEventListener('compositionend', () => scheduleNote(noteInput.value, false));
  noteInput.addEventListener('blur', () => flushNote());
  noteInput.addEventListener('keydown', event => {
    if (isImeComposing(event)) return;
    if (event.key === 'Enter' || event.key === 'Escape') {
      flushNote();
      noteInput.blur();
    }
  });

  renderFooter();

  const resolved = resolveWorkspaceMindMapTheme(canvasEl);
  void mountBundledMindMapCanvas(canvasEl, {
    data: state.data,
    editable: state.editable,
    theme: resolved.tokens,
    isDark: resolved.isDark,
    touchScrollPass: state.touchScrollPass,
    onChange: next => {
      state.data = next;
      callbacks.onChange(next);
    },
    onSelectNode: nextSel => {
      if (destroyed) return;
      flushNote();
      selected = nextSel;
      renderFooter();
    },
    onScaleChange: nextScale => {
      if (!destroyed) zoomLabelBtn.textContent = `${Math.round(nextScale * 100)}%`;
    },
    onUndo: callbacks.onUndo,
    onRedo: callbacks.onRedo,
  }).then(instance => {
    if (destroyed) {
      instance.destroy();
      return;
    }
    controller = instance;
    zoomLabelBtn.textContent = `${Math.round(instance.getScale() * 100)}%`;
  });

  return {
    focusFullscreen: () => fullBtn.focus({ preventScroll: true }),
    updateData(next: MindMapBlockData) {
      state.data = next;
      controller?.updateData(next);
    },
    refreshTheme() {
      const nextTheme = resolveWorkspaceMindMapTheme(canvasEl);
      controller?.updateTheme(nextTheme.tokens, nextTheme.isDark);
    },
    setEditable(nextEditable: boolean) {
      state.editable = nextEditable;
      controller?.setEditable(nextEditable);
      renderFooter();
    },
    destroy() {
      destroyed = true;
      flushNote();
      controller?.destroy();
      controller = null;
    },
  };
}

function mountNativeMindMap(container: HTMLElement, options: NativeMindMapMountOptions): NativeMindMapInstance {
  ensureStylesInjected();
  let destroyed = false;
  let currentData = options.data;
  let currentEditable = options.editable;
  let modalBackdrop: HTMLDialogElement | null = null;
  let updateHeader: (() => void) | undefined;
  let inlineSurface: ReturnType<typeof createSurface> | null = null;
  let modalSurface: ReturnType<typeof createSurface> | null = null;

  const isCoarse = typeof window.matchMedia === 'function' && window.matchMedia('(pointer: coarse)').matches;
  const wrap = document.createElement('div');
  wrap.className = `native-mm-wrap${options.fixedHeight ? ' is-fixed' : ''}`;
  container.replaceChildren(wrap);

  const openInline = () => {
    if (destroyed) return;
    inlineSurface?.destroy();
    inlineSurface = createSurface(
      wrap,
      { data: currentData, editable: currentEditable, touchScrollPass: isCoarse, fullscreen: false },
      {
        onChange: next => {
          currentData = next;
          options.onChange(next);
        },
        onUndo: options.onUndo,
        onRedo: options.onRedo,
        onToggleFullscreen: () => openModal(),
      },
    );
  };

  const closeModal = () => {
    modalSurface?.destroy();
    modalSurface = null;
    updateHeader = undefined;
    modalBackdrop?.close();
    modalBackdrop?.remove();
    modalBackdrop = null;
    if (!destroyed) {
      openInline();
      inlineSurface?.focusFullscreen();
    }
  };

  const openModal = () => {
    if (destroyed || modalBackdrop) return;
    inlineSurface?.destroy();
    inlineSurface = null;
    wrap.textContent = '';
    const placeholder = document.createElement('div');
    placeholder.className = 'native-mm-stage';
    placeholder.style.display = 'flex';
    placeholder.style.alignItems = 'center';
    placeholder.style.justifyContent = 'center';
    placeholder.style.fontSize = '12px';
    placeholder.style.color = 'var(--da-ink-2)';
    placeholder.textContent = currentEditable ? '正在全屏窗口中编辑思维导图…' : '正在全屏窗口中查看思维导图…';
    wrap.append(placeholder);

    modalBackdrop = document.createElement('dialog');
    modalBackdrop.className = 'native-mm-modal-backdrop';
    const modal = document.createElement('div');
    modal.className = 'native-mm-modal';
    modalBackdrop.setAttribute('aria-label', '全屏思维导图');

    const head = document.createElement('div');
    head.className = 'native-mm-modal-head';
    const title = document.createElement('span');
    const headActions = document.createElement('div');
    headActions.style.display = 'flex';
    headActions.style.gap = '8px';
    const layoutBtn = makeButton('');
    updateHeader = () => {
      title.textContent = `${currentData.root.text} · ${currentData.nodeCount} 个节点`;
      layoutBtn.hidden = !currentEditable;
      layoutBtn.textContent = currentData.layout === 'both' ? '切为向右大纲' : '切为双向发散';
    };
    updateHeader();
    layoutBtn.addEventListener('click', () => {
      if (currentEditable) options.onLayoutChange(currentData.layout === 'both' ? 'right' : 'both');
    });
    headActions.append(layoutBtn);
    const closeBtn = makeButton('完成', '关闭全屏思维导图');
    closeBtn.addEventListener('click', closeModal);
    headActions.append(closeBtn);
    head.append(title, headActions);

    const body = document.createElement('div');
    body.className = 'native-mm-modal-body';
    modal.append(head, body);
    modalBackdrop.append(modal);
    modalBackdrop.addEventListener('click', event => {
      if (event.target === modalBackdrop) closeModal();
    });
    modalBackdrop.addEventListener('cancel', event => {
      event.preventDefault();
      closeModal();
    });
    modalBackdrop.addEventListener(
      'keydown',
      event => {
        if (event.key === 'Escape' && isImeComposing(event)) event.preventDefault();
      },
      true,
    );
    document.body.append(modalBackdrop);
    modalBackdrop.showModal();
    closeBtn.focus({ preventScroll: true });

    modalSurface = createSurface(
      body,
      { data: currentData, editable: currentEditable, touchScrollPass: false, fullscreen: true },
      {
        onChange: next => {
          currentData = next;
          updateHeader?.();
          options.onChange(next);
        },
        onUndo: options.onUndo,
        onRedo: options.onRedo,
        onToggleFullscreen: closeModal,
      },
    );
  };

  openInline();

  return {
    updateData(next) {
      currentData = next;
      updateHeader?.();
      inlineSurface?.updateData(next);
      modalSurface?.updateData(next);
    },
    refreshTheme() {
      inlineSurface?.refreshTheme();
      modalSurface?.refreshTheme();
    },
    setEditable(nextEditable) {
      currentEditable = nextEditable;
      updateHeader?.();
      inlineSurface?.setEditable(nextEditable);
      modalSurface?.setEditable(nextEditable);
    },
    setFixedHeight(fixed) {
      wrap.classList.toggle('is-fixed', fixed);
    },
    destroy() {
      destroyed = true;
      closeModal();
      inlineSurface?.destroy();
      inlineSurface = null;
      wrap.remove();
    },
  };
}

Object.assign(window, {
  dontsappMindMapMount: mountNativeMindMap,
});

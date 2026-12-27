/// <reference path="./css.d.ts" />
import type MindElixir from 'mind-elixir';
import type { Options } from 'mind-elixir';
import type { MindMapBlockData, MindMapLayout } from '../rich-blocks';
import { historyShortcut } from './history-shortcut';
import {
  fromMindElixirData,
  layoutToDirection,
  noteTags,
  sanitizeEditableNote,
  toMindElixirData,
} from './mindmap-data';
import type { MindMapThemeTokens } from './mindmap-svg-export';
import {
  applyMindMapThemeVariables,
  buildMindElixirTheme,
  detectDarkAppearance,
  resolveWorkspaceMindMapTheme,
} from './mindmap-theme';

export type { MindMapThemeTokens };
export {
  applyMindMapThemeVariables,
  buildMindElixirTheme,
  detectDarkAppearance,
  fromMindElixirData,
  resolveWorkspaceMindMapTheme,
  toMindElixirData,
};

export interface MindMapSelectedNode {
  id: string;
  text: string;
  note: string;
  isRoot: boolean;
}

export interface MountMindMapOptions {
  data: MindMapBlockData;
  editable: boolean;
  theme: MindMapThemeTokens;
  isDark?: boolean;
  /** When true (embedded on touch devices), lets single-finger vertical swipes scroll the page. */
  touchScrollPass?: boolean;
  /** Minimum scale floor applied after initial auto-fit so dense trees remain readable inline. */
  minInitialScale?: number;
  onChange?: (next: MindMapBlockData) => void;
  onSelectNode?: (selected: MindMapSelectedNode | null) => void;
  onScaleChange?: (scale: number) => void;
  onUndo?: () => void;
  onRedo?: () => void;
}

export interface MindMapCanvasController {
  updateData: (next: MindMapBlockData) => void;
  updateTheme: (theme: MindMapThemeTokens, isDark?: boolean) => void;
  setEditable: (editable: boolean) => void;
  setLayout: (layout: MindMapLayout) => void;
  zoomIn: () => void;
  zoomOut: () => void;
  resetZoom: () => void;
  fit: () => void;
  getScale: () => number;
  addChildToSelected: () => Promise<void>;
  addSiblingToSelected: () => Promise<void>;
  beginEditSelected: () => Promise<void>;
  removeSelected: () => Promise<void>;
  updateSelectedNote: (note: string) => void;
  getSelectedNode: () => MindMapSelectedNode | null;
  destroy: () => void;
}

const MIN_SCALE = 0.4;
const MAX_SCALE = 2.0;
const SCALE_STEP = 0.15;

let mindElixirModulePromise: Promise<typeof import('mind-elixir')> | undefined;

async function loadMindElixir(): Promise<typeof import('mind-elixir')> {
  if (!mindElixirModulePromise) {
    mindElixirModulePromise = Promise.all([
      import('mind-elixir'),
      import('mind-elixir/style.css'),
      import('./mindmap.css'),
    ]).then(([mod]) => mod);
  }
  return mindElixirModulePromise;
}

function isTextInputTarget(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false;
  if (target.id === 'input-box' || target.isContentEditable) return true;
  const tag = target.tagName;
  return tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT';
}

const MUTATING_OPERATIONS = new Set<string>([
  'addChild',
  'insertSibling',
  'insertParent',
  'finishEdit',
  'removeNodes',
  'moveNodesAfter',
  'moveNodesBefore',
  'moveNodesIn',
  'reshapeNode',
  'copyNodes',
]);

export async function mountMindMapCanvas(
  container: HTMLElement,
  options: MountMindMapOptions,
): Promise<MindMapCanvasController> {
  const { default: MindElixirClass } = await loadMindElixir();
  return mountMindMapWithEngine(MindElixirClass, container, options);
}

/** Synchronous entry point for bundled hosts (such as editor-host IIFE) that statically bundle mind-elixir. */
export async function mountMindMapWithEngine(
  MindElixirClass: typeof MindElixir,
  container: HTMLElement,
  options: MountMindMapOptions,
): Promise<MindMapCanvasController> {
  const host = document.createElement('div');
  host.className = 'da-mm-host';
  if (options.touchScrollPass) host.dataset.touchScrollPass = 'true';
  applyMindMapThemeVariables(host, options.theme);
  container.replaceChildren(host);

  let currentLayout: MindMapLayout = options.data.layout;
  let currentEditable = options.editable;
  let currentTheme = options.theme;
  let currentDark = Boolean(options.isDark);
  let destroyed = false;
  let suppressingEmit = false;
  let selectedId: string | null = null;
  let autoFit = true;
  let mind: MindElixir | null = null;

  const clampScale = (next: number) => Math.min(MAX_SCALE, Math.max(MIN_SCALE, Number(next.toFixed(2))));

  const readSelected = (): MindMapSelectedNode | null => {
    if (!mind || !selectedId) return null;
    const obj = mind.getObjById(selectedId, mind.nodeData);
    if (!obj) return null;
    return {
      id: obj.id,
      text: String(obj.topic ?? ''),
      note: typeof obj.note === 'string' ? obj.note : '',
      isRoot: obj.id === mind.nodeData.id,
    };
  };

  const notifySelection = () => {
    options.onSelectNode?.(readSelected());
  };

  const emitChange = () => {
    if (destroyed || suppressingEmit || !mind || !currentEditable) return;
    const next = fromMindElixirData(mind.getData(), currentLayout);
    options.onChange?.(next);
  };

  const initOptions: Options = {
    el: host,
    direction: layoutToDirection(currentLayout),
    editable: currentEditable,
    contextMenu: false,
    toolBar: false,
    allowUndo: false,
    keypress: currentEditable,
    newTopicName: '新节点',
    scaleMin: MIN_SCALE,
    scaleMax: MAX_SCALE,
    alignment: 'nodes',
    theme: buildMindElixirTheme(currentTheme, currentDark),
    handleWheel: (event: WheelEvent) => {
      // Never hijack ordinary vertical page scrolling; zoom only on Ctrl/Cmd + wheel (or trackpad pinch).
      if (!event.ctrlKey && !event.metaKey) return;
      event.preventDefault();
      if (!mind) return;
      autoFit = false;
      const factor = event.deltaY < 0 ? 1 + SCALE_STEP : 1 - SCALE_STEP;
      const next = clampScale((mind.scaleVal || 1) * factor);
      mind.scale(next);
      options.onScaleChange?.(next);
    },
  };

  mind = new MindElixirClass(initOptions);
  await mind.init(toMindElixirData(options.data));
  if (destroyed) {
    mind.destroy();
    return createNoopController();
  }

  // The host can move between docked and overlay panels without a window
  // resize. Measure the canvas itself, and keep an intentional zoom intact.
  const fit = (initial = false) => {
    if (destroyed || !mind || !host.clientWidth || !host.clientHeight) return;
    try {
      mind.scaleFit();
      const floor = initial ? options.minInitialScale : undefined;
      if (typeof floor === 'number' && Number.isFinite(floor) && mind.scaleVal < floor) {
        mind.scale(clampScale(floor));
        mind.toCenter();
      }
      options.onScaleChange?.(mind.scaleVal || 1);
    } catch {
      // Detached and hidden surfaces can have no measurable nodes yet.
    }
  };
  let lastWidth = 0;
  let lastHeight = 0;
  let frame: number | undefined;
  const scheduleFit = () => {
    if (destroyed || !autoFit || frame !== undefined) return;
    frame = requestAnimationFrame(() => {
      frame = undefined;
      if (destroyed || !autoFit) return;
      const { clientWidth: width, clientHeight: height } = host;
      if (!width || !height || (lastWidth === width && lastHeight === height)) return;
      const initial = lastWidth === 0;
      lastWidth = width;
      lastHeight = height;
      fit(initial);
    });
  };
  const resize = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(scheduleFit);
  resize?.observe(host);
  scheduleFit();

  mind.bus.addListener('operation', operation => {
    if (destroyed || suppressingEmit) return;
    if (operation.name === 'finishEdit' || MUTATING_OPERATIONS.has(operation.name)) {
      emitChange();
      notifySelection();
    }
  });

  mind.bus.addListener('selectNodes', nodes => {
    selectedId = nodes[0]?.id ?? null;
    notifySelection();
  });

  mind.bus.addListener('selectNewNode', node => {
    selectedId = node?.id ?? null;
    notifySelection();
  });

  mind.bus.addListener('unselectNodes', () => {
    if (!mind || mind.currentNodes.length === 0) {
      selectedId = null;
      notifySelection();
    }
  });

  mind.bus.addListener('scale', nextScale => {
    options.onScaleChange?.(nextScale);
  });

  const handleKeyDown = (event: KeyboardEvent) => {
    if (!currentEditable || isTextInputTarget(event.target)) return;
    const key = historyShortcut(event);
    const command = key === 'undo' ? options.onUndo : key === 'redo' ? options.onRedo : undefined;
    if (!command) return;
    event.preventDefault();
    event.stopPropagation();
    command();
  };
  host.addEventListener('keydown', handleKeyDown, true);

  const selectedTopicElement = () => {
    if (!mind) return undefined;
    if (mind.currentNodes[0]) return mind.currentNodes[0];
    if (selectedId) return mind.findEle(selectedId);
    return mind.findEle(mind.nodeData.id);
  };

  const applyScale = (next: number) => {
    if (!mind || destroyed) return;
    autoFit = false;
    const clamped = clampScale(next);
    mind.scale(clamped);
    options.onScaleChange?.(clamped);
  };

  return {
    updateData(next) {
      if (!mind || destroyed) return;
      const layoutChanged = next.layout !== currentLayout;
      currentLayout = next.layout;
      const prevScale = mind.scaleVal || 1;
      const prevScrollLeft = mind.container?.scrollLeft ?? 0;
      const prevScrollTop = mind.container?.scrollTop ?? 0;

      suppressingEmit = true;
      try {
        const nextElixir = toMindElixirData(next);
        if (layoutChanged) {
          mind.direction = layoutToDirection(currentLayout);
          mind.refresh(nextElixir);
          autoFit = true;
          fit();
        } else {
          const applied = mind.diffRefresh(nextElixir);
          if (!applied) {
            mind.refresh(nextElixir);
          }
          if (prevScale !== (mind.scaleVal || 1)) {
            mind.scale(prevScale);
          }
          if (mind.container) {
            mind.container.scrollLeft = prevScrollLeft;
            mind.container.scrollTop = prevScrollTop;
          }
        }
      } finally {
        suppressingEmit = false;
      }

      if (selectedId && !mind.getObjById(selectedId, mind.nodeData)) {
        selectedId = null;
      }
      notifySelection();
    },

    updateTheme(theme, isDark) {
      if (!mind || destroyed) return;
      currentTheme = theme;
      if (isDark !== undefined) currentDark = isDark;
      applyMindMapThemeVariables(host, currentTheme);
      mind.changeTheme(buildMindElixirTheme(currentTheme, currentDark));
    },

    setEditable(editable) {
      if (!mind || destroyed) return;
      currentEditable = editable;
      if (editable) mind.enableEdit();
      else mind.disableEdit();
    },

    setLayout(layout) {
      if (!mind || destroyed || layout === currentLayout) return;
      currentLayout = layout;
      const current = fromMindElixirData(mind.getData(), currentLayout);
      suppressingEmit = true;
      try {
        mind.direction = layoutToDirection(currentLayout);
        mind.refresh(toMindElixirData(current));
        autoFit = true;
        fit();
      } finally {
        suppressingEmit = false;
      }
      emitChange();
    },

    zoomIn() {
      applyScale((mind?.scaleVal || 1) + SCALE_STEP);
    },

    zoomOut() {
      applyScale((mind?.scaleVal || 1) - SCALE_STEP);
    },

    resetZoom() {
      applyScale(1);
      mind?.toCenter();
    },

    fit() {
      autoFit = true;
      fit();
    },

    getScale() {
      return mind?.scaleVal || 1;
    },

    async addChildToSelected() {
      if (!mind || destroyed || !currentEditable) return;
      const target = selectedTopicElement();
      if (!target) return;
      await mind.addChild(target);
    },

    async addSiblingToSelected() {
      if (!mind || destroyed || !currentEditable) return;
      const target = selectedTopicElement();
      if (!target || target.nodeObj?.id === mind.nodeData.id) return;
      await mind.insertSibling('after', target);
    },

    async beginEditSelected() {
      if (!mind || destroyed || !currentEditable) return;
      const target = selectedTopicElement();
      if (!target) return;
      await mind.beginEdit(target);
    },

    async removeSelected() {
      if (!mind || destroyed || !currentEditable) return;
      const target = selectedTopicElement();
      if (!target || target.nodeObj?.id === mind.nodeData.id) return;
      await mind.removeNodes([target]);
    },

    updateSelectedNote(note) {
      if (!mind || destroyed || !currentEditable || !selectedId) return;
      const target = mind.findEle(selectedId);
      const obj = mind.getObjById(selectedId, mind.nodeData);
      if (!target || !obj) return;
      const sanitized = sanitizeEditableNote(note);
      const existing = sanitizeEditableNote(obj.note);
      if (sanitized === existing) return;
      const tags = noteTags(sanitized);
      void mind.reshapeNode(target, {
        note: sanitized ?? '',
        tags: tags ?? [],
      });
    },

    getSelectedNode() {
      return readSelected();
    },

    destroy() {
      if (destroyed) return;
      destroyed = true;
      resize?.disconnect();
      if (frame !== undefined) cancelAnimationFrame(frame);
      host.removeEventListener('keydown', handleKeyDown, true);
      try {
        mind?.destroy();
      } catch {
        /* ignore cleanup errors in detached DOM */
      }
      mind = null;
      host.remove();
    },
  };
}

function createNoopController(): MindMapCanvasController {
  return {
    updateData: () => {},
    updateTheme: () => {},
    setEditable: () => {},
    setLayout: () => {},
    zoomIn: () => {},
    zoomOut: () => {},
    resetZoom: () => {},
    fit: () => {},
    getScale: () => 1,
    addChildToSelected: async () => {},
    addSiblingToSelected: async () => {},
    beginEditSelected: async () => {},
    removeSelected: async () => {},
    updateSelectedNote: () => {},
    getSelectedNode: () => null,
    destroy: () => {},
  };
}

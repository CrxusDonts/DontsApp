import {
  chartNumberFormatter,
  type MetricsBlockData,
  type MindMapBlockData,
  type MindMapNode,
  parseRichBlock,
  resolveMetricsPreferredColumns,
  richBlockKindLabel,
  type TabsBlockData,
  type TimelineBlockData,
} from '../rich-blocks';
import { renderChartBlock } from './rich-chart-renderer';
import { buildRichBlockHeader, el } from './rich-dom-helpers';

const CHART_PALETTE: readonly string[] = ['#c4573a', '#3b6ea5', '#2c6e49', '#b35c0e', '#7945a0', '#66635c'];

export interface RenderRichBlockOptions {
  chartPalette?: readonly string[];
}

function renderMetricsBlock(data: MetricsBlockData): HTMLElement {
  const body = el('div', 'rich-block-body rich-metrics-block');
  body.append(buildRichBlockHeader(richBlockKindLabel('dontsapp-metrics'), data.title, data.subtitle));

  const hasDelta = data.items.some(item => Boolean(item.delta));
  const hasNote = data.items.some(item => Boolean(item.note));
  const rowTracks = 2 + (hasDelta ? 1 : 0) + (hasNote ? 1 : 0);

  const container = el('div', 'rich-metrics-container');
  const grid = el('div', 'rich-metrics-grid');
  grid.setAttribute('data-columns', String(resolveMetricsPreferredColumns(data)));
  grid.setAttribute('data-row-tracks', String(rowTracks));

  for (const item of data.items) {
    const card = el('article', 'rich-metric-card');
    const label = el('div', 'rich-metric-label', item.label);
    label.style.gridRow = '1';
    card.append(label);

    const valText = typeof item.value === 'number' ? chartNumberFormatter.format(item.value) : item.value;
    const value = el('div', 'rich-metric-value', valText);
    value.style.gridRow = '2';
    card.append(value);

    if (item.delta) {
      const badge = el('span', `rich-metric-delta is-${item.trend ?? 'neutral'}`, item.delta);
      badge.style.gridRow = '3';
      card.append(badge);
    }

    if (item.note) {
      const note = el('p', 'rich-metric-note', item.note);
      note.style.gridRow = String(hasDelta ? 4 : 3);
      card.append(note);
    }

    grid.append(card);
  }
  container.append(grid);
  body.append(container);
  return body;
}

function renderTimelineBlock(data: TimelineBlockData): HTMLElement {
  const body = el('div', 'rich-block-body rich-timeline-block');
  body.append(buildRichBlockHeader(richBlockKindLabel('dontsapp-timeline'), data.title, data.subtitle));
  const list = el('ol', 'rich-timeline-list');

  for (const item of data.items) {
    const li = el('li', `rich-timeline-item is-${item.status ?? 'upcoming'}`);
    li.append(el('span', 'rich-timeline-dot'));
    const content = el('div', 'rich-timeline-content');
    if (item.time || item.tag) {
      const meta = el('div', 'rich-timeline-meta');
      if (item.time) meta.append(el('span', 'rich-timeline-time', item.time));
      if (item.tag) meta.append(el('span', 'rich-timeline-tag', item.tag));
      content.append(meta);
    }
    content.append(el('h4', 'rich-timeline-title', item.title));
    if (item.summary) content.append(el('p', 'rich-timeline-summary', item.summary));
    li.append(content);
    list.append(li);
  }
  body.append(list);
  return body;
}

let tabsIdCounter = 0;

function renderTabsBlock(data: TabsBlockData): HTMLElement {
  const instanceId = ++tabsIdCounter;
  const body = el('div', 'rich-block-body rich-tabs-block');
  body.append(buildRichBlockHeader(richBlockKindLabel('dontsapp-tabs'), data.title));

  const tablist = el('div', 'rich-tabs-list');
  tablist.setAttribute('role', 'tablist');
  if (data.title) tablist.setAttribute('aria-label', data.title);

  const panelsWrap = el('div', 'rich-tabs-panels');
  const buttons: HTMLButtonElement[] = [];
  const panels: HTMLElement[] = [];

  const activate = (index: number) => {
    buttons.forEach((btn, i) => {
      const active = i === index;
      btn.setAttribute('aria-selected', String(active));
      btn.tabIndex = active ? 0 : -1;
      btn.classList.toggle('is-active', active);
    });
    panels.forEach((panel, i) => {
      panel.hidden = i !== index;
    });
  };

  data.tabs.forEach((tab, index) => {
    const tabId = `blog-rich-tab-${instanceId}-${index}`;
    const panelId = `blog-rich-panel-${instanceId}-${index}`;

    const button = el('button', 'rich-tab-btn', tab.label);
    button.type = 'button';
    button.id = tabId;
    button.setAttribute('role', 'tab');
    button.setAttribute('aria-controls', panelId);
    button.setAttribute('aria-selected', String(index === 0));
    button.tabIndex = index === 0 ? 0 : -1;
    if (index === 0) button.classList.add('is-active');
    button.addEventListener('click', () => activate(index));
    button.addEventListener('keydown', event => {
      if (event.key === 'ArrowRight') {
        event.preventDefault();
        const next = (index + 1) % buttons.length;
        activate(next);
        buttons[next]?.focus();
      } else if (event.key === 'ArrowLeft') {
        event.preventDefault();
        const prev = (index - 1 + buttons.length) % buttons.length;
        activate(prev);
        buttons[prev]?.focus();
      }
    });
    buttons.push(button);
    tablist.append(button);

    const panel = el('div', 'rich-tab-panel');
    panel.id = panelId;
    panel.setAttribute('role', 'tabpanel');
    panel.setAttribute('aria-labelledby', tabId);
    panel.hidden = index !== 0;
    if (tab.summary) panel.append(el('p', 'rich-tab-summary', tab.summary));
    if (tab.items?.length) {
      const ul = el('ul', 'rich-tab-items');
      for (const item of tab.items) ul.append(el('li', undefined, item));
      panel.append(ul);
    }
    if (tab.body) panel.append(el('p', 'rich-tab-body', tab.body));
    panels.push(panel);
    panelsWrap.append(panel);
  });

  body.append(tablist, panelsWrap);
  return body;
}

function renderMindMapFallbackNode(node: MindMapNode): HTMLLIElement {
  const li = el('li');
  li.append(el('span', undefined, node.text));
  if (node.note) {
    li.append(el('p', 'rich-tab-summary', node.note));
  }
  if (node.children.length > 0) {
    const ul = el('ul', 'rich-tab-items');
    for (const child of node.children) ul.append(renderMindMapFallbackNode(child));
    li.append(ul);
  }
  return li;
}

function renderMindMapFallbackBlock(data: MindMapBlockData): HTMLElement {
  const body = el('div', 'rich-block-body rich-mindmap-fallback');
  body.append(buildRichBlockHeader(richBlockKindLabel('dontsapp-mindmap'), data.root.text, data.root.note));
  if (data.root.children.length > 0) {
    const ul = el('ul', 'rich-tab-items');
    for (const child of data.root.children) ul.append(renderMindMapFallbackNode(child));
    body.append(ul);
  }
  return body;
}

export function renderRichBlockElement(
  language: string,
  source: string,
  options?: RenderRichBlockOptions,
): {
  ok: boolean;
  element: HTMLElement;
  error?: string;
} {
  const parsed = parseRichBlock(language, source);
  if (!parsed.ok) {
    const status = el('p', 'diagram-status', `${richBlockKindLabel(language)}数据无效：${parsed.error}`);
    status.setAttribute('role', 'alert');
    return { ok: false, element: status, error: parsed.error };
  }
  const palette = options?.chartPalette?.length ? options.chartPalette : CHART_PALETTE;
  switch (parsed.language) {
    case 'dontsapp-chart':
      return { ok: true, element: renderChartBlock(parsed.data, palette) };
    case 'dontsapp-metrics':
      return { ok: true, element: renderMetricsBlock(parsed.data) };
    case 'dontsapp-timeline':
      return { ok: true, element: renderTimelineBlock(parsed.data) };
    case 'dontsapp-tabs':
      return { ok: true, element: renderTabsBlock(parsed.data) };
    case 'dontsapp-mindmap':
      return { ok: true, element: renderMindMapFallbackBlock(parsed.data) };
  }
}

export const DONTSAPP_RICH_BLOCK_LANGUAGES = [
  'dontsapp-chart',
  'dontsapp-metrics',
  'dontsapp-timeline',
  'dontsapp-tabs',
  'dontsapp-mindmap',
] as const;

export type DontsAppRichBlockLanguage = (typeof DONTSAPP_RICH_BLOCK_LANGUAGES)[number];

export const MINDMAP_MAX_BYTES = 64 * 1024;
export const MINDMAP_MAX_NODES = 250;
export const MINDMAP_MAX_DEPTH = 10;
export const MINDMAP_MAX_TEXT_LENGTH = 200;
export const MINDMAP_MAX_NOTE_LENGTH = 1000;

export type MindMapLayout = 'right' | 'left' | 'both';

export interface MindMapNode {
  id: string;
  text: string;
  note?: string;
  children: MindMapNode[];
}

export interface MindMapBlockData {
  layout: MindMapLayout;
  root: MindMapNode;
  nodeCount: number;
}

export interface ParseMindMapOptions {
  streaming?: boolean;
}

export type ParseMindMapResult = { ok: true; data: MindMapBlockData } | { ok: false; error: string; pending?: boolean };

export type ChartType = 'bar' | 'horizontal-bar' | 'line' | 'pie';

export interface ChartDatum {
  label: string;
  value: number;
  note?: string;
}

export interface ChartSeries {
  name: string;
  values: number[];
}

export interface ChartBlockSingleData {
  type: ChartType;
  title?: string;
  subtitle?: string;
  unit?: string;
  data: ChartDatum[];
}

export interface ChartBlockMultiData {
  type: 'bar' | 'line';
  title?: string;
  subtitle?: string;
  unit?: string;
  categories: string[];
  series: ChartSeries[];
}

export type ChartBlockData = ChartBlockSingleData | ChartBlockMultiData;

export type MetricTrend = 'up' | 'down' | 'neutral';

export interface MetricItem {
  label: string;
  value: string | number;
  delta?: string;
  trend?: MetricTrend;
  note?: string;
}

export interface MetricsBlockData {
  title?: string;
  subtitle?: string;
  columns?: 2 | 3 | 4;
  items: MetricItem[];
}

export const METRICS_CONTAINER_BREAKPOINTS = {
  twoColumns: 460,
  threeColumns: 720,
  fourColumns: 960,
} as const;

export function resolveMetricsPreferredColumns(data: Pick<MetricsBlockData, 'columns' | 'items'>): 1 | 2 | 3 | 4 {
  if (data.columns) return data.columns;
  if (data.items.length <= 1) return 1;
  if (data.items.length === 2 || data.items.length === 4) return 2;
  return 3;
}

export type TimelineStatus = 'done' | 'active' | 'upcoming';

export interface TimelineItem {
  time?: string;
  title: string;
  summary?: string;
  tag?: string;
  status?: TimelineStatus;
}

export interface TimelineBlockData {
  title?: string;
  subtitle?: string;
  items: TimelineItem[];
}

export interface TabItem {
  label: string;
  summary?: string;
  items?: string[];
  body?: string;
}

export interface TabsBlockData {
  title?: string;
  tabs: TabItem[];
}

export type ParsedRichBlock =
  | { ok: true; language: 'dontsapp-chart'; data: ChartBlockData }
  | { ok: true; language: 'dontsapp-metrics'; data: MetricsBlockData }
  | { ok: true; language: 'dontsapp-timeline'; data: TimelineBlockData }
  | { ok: true; language: 'dontsapp-tabs'; data: TabsBlockData }
  | { ok: true; language: 'dontsapp-mindmap'; data: MindMapBlockData }
  | { ok: false; language: string; error: string; pending?: boolean };

const RICH_BLOCK_LABELS: Record<DontsAppRichBlockLanguage, string> = {
  'dontsapp-chart': '图表',
  'dontsapp-metrics': '指标卡',
  'dontsapp-timeline': '时间线',
  'dontsapp-tabs': '分栏视图',
  'dontsapp-mindmap': '思维导图',
};

const RICH_BLOCK_FORMAT_HINTS: Record<DontsAppRichBlockLanguage, string> = {
  'dontsapp-chart':
    '需要 JSON 对象：包含 type ("bar" | "horizontal-bar" | "line" | "pie")，以及 data（1-24 项）或 categories + series（1-6 组）。',
  'dontsapp-metrics': '需要 JSON 对象：包含 items 数组（1-12 项），每项至少包含 label 与 value。',
  'dontsapp-timeline': '需要 JSON 对象：包含 items 数组（1-20 项），每项至少包含 title。',
  'dontsapp-tabs': '需要 JSON 对象：包含 tabs 数组（1-8 项），每项至少包含 label。',
  'dontsapp-mindmap':
    '使用 Markdown 大纲格式：# 根节点、## 一级分支、- 缩进子节点，紧跟 > 写节点备注；可选头部 ---\\nlayout: right|left|both\\n---。',
};

export function normalizeRichBlockLanguage(lang: string | null | undefined): string {
  return typeof lang === 'string' ? lang.trim().toLowerCase() : '';
}

export function isDontsAppRichBlockLanguage(lang: string | null | undefined): lang is DontsAppRichBlockLanguage {
  const normalized = normalizeRichBlockLanguage(lang);
  return (DONTSAPP_RICH_BLOCK_LANGUAGES as readonly string[]).includes(normalized);
}

export function richBlockKindLabel(lang: string | null | undefined): string {
  const normalized = normalizeRichBlockLanguage(lang);
  if (isDontsAppRichBlockLanguage(normalized)) {
    return RICH_BLOCK_LABELS[normalized];
  }
  return '结构化视图';
}

export function richBlockFormatHint(lang: string | null | undefined): string {
  const normalized = normalizeRichBlockLanguage(lang);
  if (isDontsAppRichBlockLanguage(normalized)) {
    return RICH_BLOCK_FORMAT_HINTS[normalized];
  }
  return '请确认代码块语言与 JSON 结构符合 DontsApp Rich Block v1 规范。';
}

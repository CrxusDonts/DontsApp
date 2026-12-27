export {
  chartNumberFormatter,
  computeScaleBounds,
  describePieSlice,
  formatMetricValue,
} from '@dontsapp/editor/rich-blocks';

import type { ChartBlockData, ChartBlockMultiData } from '@dontsapp/editor/rich-blocks';

export const CHART_PALETTE = [
  'var(--da-accent-fg)',
  'var(--da-ink)',
  'var(--da-ink-2)',
  'var(--da-action)',
  'var(--da-ink-3)',
  'var(--da-accent-fg)',
] as const;

export function paletteColor(index: number): string {
  return CHART_PALETTE[index % CHART_PALETTE.length] ?? CHART_PALETTE[0];
}

export interface ActiveReadout {
  label: string;
  seriesName?: string;
  value: number;
  percentage?: number;
  note?: string;
  color: string;
}

export function isMultiSeries(data: ChartBlockData): data is ChartBlockMultiData {
  return 'series' in data;
}

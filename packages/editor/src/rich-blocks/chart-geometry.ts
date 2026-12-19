export const chartNumberFormatter = new Intl.NumberFormat('zh-CN', { maximumFractionDigits: 2 });

export function formatMetricValue(value: number, unit?: string): string {
  const formatted = chartNumberFormatter.format(value);
  if (!unit) return formatted;
  if (unit.startsWith('%') || unit.startsWith('°')) return `${formatted}${unit}`;
  return `${formatted} ${unit}`;
}

export function truncateChartLabel(value: string, max = 12): string {
  const chars = Array.from(value);
  return chars.length > max ? `${chars.slice(0, max - 1).join('')}…` : value;
}

export function computeScaleBounds(values: number[]): { min: number; max: number; ticks: number[] } {
  const rawMin = Math.min(0, ...values);
  const rawMax = Math.max(0, ...values);
  const span = rawMax - rawMin || 1;
  const roughStep = span / 4;
  const magnitude = 10 ** Math.floor(Math.log10(roughStep));
  const residual = roughStep / magnitude;
  const niceFactor = residual <= 1 ? 1 : residual <= 2 ? 2 : residual <= 5 ? 5 : 10;
  const step = niceFactor * magnitude;

  const min = rawMin < 0 ? Math.floor(rawMin / step) * step : 0;
  const max = rawMax > 0 ? Math.ceil(rawMax / step) * step : 0;
  const safeMax = max === min ? min + step : max;

  const ticks: number[] = [];
  const count = Math.max(1, Math.round((safeMax - min) / step));
  for (let i = 0; i <= count; i++) {
    ticks.push(Number((min + i * step).toFixed(6)));
  }
  return { min, max: safeMax, ticks };
}

export function describePieSlice(
  cx: number,
  cy: number,
  outerR: number,
  innerR: number,
  startAngle: number,
  endAngle: number,
): string {
  const x1 = cx + outerR * Math.cos(startAngle);
  const y1 = cy + outerR * Math.sin(startAngle);
  const x2 = cx + outerR * Math.cos(endAngle);
  const y2 = cy + outerR * Math.sin(endAngle);
  const x3 = cx + innerR * Math.cos(endAngle);
  const y3 = cy + innerR * Math.sin(endAngle);
  const x4 = cx + innerR * Math.cos(startAngle);
  const y4 = cy + innerR * Math.sin(startAngle);
  const largeArc = endAngle - startAngle > Math.PI ? 1 : 0;

  return [
    `M ${x1.toFixed(2)} ${y1.toFixed(2)}`,
    `A ${outerR} ${outerR} 0 ${largeArc} 1 ${x2.toFixed(2)} ${y2.toFixed(2)}`,
    `L ${x3.toFixed(2)} ${y3.toFixed(2)}`,
    `A ${innerR} ${innerR} 0 ${largeArc} 0 ${x4.toFixed(2)} ${y4.toFixed(2)}`,
    'Z',
  ].join(' ');
}

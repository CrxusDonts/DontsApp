import {
  type ChartBlockData,
  type ChartBlockMultiData,
  chartNumberFormatter,
  formatMetricValue,
  richBlockKindLabel,
  truncateChartLabel,
} from '../rich-blocks';
import { buildRichBlockHeader, el, svgEl } from './rich-dom-helpers';

function isMultiChart(data: ChartBlockData): data is ChartBlockMultiData {
  return 'categories' in data && 'series' in data;
}

function renderChartSvg(data: ChartBlockData, readout: HTMLElement, palette: readonly string[]): SVGSVGElement {
  const unit = data.unit;
  if (data.type === 'pie' && !isMultiChart(data)) {
    const svg = svgEl('svg', {
      viewBox: '0 0 420 230',
      class: 'rich-chart-svg',
      role: 'img',
      'aria-label': data.title ?? '饼图',
    });
    const total = data.data.reduce((sum, d) => sum + d.value, 0);
    const cx = 115;
    const cy = 115;
    const r = 82;
    const innerR = 44;
    let angle = -Math.PI / 2;

    data.data.forEach((item, index) => {
      const share = total > 0 ? item.value / total : 0;
      const sweep = share * Math.PI * 2;
      const color = palette[index % palette.length]!;
      const labelText = `${item.label}：${formatMetricValue(item.value, unit)} (${(share * 100).toFixed(1)}%)`;

      if (share >= 0.9999) {
        const circle = svgEl('circle', {
          cx,
          cy,
          r,
          fill: color,
          class: 'rich-chart-slice',
          tabindex: 0,
        });
        circle.append(svgEl('title', {}, labelText));
        circle.addEventListener('mouseenter', () => {
          readout.textContent = labelText;
        });
        circle.addEventListener('focus', () => {
          readout.textContent = labelText;
        });
        svg.append(circle);
      } else if (sweep > 0.001) {
        const end = angle + sweep;
        const x1 = cx + r * Math.cos(angle);
        const y1 = cy + r * Math.sin(angle);
        const x2 = cx + r * Math.cos(end);
        const y2 = cy + r * Math.sin(end);
        const large = sweep > Math.PI ? 1 : 0;
        const d = `M ${cx} ${cy} L ${x1.toFixed(2)} ${y1.toFixed(2)} A ${r} ${r} 0 ${large} 1 ${x2.toFixed(2)} ${y2.toFixed(2)} Z`;
        const path = svgEl('path', {
          d,
          fill: color,
          stroke: 'var(--da-surface, var(--surface))',
          'stroke-width': 2,
          class: 'rich-chart-slice',
          tabindex: 0,
        });
        path.append(svgEl('title', {}, labelText));
        path.addEventListener('mouseenter', () => {
          readout.textContent = labelText;
        });
        path.addEventListener('focus', () => {
          readout.textContent = labelText;
        });
        svg.append(path);
      }
      angle += sweep;
    });

    svg.append(
      svgEl('circle', {
        cx,
        cy,
        r: innerR,
        fill: 'var(--da-surface, var(--surface))',
      }),
    );
    svg.append(
      svgEl(
        'text',
        {
          x: cx,
          y: cy - 3,
          'text-anchor': 'middle',
          class: 'rich-chart-pie-total',
        },
        chartNumberFormatter.format(total),
      ),
    );
    svg.append(
      svgEl(
        'text',
        {
          x: cx,
          y: cy + 15,
          'text-anchor': 'middle',
          class: 'rich-chart-axis-label',
        },
        unit ?? '总计',
      ),
    );

    data.data.slice(0, 8).forEach((item, index) => {
      const y = 32 + index * 24;
      const pct = ((item.value / total) * 100).toFixed(1);
      svg.append(
        svgEl('rect', {
          x: 228,
          y: y - 9,
          width: 10,
          height: 10,
          rx: 3,
          fill: palette[index % palette.length]!,
        }),
      );
      svg.append(
        svgEl(
          'text',
          { x: 244, y, class: 'rich-chart-legend-text' },
          `${truncateChartLabel(item.label, 10)} · ${chartNumberFormatter.format(item.value)} (${pct}%)`,
        ),
      );
    });
    return svg;
  }

  if (data.type === 'horizontal-bar' && !isMultiChart(data)) {
    const items = data.data;
    const height = Math.max(120, 28 + items.length * 38);
    const leftPad = 128;
    const rightPad = 86;
    const width = 640;
    const plotW = width - leftPad - rightPad;
    const maxVal = Math.max(1, ...items.map(item => Math.max(0, item.value)));
    const svg = svgEl('svg', {
      viewBox: `0 0 ${width} ${height}`,
      class: 'rich-chart-svg',
      role: 'img',
      'aria-label': data.title ?? '横向柱状图',
    });

    items.forEach((item, index) => {
      const y = 18 + index * 38;
      const barW = Math.max(4, (Math.max(0, item.value) / maxVal) * plotW);
      const labelText = `${item.label}：${formatMetricValue(item.value, unit)}${item.note ? `（${item.note}）` : ''}`;

      svg.append(
        svgEl(
          'text',
          {
            x: leftPad - 10,
            y: y + 16,
            'text-anchor': 'end',
            class: 'rich-chart-axis-label',
          },
          truncateChartLabel(item.label, 14),
        ),
      );
      svg.append(
        svgEl('rect', {
          x: leftPad,
          y: y + 4,
          width: plotW,
          height: 18,
          rx: 5,
          fill: 'var(--da-subtle, var(--code))',
        }),
      );
      const bar = svgEl('rect', {
        x: leftPad,
        y: y + 4,
        width: barW.toFixed(2),
        height: 18,
        rx: 5,
        fill: palette[index % palette.length]!,
        class: 'rich-chart-bar',
        tabindex: 0,
      });
      bar.append(svgEl('title', {}, labelText));
      bar.addEventListener('mouseenter', () => {
        readout.textContent = labelText;
      });
      bar.addEventListener('focus', () => {
        readout.textContent = labelText;
      });
      svg.append(bar);
      svg.append(
        svgEl(
          'text',
          {
            x: leftPad + plotW + 10,
            y: y + 17,
            class: 'rich-chart-value-label',
          },
          formatMetricValue(item.value, unit),
        ),
      );
    });
    return svg;
  }

  const categories = isMultiChart(data) ? data.categories : data.data.map(item => item.label);
  const series = isMultiChart(data)
    ? data.series
    : [{ name: data.title ?? '数值', values: data.data.map(item => item.value) }];
  const allValues = series.flatMap(entry => entry.values);
  const minVal = Math.min(0, ...allValues);
  const maxVal = Math.max(1, ...allValues);
  const span = maxVal - minVal || 1;
  const width = 640;
  const height = 270;
  const padL = 58;
  const padR = 20;
  const padT = 22;
  const padB = 46;
  const plotW = width - padL - padR;
  const plotH = height - padT - padB;
  const yFor = (val: number) => padT + ((maxVal - val) / span) * plotH;
  const zeroY = yFor(0);

  const svg = svgEl('svg', {
    viewBox: `0 0 ${width} ${height}`,
    class: 'rich-chart-svg',
    role: 'img',
    'aria-label': data.title ?? (data.type === 'line' ? '折线图' : '柱状图'),
  });

  for (let tick = 0; tick <= 4; tick++) {
    const val = minVal + (span * tick) / 4;
    const y = yFor(val);
    svg.append(
      svgEl('line', {
        x1: padL,
        y1: y.toFixed(1),
        x2: width - padR,
        y2: y.toFixed(1),
        class: 'rich-chart-gridline',
      }),
    );
    svg.append(
      svgEl(
        'text',
        {
          x: padL - 8,
          y: (y + 4).toFixed(1),
          'text-anchor': 'end',
          class: 'rich-chart-axis-label',
        },
        chartNumberFormatter.format(Number(val.toFixed(2))),
      ),
    );
  }

  const slotW = plotW / Math.max(1, categories.length);
  categories.forEach((cat, idx) => {
    const x = padL + slotW * idx + slotW / 2;
    svg.append(
      svgEl(
        'text',
        {
          x: x.toFixed(1),
          y: height - 16,
          'text-anchor': 'middle',
          class: 'rich-chart-axis-label',
        },
        truncateChartLabel(cat, 10),
      ),
    );
  });

  if (data.type === 'line') {
    series.forEach((entry, sIdx) => {
      const color = palette[sIdx % palette.length]!;
      const points = entry.values.map((val, cIdx) => {
        const x = padL + slotW * cIdx + slotW / 2;
        const y = yFor(val);
        return { x, y, val, cat: categories[cIdx]! };
      });
      svg.append(
        svgEl('polyline', {
          fill: 'none',
          stroke: color,
          'stroke-width': 2.5,
          'stroke-linecap': 'round',
          'stroke-linejoin': 'round',
          points: points.map(p => `${p.x.toFixed(1)},${p.y.toFixed(1)}`).join(' '),
        }),
      );
      for (const point of points) {
        const tip = `${entry.name} · ${point.cat}：${formatMetricValue(point.val, unit)}`;
        const dot = svgEl('circle', {
          cx: point.x.toFixed(1),
          cy: point.y.toFixed(1),
          r: 4.5,
          fill: color,
          stroke: 'var(--da-surface, var(--surface))',
          'stroke-width': 2,
          class: 'rich-chart-point',
          tabindex: 0,
        });
        dot.append(svgEl('title', {}, tip));
        dot.addEventListener('mouseenter', () => {
          readout.textContent = tip;
        });
        dot.addEventListener('focus', () => {
          readout.textContent = tip;
        });
        svg.append(dot);
      }
    });
  } else {
    const groupW = Math.min(slotW * 0.72, series.length * 36);
    const barW = Math.max(6, groupW / Math.max(1, series.length) - 3);
    series.forEach((entry, sIdx) => {
      const color = palette[sIdx % palette.length]!;
      entry.values.forEach((val, cIdx) => {
        const groupStart = padL + slotW * cIdx + (slotW - groupW) / 2;
        const x = groupStart + sIdx * (barW + 3);
        const yVal = yFor(val);
        const barTop = Math.min(yVal, zeroY);
        const barH = Math.max(2, Math.abs(zeroY - yVal));
        const tip = `${series.length > 1 ? `${entry.name} · ` : ''}${categories[cIdx]}：${formatMetricValue(val, unit)}`;
        const rect = svgEl('rect', {
          x: x.toFixed(1),
          y: barTop.toFixed(1),
          width: barW.toFixed(1),
          height: barH.toFixed(1),
          rx: 4,
          fill: color,
          class: 'rich-chart-bar',
          tabindex: 0,
        });
        rect.append(svgEl('title', {}, tip));
        rect.addEventListener('mouseenter', () => {
          readout.textContent = tip;
        });
        rect.addEventListener('focus', () => {
          readout.textContent = tip;
        });
        svg.append(rect);
      });
    });
  }

  return svg;
}

function renderChartTable(data: ChartBlockData): HTMLElement {
  const wrap = el('div', 'table-scroll');
  const table = el('table', 'rich-chart-table');
  const thead = el('thead');
  const headRow = el('tr');
  const unit = data.unit ? ` (${data.unit})` : '';

  if (isMultiChart(data)) {
    headRow.append(el('th', undefined, '分类'));
    for (const s of data.series) {
      headRow.append(el('th', undefined, `${s.name}${unit}`));
    }
    thead.append(headRow);
    const tbody = el('tbody');
    data.categories.forEach((cat, idx) => {
      const row = el('tr');
      row.append(el('td', undefined, cat));
      for (const s of data.series) {
        row.append(el('td', 'rich-num', chartNumberFormatter.format(s.values[idx] ?? 0)));
      }
      tbody.append(row);
    });
    table.append(thead, tbody);
  } else {
    headRow.append(el('th', undefined, '项目'), el('th', undefined, `数值${unit}`));
    if (data.data.some(item => item.note)) headRow.append(el('th', undefined, '说明'));
    thead.append(headRow);
    const tbody = el('tbody');
    const hasNotes = data.data.some(item => item.note);
    for (const item of data.data) {
      const row = el('tr');
      row.append(el('td', undefined, item.label), el('td', 'rich-num', chartNumberFormatter.format(item.value)));
      if (hasNotes) row.append(el('td', undefined, item.note ?? ''));
      tbody.append(row);
    }
    table.append(thead, tbody);
  }

  wrap.append(table);
  return wrap;
}

export function renderChartBlock(data: ChartBlockData, palette: readonly string[]): HTMLElement {
  const body = el('div', 'rich-block-body rich-chart-block');
  const header = buildRichBlockHeader(richBlockKindLabel('dontsapp-chart'), data.title, data.subtitle);

  const toggle = el('div', 'rich-block-toggle');
  const chartBtn = el('button', 'rich-toggle-btn is-active', '图表');
  chartBtn.type = 'button';
  chartBtn.setAttribute('aria-pressed', 'true');
  const tableBtn = el('button', 'rich-toggle-btn', '数据表');
  tableBtn.type = 'button';
  tableBtn.setAttribute('aria-pressed', 'false');
  toggle.append(chartBtn, tableBtn);
  header.append(toggle);
  body.append(header);

  if (isMultiChart(data)) {
    const legend = el('div', 'rich-chart-legend');
    data.series.forEach((entry, idx) => {
      const item = el('span', 'rich-legend-item');
      const dot = el('span', 'rich-legend-dot');
      dot.style.backgroundColor = palette[idx % palette.length]!;
      item.append(dot, el('span', undefined, entry.name));
      legend.append(item);
    });
    body.append(legend);
  }

  const stage = el('div', 'rich-chart-stage');
  const readout = el('p', 'rich-chart-readout', '悬停或聚焦图表元素查看数值');
  const svg = renderChartSvg(data, readout, palette);
  const tableView = renderChartTable(data);
  tableView.hidden = true;
  stage.append(svg, readout, tableView);
  body.append(stage);

  chartBtn.addEventListener('click', () => {
    svg.style.display = '';
    readout.hidden = false;
    tableView.hidden = true;
    chartBtn.classList.add('is-active');
    tableBtn.classList.remove('is-active');
    chartBtn.setAttribute('aria-pressed', 'true');
    tableBtn.setAttribute('aria-pressed', 'false');
  });
  tableBtn.addEventListener('click', () => {
    svg.style.display = 'none';
    readout.hidden = true;
    tableView.hidden = false;
    tableBtn.classList.add('is-active');
    chartBtn.classList.remove('is-active');
    tableBtn.setAttribute('aria-pressed', 'true');
    chartBtn.setAttribute('aria-pressed', 'false');
  });

  return body;
}

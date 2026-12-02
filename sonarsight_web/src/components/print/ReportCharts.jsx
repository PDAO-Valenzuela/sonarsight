// SVG charts for the printed report. One viewBox unit is roughly one CSS pixel at A4 content width.
const CHART_WIDTH = 640;
const INK = '#1F2937';
const MUTED = '#4B5563';
const GRID = '#D1D5DB';
const FONT = 'Arial, Helvetica, sans-serif';

const niceTicks = (maxValue) => {
  const max = Math.max(1, Number(maxValue) || 0);
  const rough = max / 4;
  const magnitude = 10 ** Math.floor(Math.log10(rough));
  const step = Math.max(1, [1, 2, 5, 10].map((m) => m * magnitude).find((s) => s >= rough) || magnitude * 10);
  const top = Math.ceil(max / step) * step;
  const ticks = [];
  for (let v = 0; v <= top; v += step) ticks.push(v);
  return { ticks, top };
};

const valueLabel = (row) => `${row.value} (${row.pct}%)`;

/** Horizontal bar chart: category labels on the left, value and share at the bar end. */
export function HorizontalBarChart({ rows = [], color = '#1F4E9E', axisLabel = '', labelWidth = 170 }) {
  const rowHeight = 23;
  const top = 6;
  const plotLeft = labelWidth + 10;
  const plotRight = CHART_WIDTH - 90;
  const plotHeight = rows.length * rowHeight;
  const axisY = top + plotHeight;
  const height = axisY + (axisLabel ? 40 : 24);
  const { ticks, top: maxTick } = niceTicks(Math.max(...rows.map((r) => r.value), 0));
  const xFor = (v) => plotLeft + ((plotRight - plotLeft) * v) / maxTick;

  return (
    <svg className="rpt-chart" viewBox={`0 0 ${CHART_WIDTH} ${height}`} role="img" xmlns="http://www.w3.org/2000/svg">
      {ticks.map((t) => (
        <g key={t}>
          <line x1={xFor(t)} x2={xFor(t)} y1={top} y2={axisY} stroke={GRID} strokeWidth="0.75" strokeDasharray={t === 0 ? undefined : '3 3'} />
          <text x={xFor(t)} y={axisY + 14} textAnchor="middle" fontSize="10" fill={MUTED} fontFamily={FONT}>{t}</text>
        </g>
      ))}
      {rows.map((row, i) => {
        const y = top + i * rowHeight;
        const barEnd = xFor(row.value);
        return (
          <g key={row.label}>
            <text x={labelWidth} y={y + rowHeight / 2 + 4} textAnchor="end" fontSize="11" fill={INK} fontFamily={FONT}>{row.label}</text>
            {row.value > 0 ? (
              <rect x={plotLeft} y={y + 5} width={Math.max(1.5, barEnd - plotLeft)} height={rowHeight - 10} fill={color} />
            ) : null}
            <text x={barEnd + 6} y={y + rowHeight / 2 + 4} fontSize="10.5" fontWeight="700" fill={INK} fontFamily={FONT}>{valueLabel(row)}</text>
          </g>
        );
      })}
      <line x1={plotLeft} x2={plotRight} y1={axisY} y2={axisY} stroke={INK} strokeWidth="1" />
      {axisLabel ? (
        <text x={(plotLeft + plotRight) / 2} y={axisY + 32} textAnchor="middle" fontSize="10.5" fill={MUTED} fontFamily={FONT}>{axisLabel}</text>
      ) : null}
    </svg>
  );
}

/** Vertical column chart with value and share printed above each column. */
export function ColumnChart({ rows = [], color = '#1F4E9E', axisLabel = '' }) {
  const height = 190;
  const plotLeft = 56;
  const plotRight = CHART_WIDTH - 12;
  const plotTop = 22;
  const plotBottom = height - 38;
  const { ticks, top: maxTick } = niceTicks(Math.max(...rows.map((r) => r.value), 0));
  const yFor = (v) => plotBottom - ((plotBottom - plotTop) * v) / maxTick;
  const slot = (plotRight - plotLeft) / Math.max(1, rows.length);
  const barWidth = Math.min(54, slot * 0.55);

  return (
    <svg className="rpt-chart" viewBox={`0 0 ${CHART_WIDTH} ${height}`} role="img" xmlns="http://www.w3.org/2000/svg">
      {ticks.map((t) => (
        <g key={t}>
          <line x1={plotLeft} x2={plotRight} y1={yFor(t)} y2={yFor(t)} stroke={GRID} strokeWidth="0.75" strokeDasharray={t === 0 ? undefined : '3 3'} />
          <text x={plotLeft - 8} y={yFor(t) + 3.5} textAnchor="end" fontSize="10" fill={MUTED} fontFamily={FONT}>{t}</text>
        </g>
      ))}
      {axisLabel ? (
        <text
          transform={`translate(14 ${(plotTop + plotBottom) / 2}) rotate(-90)`}
          textAnchor="middle"
          fontSize="10.5"
          fill={MUTED}
          fontFamily={FONT}
        >
          {axisLabel}
        </text>
      ) : null}
      {rows.map((row, i) => {
        const cx = plotLeft + slot * i + slot / 2;
        const y = yFor(row.value);
        return (
          <g key={row.label}>
            {row.value > 0 ? (
              <rect x={cx - barWidth / 2} y={y} width={barWidth} height={plotBottom - y} fill={color} />
            ) : null}
            <text x={cx} y={y - 6} textAnchor="middle" fontSize="10.5" fontWeight="700" fill={INK} fontFamily={FONT}>{valueLabel(row)}</text>
            <text x={cx} y={plotBottom + 16} textAnchor="middle" fontSize="11" fill={INK} fontFamily={FONT}>{row.label}</text>
          </g>
        );
      })}
      <line x1={plotLeft} x2={plotRight} y1={plotBottom} y2={plotBottom} stroke={INK} strokeWidth="1" />
    </svg>
  );
}

/** Donut chart with a legend table to its right. */
export function DonutChart({ rows = [], centerLabel = 'Total' }) {
  const height = 150;
  const cx = 110;
  const cy = height / 2;
  const radius = 52;
  const thickness = 24;
  const circumference = 2 * Math.PI * radius;
  const total = rows.reduce((sum, r) => sum + r.value, 0);
  let offset = 0;

  return (
    <svg className="rpt-chart" viewBox={`0 0 ${CHART_WIDTH} ${height}`} role="img" xmlns="http://www.w3.org/2000/svg">
      <circle cx={cx} cy={cy} r={radius} fill="none" stroke="#E5E7EB" strokeWidth={thickness} />
      {total > 0 ? rows.map((row) => {
        if (!row.value) return null;
        const length = (row.value / total) * circumference;
        const segment = (
          <circle
            key={row.label}
            cx={cx}
            cy={cy}
            r={radius}
            fill="none"
            stroke={row.color}
            strokeWidth={thickness}
            strokeDasharray={`${length} ${circumference - length}`}
            strokeDashoffset={-offset}
            transform={`rotate(-90 ${cx} ${cy})`}
          />
        );
        offset += length;
        return segment;
      }) : null}
      <text x={cx} y={cy + 2} textAnchor="middle" fontSize="24" fontWeight="700" fill={INK} fontFamily={FONT}>{total}</text>
      <text x={cx} y={cy + 18} textAnchor="middle" fontSize="10" fill={MUTED} fontFamily={FONT}>{centerLabel}</text>

      <g fontFamily={FONT}>
        <text x="250" y="40" fontSize="10.5" fontWeight="700" fill={MUTED}>Classification</text>
        <text x="470" y="40" fontSize="10.5" fontWeight="700" fill={MUTED} textAnchor="end">Count</text>
        <text x="560" y="40" fontSize="10.5" fontWeight="700" fill={MUTED} textAnchor="end">Share</text>
        <line x1="250" x2="560" y1="48" y2="48" stroke={INK} strokeWidth="0.75" />
        {rows.map((row, i) => {
          const y = 70 + i * 26;
          return (
            <g key={row.label}>
              <rect x="250" y={y - 10} width="12" height="12" fill={row.color} />
              <text x="270" y={y} fontSize="11.5" fill={INK}>{row.label}</text>
              <text x="470" y={y} fontSize="11.5" fill={INK} textAnchor="end">{row.value}</text>
              <text x="560" y={y} fontSize="11.5" fontWeight="700" fill={INK} textAnchor="end">{row.pct}%</text>
            </g>
          );
        })}
      </g>
    </svg>
  );
}

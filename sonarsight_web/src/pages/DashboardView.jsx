import { useEffect, useMemo, useState } from 'react';
import { BarChart } from '@mui/x-charts/BarChart';
import { LineChart } from '@mui/x-charts/LineChart';
import { PieChart } from '@mui/x-charts/PieChart';
import {
  ArcElement,
  Chart as ChartJS,
  Legend,
  Tooltip,
} from 'chart.js';
import { Doughnut } from 'react-chartjs-2';
import {
  Coins01,
  Download01,
  Hourglass01,
  Inbox01,
  Map01,
  PieChart01,
  Shield01,
  TrendUp01,
} from '@untitledui/icons';
import AppHeader from '../components/AppHeader';
import ExportDialog from '../components/ExportDialog';
import { Alert } from '@/components/ui/Alert';
import { Badge } from '@/components/ui/base/badges/badges';
import { Button } from '@/components/ui/base/buttons/button';
import {
  buildDenomDistribution,
  buildExecutiveStats,
  buildExportReportMeta,
  buildFullVenueBreakdown,
  collectDenominationEntries,
  computeSuspectCurrencyTotals,
  downloadIncidentCsv,
  filterIncidentsByDateRange,
  formatDenominationLabel,
  formatPeso,
  STATUS_CLOSED,
  STATUS_IN_REVIEW,
  STATUS_PENDING,
  sumIncidentPieces,
  summarizeIncidents,
} from '../lib/counterfeitIncidents';

ChartJS.register(ArcElement, Tooltip, Legend);

const centerPercentPlugin = {
  id: 'centerPercent',
  afterDraw(chart, _args, options) {
    const { ctx, chartArea } = chart;
    if (!chartArea) return;
    const text = options?.text ?? '';
    const sub = options?.sub ?? '';
    if (!text) return;
    const cx = (chartArea.left + chartArea.right) / 2;
    const cy = (chartArea.top + chartArea.bottom) / 2;
    ctx.save();
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillStyle = options?.color || '#1b2430';
    ctx.font = `600 18px ${options?.fontFamily || 'ui-sans-serif, system-ui, sans-serif'}`;
    ctx.fillText(text, cx, sub ? cy - 8 : cy);
    if (sub) {
      ctx.fillStyle = options?.subColor || '#94a3b8';
      ctx.font = `600 9px ${options?.fontFamily || 'ui-sans-serif, system-ui, sans-serif'}`;
      ctx.fillText(sub, cx, cy + 10);
    }
    ctx.restore();
  },
};

const CARD = 'rounded-2xl border border-secondary bg-primary p-5 shadow-sm';

const RANGE_OPTIONS = [
  { id: '7d', label: 'Last 7 days' },
  { id: '30d', label: 'Last 30 days' },
  { id: '90d', label: 'Last 90 days' },
  { id: 'all', label: 'All time' },
];

const RANGE_LABELS = {
  '7d': 'Last 7 days',
  '30d': 'Last 30 days',
  '90d': 'Last 90 days',
  all: 'All time',
};

const SENTIMENT_BADGE_COLOR = {
  Positive: 'success',
  Negative: 'warning',
  Neutral: 'gray',
};

const STATUS_BADGE_COLOR = {
  [STATUS_PENDING]: 'warning',
  [STATUS_IN_REVIEW]: 'blue',
  [STATUS_CLOSED]: 'success',
};

const SCORED_TAGS = new Set(['Positive', 'Neutral', 'Negative']);

const CHART_BLUE = '#0e4c9c';
const CHART_COLORS = {
  Positive: '#036147',
  Neutral: '#94a3b8',
  Negative: '#dc6803',
};

const DENOM_CHART_COLORS = {
  20: '#f97316',
  50: '#ef4444',
  100: '#a855f7',
  200: '#22c55e',
  500: '#eab308',
  1000: '#0e4c9c',
};

const HOTSPOT_BAR_COLORS = ['#9b1c1c', '#b91c1c', '#dc2626', '#f87171', '#fca5a5'];
const VENUE_BAR_COLORS = ['#0a3268', '#0e4c9c', '#3e7bc4', '#8ec0ff', '#c2d6ec'];

const resolveDenomChartColor = (amount) => DENOM_CHART_COLORS[Number(amount)] || '#5d6a79';

const CHART_TICK_STYLE = { fontSize: 11, fill: '#3e4a57' };
const CHART_AXIS_LINE = { stroke: '#d0d5dd' };
const PATTERN_BAR_ROW_HEIGHT = 44;

const formatFeedTime = (iso) => {
  if (!iso) return 'Unknown';
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return 'Unknown';
  const diff = Date.now() - date.getTime();
  const minutes = Math.floor(diff / 60000);
  if (minutes < 1) return 'Just now';
  if (minutes < 60) return `${minutes}m ago`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours}h ago`;
  const days = Math.floor(hours / 24);
  if (days < 7) return `${days}d ago`;
  return date.toLocaleDateString('en-US', { month: 'short', day: '2-digit' });
};

const manilaDayKey = (iso) => {
  const date = new Date(iso || 0);
  if (Number.isNaN(date.getTime())) return null;
  return date.toLocaleDateString('en-CA', { timeZone: 'Asia/Manila' });
};

const formatShortDay = (dayKey) => {
  const date = new Date(`${dayKey}T12:00:00`);
  return date.toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
};

const EmptyState = ({ icon: Icon, message }) => (
  <div className="flex min-h-[140px] flex-1 flex-col items-center justify-center gap-2 px-4 text-center">
    {Icon ? <Icon className="size-8 text-fg-quaternary" /> : null}
    <p className="text-sm text-tertiary">{message}</p>
  </div>
);

const DashboardSection = ({ title, description, action, children }) => (
  <section className="space-y-4">
    <div className="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h2 className="font-display text-lg font-semibold text-primary">{title}</h2>
        {description ? <p className="mt-0.5 text-sm text-tertiary">{description}</p> : null}
      </div>
      {action || null}
    </div>
    {children}
  </section>
);

const DateRangeToggle = ({ value, onChange }) => (
  <div
    className="inline-flex flex-wrap gap-1 rounded-xl bg-primary p-1 shadow-sm"
    role="group"
    aria-label="Date range"
  >
    {RANGE_OPTIONS.map((option) => {
      const active = value === option.id;
      return (
        <button
          key={option.id}
          type="button"
          onClick={() => onChange(option.id)}
          aria-pressed={active}
          className={`rounded-lg px-3 py-1.5 text-sm font-medium transition ${
            active
              ? 'bg-brand-solid text-white shadow-sm'
              : 'text-tertiary hover:bg-secondary hover:text-secondary'
          }`}
        >
          {option.label}
        </button>
      );
    })}
  </div>
);

const PatternDistributionChart = ({
  title,
  rows,
  emptyMessage,
  variant = 'bar',
  valueLabel = 'count',
  onRowClick,
  barColors = HOTSPOT_BAR_COLORS,
}) => {
  const chartRows = useMemo(() => [...rows].reverse(), [rows]);
  const chartHeight = Math.max(168, chartRows.length * PATTERN_BAR_ROW_HEIGHT + 16);

  const handleBarClick = (_event, { dataIndex }) => {
    const row = chartRows[dataIndex];
    if (row && onRowClick) onRowClick(row);
  };

  const handlePieClick = (_event, { dataIndex }) => {
    const row = rows[dataIndex];
    if (row && onRowClick) onRowClick(row);
  };

  const formatValueLabel = (count) => `${count} ${valueLabel}${count === 1 ? '' : 's'}`;

  const pieSeriesData = useMemo(
    () => rows.map((row) => ({
      id: row.key,
      value: row.count,
      label: row.label,
      color: resolveDenomChartColor(row.amount),
    })),
    [rows]
  );

  const formatPieTooltipValue = (item, context) => {
    const count = typeof item === 'object' && item !== null ? item.value : item;
    const row = rows[context?.dataIndex ?? 0];
    const pct = row?.pct ?? 0;
    return `${formatValueLabel(Number(count) || 0)} · ${pct}%`;
  };

  return (
    <div className="space-y-3">
      <p className="text-xs font-semibold text-secondary">{title}</p>
      {!rows.length ? (
        <EmptyState icon={Inbox01} message={emptyMessage} />
      ) : variant === 'pie' ? (
        <>
          <div className="mx-auto mt-1 w-full max-w-[240px]" aria-hidden="true">
            <PieChart
              height={220}
              margin={{ top: 8, bottom: 8, left: 8, right: 8 }}
              series={[{
                data: pieSeriesData,
                innerRadius: '52%',
                outerRadius: '88%',
                paddingAngle: 2,
                cornerRadius: 4,
                arcLabel: (item) => (
                  item.value > 0 && (item.percent ?? 0) >= 0.08
                    ? `${Math.round((item.percent ?? 0) * 100)}%`
                    : ''
                ),
                arcLabelMinAngle: 24,
                highlightScope: { fade: 'global', highlight: 'item' },
                valueFormatter: formatPieTooltipValue,
              }]}
              onItemClick={onRowClick ? handlePieClick : undefined}
              slotProps={{
                legend: { hidden: true },
                tooltip: { trigger: 'item' },
              }}
            />
          </div>
          <ul className="mt-2 space-y-1.5">
            {rows.map((row) => (
              <li key={row.key}>
                <button
                  type="button"
                  className={`flex w-full items-center justify-between gap-2 rounded-md px-1 py-0.5 text-left ${onRowClick ? 'cursor-pointer hover:bg-primary' : ''}`}
                  onClick={onRowClick ? () => onRowClick(row) : undefined}
                  disabled={!onRowClick}
                >
                  <span className="flex min-w-0 items-center gap-2">
                    <span
                      className="size-2.5 shrink-0 rounded-full"
                      style={{ backgroundColor: resolveDenomChartColor(row.amount) }}
                      aria-hidden="true"
                    />
                    <span className="truncate text-xs font-medium text-secondary">{row.label}</span>
                  </span>
                  <span className="shrink-0 text-[11px] text-tertiary">
                    {formatValueLabel(row.count)} · {row.pct}%
                  </span>
                </button>
              </li>
            ))}
          </ul>
        </>
      ) : (
        <>
          <div className="mt-3 flex items-stretch gap-2 sm:gap-3">
            <div className="flex w-[42%] min-w-[108px] max-w-[240px] shrink-0 flex-col justify-center py-1">
              {chartRows.map((row) => (
                <button
                  key={row.key}
                  type="button"
                  style={{ height: PATTERN_BAR_ROW_HEIGHT }}
                  className={`flex items-center pr-1 text-left ${onRowClick ? 'cursor-pointer rounded-md hover:bg-primary/80' : ''}`}
                  onClick={onRowClick ? () => onRowClick(row) : undefined}
                  disabled={!onRowClick}
                  title={row.label}
                  aria-label={`${row.label}, ${formatValueLabel(row.count)}, ${row.pct} percent`}
                >
                  <span className="line-clamp-2 text-xs font-medium leading-snug text-secondary">
                    {row.label}
                  </span>
                </button>
              ))}
            </div>
            <div className="min-w-0 flex-1" aria-hidden="true">
              <BarChart
                height={chartHeight}
                layout="horizontal"
                borderRadius={6}
                yAxis={[{
                  scaleType: 'band',
                  data: chartRows.map((row) => row.key),
                  tickLabelInterval: () => false,
                  disableLine: true,
                  disableTicks: true,
                  width: 0,
                }]}
                xAxis={[{
                  min: 0,
                  tickMinStep: 1,
                  tickLabelStyle: CHART_TICK_STYLE,
                  disableLine: true,
                  disableTicks: true,
                }]}
                series={[{
                  data: chartRows.map((row) => row.count),
                  color: CHART_BLUE,
                  colorGetter: ({ dataIndex }) => barColors[dataIndex % barColors.length],
                  valueFormatter: (value, { dataIndex }) => {
                    const row = chartRows[dataIndex];
                    const pct = row?.pct ?? 0;
                    return `${formatValueLabel(value)} · ${pct}%`;
                  },
                }]}
                grid={{ vertical: true }}
                margin={{ left: 4, right: 4, top: 8, bottom: 8 }}
                onItemClick={onRowClick ? handleBarClick : undefined}
                slotProps={{
                  legend: { hidden: true },
                  tooltip: { trigger: 'item' },
                  axisLine: CHART_AXIS_LINE,
                }}
                axisHighlight={{ x: 'none', y: 'band' }}
                sx={{
                  '& .MuiBarElement-root': { cursor: onRowClick ? 'pointer' : 'default' },
                  '& .MuiChartsGrid-line': { strokeDasharray: '4 4', stroke: '#d0d5dd' },
                }}
              />
            </div>
            <div className="flex w-[72px] shrink-0 flex-col justify-center py-1 sm:w-[84px]" aria-hidden="true">
              {chartRows.map((row) => (
                <div
                  key={row.key}
                  style={{ height: PATTERN_BAR_ROW_HEIGHT }}
                  className="flex items-center justify-end text-[11px] leading-tight text-tertiary"
                >
                  <span className="text-right">
                    {row.count}
                    <span className="hidden sm:inline">{` · ${row.pct}%`}</span>
                  </span>
                </div>
              ))}
            </div>
          </div>
          <p className="mt-3 text-[11px] text-quaternary">
            Click a label or bar to filter
          </p>
        </>
      )}
    </div>
  );
};

const inferPainPoint = (reports = []) => {
  const buckets = [
    { id: 'camera', label: 'Camera Lighting', patterns: ['camera', 'lighting', 'dilim', 'dark', 'flash', 'blur', 'scanner', 'scan'] },
    { id: 'voice', label: 'Voice / TalkBack', patterns: ['voice', 'talkback', 'speech', 'audio', 'marinig', 'sound'] },
    { id: 'crash', label: 'App Stability', patterns: ['crash', 'freeze', 'bug', 'error', 'sira', 'force close'] },
    { id: 'nav', label: 'Navigation / Layout', patterns: ['button', 'menu', 'navigation', 'layout', 'font', 'maliit', 'confusing'] },
  ];
  const scores = buckets.map((bucket) => {
    const hits = reports.reduce((sum, row) => {
      const text = `${row.summary || ''} ${row.category || ''}`.toLowerCase();
      const matched = bucket.patterns.some((p) => text.includes(p));
      return sum + (matched ? 1 : 0);
    }, 0);
    return { ...bucket, hits };
  });
  scores.sort((a, b) => b.hits - a.hits);
  const top = scores[0];
  if (!top || top.hits <= 0) {
    const category = reports.reduce((acc, row) => {
      const key = row.category || 'General';
      acc[key] = (acc[key] || 0) + 1;
      return acc;
    }, {});
    const topCat = Object.entries(category).sort((a, b) => b[1] - a[1])[0]?.[0];
    return topCat && topCat !== 'General' ? topCat : 'General Accessibility';
  }
  return top.label;
};

export default function DashboardView({
  adminName = 'PDAO Administrator',
  counterfeitIncidents = [],
  dataError = '',
  onExport,
  onGoToSettings,
  onNavigateFilter,
  onNotificationsClick: _onNotificationsClick,
  onOpenIncident,
  onOpenIncidents,
  onOpenReport,
  onOpenReports,
  onPrintDossier,
  onRetry,
  reports = [],
  reportsLoading = false,
  unreadCount = 0,
}) {
  const [dateRange, setDateRange] = useState('30d');
  const [exportOpen, setExportOpen] = useState(false);
  const [exportScope, setExportScope] = useState('period');
  const [exportDatePreset, setExportDatePreset] = useState('30d');
  const [customStart, setCustomStart] = useState('');
  const [customEnd, setCustomEnd] = useState('');

  useEffect(() => {
    if (exportOpen) setExportDatePreset(dateRange === 'all' ? 'all' : dateRange);
  }, [exportOpen, dateRange]);

  const safeReports = Array.isArray(reports) ? reports : [];
  const safeIncidents = Array.isArray(counterfeitIncidents) ? counterfeitIncidents : [];

  const filteredReports = useMemo(
    () => filterIncidentsByDateRange(safeReports, dateRange),
    [safeReports, dateRange]
  );

  const filteredIncidents = useMemo(
    () => filterIncidentsByDateRange(safeIncidents, dateRange),
    [safeIncidents, dateRange]
  );

  const rangeLabel = RANGE_LABELS[dateRange] || 'Selected range';

  const openIncidentCount = useMemo(
    () => filteredIncidents.filter((row) => row.status === STATUS_PENDING || row.status === STATUS_IN_REVIEW).length,
    [filteredIncidents]
  );

  // Always sum suspect notes in the selected range (never switch to
  // confirmed-only when ≥1 finding exists — that made All time < Last 30 days).
  const flaggedCurrency = useMemo(
    () => computeSuspectCurrencyTotals(filteredIncidents),
    [filteredIncidents]
  );
  const interceptedPieces = flaggedCurrency.pieces;
  const flaggedFaceValue = flaggedCurrency.value;

  const scoredReports = useMemo(
    () => filteredReports.filter((r) => SCORED_TAGS.has(r.tag)),
    [filteredReports]
  );

  const sentimentRate = useMemo(() => {
    if (!scoredReports.length) return 0;
    const pos = scoredReports.filter((r) => r.tag === 'Positive').length;
    return Math.round((pos / scoredReports.length) * 100);
  }, [scoredReports]);

  const topCategory = useMemo(() => {
    const counts = filteredReports.reduce((acc, row) => {
      const key = row.category || 'General';
      acc[key] = (acc[key] || 0) + 1;
      return acc;
    }, {});
    return Object.entries(counts).sort((a, b) => b[1] - a[1])[0]?.[0] || '—';
  }, [filteredReports]);

  const unreadInRange = useMemo(
    () => filteredReports.filter((r) => !r.isRead).length,
    [filteredReports]
  );

  const sentimentData = useMemo(() => {
    const pos = scoredReports.filter((r) => r.tag === 'Positive').length;
    const neg = scoredReports.filter((r) => r.tag === 'Negative').length;
    const neu = scoredReports.filter((r) => r.tag === 'Neutral').length;
    const values = [
      { label: 'Positive', value: pos, color: CHART_COLORS.Positive },
      { label: 'Neutral', value: neu, color: CHART_COLORS.Neutral },
      { label: 'Negative', value: neg, color: CHART_COLORS.Negative },
    ];
    const total = values.reduce((sum, item) => sum + item.value, 0);
    return {
      values,
      total,
      hasData: total > 0,
    };
  }, [scoredReports]);

  const incidentSummary = useMemo(() => summarizeIncidents(filteredIncidents), [filteredIncidents]);

  const topDenoms = useMemo(
    () => buildDenomDistribution(filteredIncidents).slice(0, 5),
    [filteredIncidents]
  );

  const totalPatternPieces = useMemo(
    () => sumIncidentPieces(filteredIncidents),
    [filteredIncidents]
  );

  const denomPatternRows = useMemo(
    () => topDenoms.map((row) => ({
      key: row.label,
      label: row.label,
      count: row.pieces,
      amount: row.amount,
      pct: totalPatternPieces ? Math.round((row.pieces / totalPatternPieces) * 100) : 0,
    })),
    [topDenoms, totalPatternPieces]
  );

  // Top 5 hotspot barangays only — keep the Fake-money patterns chart readable.
  const topBarangays = useMemo(
    () => Object.entries(incidentSummary.barangayCounts || {})
      .sort((a, b) => b[1] - a[1])
      .slice(0, 5),
    [incidentSummary]
  );

  const barangayPatternRows = useMemo(
    () => topBarangays.map(([label, count]) => ({
      key: label,
      label,
      count,
      pct: filteredIncidents.length ? Math.round((count / filteredIncidents.length) * 100) : 0,
      barangayFilter: label,
    })),
    [topBarangays, filteredIncidents.length]
  );

  const venuePatternRows = useMemo(
    () => buildFullVenueBreakdown(filteredIncidents).map((row) => ({
      key: row.label,
      label: row.label.split(' / ')[0],
      count: row.count,
      pct: row.pct,
      venueFilter: row.label,
    })),
    [filteredIncidents]
  );

  const topBarangayLabel = topBarangays[0]?.[0] || '—';
  const topDenomLabel = (incidentSummary.topDenom && incidentSummary.topDenom !== '—')
    ? incidentSummary.topDenom
    : (topDenoms[0]?.label || 'Unspecified Denomination');
  const topDenomCount = topDenoms[0]?.pieces || 0;

  const topPainPoint = useMemo(() => inferPainPoint(filteredReports), [filteredReports]);

  const resolveDenomFilterKey = (label) => {
    for (const row of filteredIncidents) {
      const items = row.items?.length ? row.items : [];
      for (const item of items) {
        const itemLabel = formatDenominationLabel(item.denomination, item.instrument_type);
        if (itemLabel === label) {
          return `${Number(item.denomination)}:${item.instrument_type || 'note'}`;
        }
      }
      const entries = collectDenominationEntries(row);
      const match = entries.find((e) => e.label === label);
      if (match && row.denomination != null) {
        return `${Number(row.denomination)}:${row.instrument_type || 'note'}`;
      }
    }
    return 'all';
  };

  const trendData = useMemo(() => {
    const bucketCount = dateRange === '7d' ? 7 : dateRange === '90d' ? 12 : dateRange === 'all' ? 14 : 10;
    const useWeekly = dateRange === '90d' || dateRange === 'all';
    const now = new Date();
    const labels = [];
    const keys = [];

    if (useWeekly) {
      for (let i = bucketCount - 1; i >= 0; i -= 1) {
        const end = new Date(now);
        end.setDate(now.getDate() - (i * 7));
        const start = new Date(end);
        start.setDate(end.getDate() - 6);
        const key = `${manilaDayKey(start.toISOString())}_${manilaDayKey(end.toISOString())}`;
        keys.push({ type: 'week', start, end, key });
        labels.push(`${formatShortDay(manilaDayKey(start.toISOString()))}`);
      }
    } else {
      for (let i = bucketCount - 1; i >= 0; i -= 1) {
        const day = new Date(now);
        day.setDate(now.getDate() - i);
        const key = manilaDayKey(day.toISOString());
        keys.push({ type: 'day', key, start: day, end: day });
        labels.push(formatShortDay(key));
      }
    }

    const counts = keys.map((bucket) => {
      if (bucket.type === 'day') {
        return filteredIncidents.filter((row) => manilaDayKey(row.created_at) === bucket.key).length;
      }
      const startMs = new Date(bucket.start).setHours(0, 0, 0, 0);
      const endMs = new Date(bucket.end).setHours(23, 59, 59, 999);
      return filteredIncidents.filter((row) => {
        const at = new Date(row.created_at || 0).getTime();
        return Number.isFinite(at) && at >= startMs && at <= endMs;
      }).length;
    });

    return {
      hasData: counts.some((n) => n > 0),
      modeLabel: useWeekly ? 'Weekly volume' : 'Daily volume',
      labels,
      counts,
      rows: labels.map((label, i) => ({ label, count: counts[i] })),
    };
  }, [filteredIncidents, dateRange]);

  const feedItems = useMemo(() => {
    const feedback = filteredReports.map((report) => ({
      id: `fb-${report.id}`,
      sourceId: report.id,
      kind: 'feedback',
      title: report.name || 'Unknown Reporter',
      category: report.category || 'General',
      location: report.screen || 'App feedback',
      badge: report.tag || 'Unscored',
      badgeColor: SENTIMENT_BADGE_COLOR[report.tag] || 'gray',
      timeLabel: report.timeLabel || formatFeedTime(report.created_at || report.timestamp),
      timestamp: report.timestamp || (report.created_at ? new Date(report.created_at).getTime() : 0),
    }));

    const incidents = filteredIncidents.map((row) => ({
      id: `cf-${row.id}`,
      sourceId: row.id,
      caseNumber: row.case_number,
      kind: 'incident',
      title: row.case_number || (row.is_anonymous ? 'Anonymous incident' : (row.reporter_name || 'Counterfeit report')),
      category: row.venue_type || 'Incident',
      location: [row.barangay, row.venue_type].filter(Boolean).join(' · ') || 'Valenzuela',
      badge: row.status || 'Pending',
      badgeColor: STATUS_BADGE_COLOR[row.status] || 'gray',
      timeLabel: formatFeedTime(row.created_at),
      timestamp: row.created_at ? new Date(row.created_at).getTime() : 0,
    }));

    return [...feedback, ...incidents]
      .sort((a, b) => b.timestamp - a.timestamp)
      .slice(0, 8);
  }, [filteredReports, filteredIncidents]);

  const topBarangayCount = topBarangays[0]?.[1] || 0;

  const kpis = [
    {
      id: 'open',
      label: 'Open Incidents',
      value: openIncidentCount,
      subtitle: `${filteredIncidents.length} counterfeit in range`,
      icon: Shield01,
      tone: 'bg-warning-primary text-warning-primary',
      onClick: () => onNavigateFilter?.({ view: 'counterfeit', statusFilter: 'open' }),
    },
    {
      id: 'flagged',
      label: 'Flagged Currency',
      value: interceptedPieces,
      subtitle: `${formatPeso(flaggedFaceValue)} face value`,
      icon: Coins01,
      tone: 'bg-utility-indigo-50 text-utility-indigo-600',
      onClick: () => onNavigateFilter?.({ view: 'counterfeit', statusFilter: 'all' }),
    },
    {
      id: 'top-denom',
      label: 'Top Denomination',
      value: topDenomLabel,
      subtitle: filteredIncidents.length
        ? `${topDenomCount} piece${topDenomCount === 1 ? '' : 's'} in range`
        : 'No incidents in range',
      icon: Coins01,
      tone: 'bg-brand-primary text-brand-secondary',
      valueClass: 'text-lg leading-tight',
      onClick: () => onNavigateFilter?.({
        view: 'counterfeit',
        statusFilter: 'all',
        denomFilter: resolveDenomFilterKey(topDenomLabel),
      }),
    },
    {
      id: 'top-area',
      label: 'Top Barangay',
      value: topBarangayLabel,
      subtitle: filteredIncidents.length
        ? `${topBarangayCount} incident${topBarangayCount === 1 ? '' : 's'} in range`
        : 'No incidents in range',
      icon: Map01,
      tone: 'bg-utility-purple-50 text-utility-purple-600',
      valueClass: 'text-lg leading-tight',
      onClick: () => onNavigateFilter?.({
        view: 'counterfeit',
        statusFilter: 'all',
        barangayFilter: topBarangayLabel !== '—' ? topBarangayLabel : 'all',
      }),
    },
  ];

  const handleFeedClick = (item) => {
    if (item.kind === 'feedback' && onOpenReport) {
      onOpenReport(item.sourceId);
      return;
    }
    if (item.kind === 'incident') {
      if (onOpenIncident) {
        onOpenIncident({
          id: item.sourceId,
          case_number: item.caseNumber,
        });
        return;
      }
      if (onOpenIncidents) onOpenIncidents();
    }
  };

  const exportIncidentRows = useMemo(() => {
    if (exportScope === 'all') return safeIncidents;
    return filterIncidentsByDateRange(safeIncidents, exportDatePreset, customStart, customEnd);
  }, [exportScope, safeIncidents, exportDatePreset, customStart, customEnd]);

  const exportFeedbackRows = useMemo(() => {
    if (exportScope === 'all') return safeReports;
    return filterIncidentsByDateRange(safeReports, exportDatePreset, customStart, customEnd);
  }, [exportScope, safeReports, exportDatePreset, customStart, customEnd]);

  const exportStats = useMemo(() => buildExecutiveStats(exportIncidentRows), [exportIncidentRows]);

  const handleDownloadCsv = () => {
    downloadIncidentCsv(exportIncidentRows);
    setExportOpen(false);
    onExport?.({
      type: 'toast',
      title: 'Export ready',
      description: `${exportIncidentRows.length} incident${exportIncidentRows.length === 1 ? '' : 's'} CSV.`,
      auditAction: `Exported Dashboard CSV (${exportDatePreset}, ${exportIncidentRows.length} incidents)`,
    });
  };

  const handlePrintSummary = () => {
    // An empty period is confirmed inside ExportDialog before this runs.
    setExportOpen(false);
    onPrintDossier?.({
      mode: 'masterlist',
      incidents: exportIncidentRows,
      feedback: exportFeedbackRows,
      includePatternSummary: true,
      meta: buildExportReportMeta({
        scope: exportScope,
        datePreset: exportScope === 'all' ? 'all' : exportDatePreset,
        customStart,
        customEnd,
        statusFilter: 'all',
        source: 'dashboard',
        preparedBy: adminName || 'PDAO Digital Services Unit',
      }),
    });
    onExport?.({
      type: 'toast',
      title: 'Print ready',
      description: `${exportIncidentRows.length} incident${exportIncidentRows.length === 1 ? '' : 's'}, ${exportFeedbackRows.length} feedback.`,
      auditAction: `Exported Executive Monitoring PDF (${exportDatePreset}, ${exportIncidentRows.length} incidents, ${exportFeedbackRows.length} feedback)`,
    });
  };

  const sentimentChartData = useMemo(() => ({
    labels: sentimentData.values.map((item) => item.label),
    datasets: [{
      data: sentimentData.values.map((item) => item.value),
      backgroundColor: sentimentData.values.map((item) => CHART_COLORS[item.label] || item.color),
      borderWidth: 0,
      hoverOffset: 4,
    }],
  }), [sentimentData]);

  const sentimentChartOptions = useMemo(() => ({
    responsive: true,
    maintainAspectRatio: false,
    cutout: '68%',
    plugins: {
      legend: {
        position: 'bottom',
        labels: {
          boxWidth: 10,
          boxHeight: 10,
          padding: 12,
          font: { size: 11 },
          color: '#3e4a57',
        },
      },
      tooltip: {
        callbacks: {
          label(ctx) {
            const total = ctx.dataset.data.reduce((s, n) => s + n, 0) || 1;
            const pct = Math.round((ctx.raw / total) * 100);
            return ` ${ctx.label}: ${ctx.raw} (${pct}%)`;
          },
        },
      },
      centerPercent: {
        text: `${sentimentRate}%`,
        sub: 'POSITIVE',
        color: '#1b2430',
        subColor: '#94a3b8',
      },
    },
  }), [sentimentRate]);

  const DASHBOARD_DATE_PRESETS = [
    ['7d', 'Last 7 Days'],
    ['30d', 'Last 30 Days'],
    ['90d', 'Last 90 Days'],
    ['all', 'All Time'],
    ['custom', 'Custom'],
  ];

  return (
    <>
      <AppHeader />

      <div className="min-h-[calc(100vh-3.5rem)] bg-secondary">
      <div className="mx-auto max-w-[1600px] space-y-8 p-4 sm:space-y-10 sm:p-6 lg:p-8">
        {dataError ? (
          <Alert tone="warning" title={dataError}>
            {onRetry ? (
              <div className="mt-2">
                <Button type="button" color="secondary" size="sm" onClick={onRetry}>
                  Retry
                </Button>
              </div>
            ) : null}
          </Alert>
        ) : null}

        <header className="flex flex-col gap-6 lg:flex-row lg:items-start lg:justify-between">
          <div className="min-w-0">
            <p className="text-sm font-medium text-tertiary">{rangeLabel}</p>
            <h1 className="mt-1 font-display text-display-sm font-semibold tracking-tight text-primary">
              Dashboard
            </h1>
          </div>
          <div className="flex shrink-0 flex-wrap items-center gap-3">
            <DateRangeToggle value={dateRange} onChange={setDateRange} />
            <Button
              type="button"
              size="sm"
              color="secondary"
              iconLeading={Download01}
              onClick={() => setExportOpen(true)}
            >
              Export
            </Button>
          </div>
        </header>

        <section className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
          {kpis.map((kpi) => {
            const Icon = kpi.icon;
            return (
              <button
                key={kpi.id}
                type="button"
                onClick={kpi.onClick}
                className={`${CARD} flex cursor-pointer items-start gap-4 text-left transition hover:shadow-md focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-solid`}
              >
                <div className={`flex size-11 shrink-0 items-center justify-center rounded-xl ${kpi.tone}`}>
                  <Icon className="size-5" aria-hidden="true" />
                </div>
                <div className="min-w-0 flex-1">
                  <p className="text-xs font-medium text-tertiary">{kpi.label}</p>
                  <p className={`mt-0.5 font-display font-semibold text-primary ${kpi.valueClass || 'text-xl'}`}>
                    {kpi.value}
                  </p>
                  <p className="mt-1 text-xs text-quaternary">{kpi.subtitle}</p>
                </div>
              </button>
            );
          })}
        </section>

        <DashboardSection
          title="Counterfeit incidents"
          action={(
            <Button type="button" color="link-color" size="sm" onClick={onOpenIncidents}>
              View incidents
            </Button>
          )}
        >
          <article className={`${CARD} p-6 lg:p-7`}>
            <div className="grid grid-cols-1 divide-y divide-secondary xl:grid-cols-5 xl:divide-x xl:divide-y-0">
              <div className="pb-8 xl:col-span-3 xl:pb-0 xl:pr-8">
                <div className="flex items-start justify-between gap-3">
                  <div>
                    <h3 className="text-sm font-semibold text-primary">Incident volume</h3>
                    <p className="mt-0.5 text-xs text-tertiary">
                      {trendData.modeLabel} · {filteredIncidents.length} incident{filteredIncidents.length === 1 ? '' : 's'}
                    </p>
                  </div>
                  <TrendUp01 className="size-5 shrink-0 text-fg-quaternary" aria-hidden="true" />
                </div>
                {trendData.hasData ? (
                  <>
                  <div className="mt-2 w-full" aria-hidden="true">
                    <LineChart
                      height={240}
                      xAxis={[{
                        data: trendData.labels,
                        scaleType: 'point',
                        tickLabelStyle: { fontSize: 10, fill: '#3e4a57' },
                      }]}
                      yAxis={[{
                        min: 0,
                        tickMinStep: 1,
                        tickLabelStyle: { fontSize: 10, fill: '#3e4a57' },
                      }]}
                      series={[{
                        data: trendData.counts,
                        label: 'Incidents',
                        color: CHART_BLUE,
                        curve: 'monotoneX',
                        area: true,
                        showMark: true,
                      }]}
                      grid={{ horizontal: true }}
                      margin={{ left: 40, right: 16, top: 16, bottom: 32 }}
                      slotProps={{ legend: { hidden: true } }}
                    />
                  </div>
                  <ul className="sr-only">
                    {trendData.labels.map((label, index) => (
                      <li key={`${label}-${index}`}>
                        {label}: {trendData.counts[index]} incident{trendData.counts[index] === 1 ? '' : 's'}
                      </li>
                    ))}
                  </ul>
                  </>
                ) : (
                  <EmptyState icon={TrendUp01} message="No incidents in this period." />
                )}
              </div>

              <div className="pt-8 xl:col-span-2 xl:pt-0 xl:pl-8">
                <h3 className="text-sm font-semibold text-primary">Summary</h3>
                <p className="mt-0.5 text-xs text-tertiary">
                  {filteredIncidents.length
                    ? `${totalPatternPieces} pieces flagged`
                    : 'No incidents in this period'}
                </p>
                {filteredIncidents.length === 0 ? (
                  <EmptyState icon={Coins01} message="No incidents in this period." />
                ) : (
                  <dl className="mt-5 space-y-5">
                    <div>
                      <dt className="text-xs font-medium text-quaternary">Top denomination</dt>
                      <dd className="mt-1 text-base font-semibold text-primary">{topDenomLabel}</dd>
                      <dd className="text-xs text-tertiary">{topDenomCount} piece{topDenomCount === 1 ? '' : 's'}</dd>
                    </div>
                    <div>
                      <dt className="text-xs font-medium text-quaternary">Top barangay</dt>
                      <dd className="mt-1 text-base font-semibold text-primary">{topBarangayLabel}</dd>
                      <dd className="text-xs text-tertiary">{topBarangayCount} incident{topBarangayCount === 1 ? '' : 's'}</dd>
                    </div>
                    <div>
                      <dt className="text-xs font-medium text-quaternary">Flagged face value</dt>
                      <dd className="mt-1 text-base font-semibold text-primary">{formatPeso(flaggedFaceValue)}</dd>
                      <dd className="text-xs text-tertiary">{interceptedPieces} piece{interceptedPieces === 1 ? '' : 's'} intercepted</dd>
                    </div>
                  </dl>
                )}
              </div>
            </div>

            <div className="my-8 h-px bg-secondary" />

            <div>
              <h3 className="text-sm font-semibold text-primary">Patterns</h3>
              {filteredIncidents.length === 0 ? (
                <EmptyState icon={Coins01} message="No incidents in this period." />
              ) : (
                <div className="mt-5 grid grid-cols-1 divide-y divide-secondary xl:grid-cols-3 xl:divide-x xl:divide-y-0">
                  <div className="pb-8 xl:pb-0 xl:pr-6">
                    <PatternDistributionChart
                      title="By denomination"
                      variant="pie"
                      rows={denomPatternRows}
                      valueLabel="piece"
                      emptyMessage="No denomination data."
                      onRowClick={(row) => onNavigateFilter?.({
                        view: 'counterfeit',
                        statusFilter: 'all',
                        denomFilter: resolveDenomFilterKey(row.label),
                      })}
                    />
                  </div>
                  <div className="py-8 xl:px-6 xl:py-0">
                    <PatternDistributionChart
                      title="By barangay"
                      rows={barangayPatternRows}
                      valueLabel="incident"
                      barColors={HOTSPOT_BAR_COLORS}
                      emptyMessage="No barangay data."
                      onRowClick={(row) => onNavigateFilter?.({
                        view: 'counterfeit',
                        statusFilter: 'all',
                        barangayFilter: row.barangayFilter,
                      })}
                    />
                  </div>
                  <div className="pt-8 xl:pt-0 xl:pl-6">
                    <PatternDistributionChart
                      title="By venue type"
                      rows={venuePatternRows}
                      valueLabel="piece"
                      barColors={VENUE_BAR_COLORS}
                      emptyMessage="No venue data."
                      onRowClick={(row) => onNavigateFilter?.({
                        view: 'counterfeit',
                        statusFilter: 'all',
                        venueFilter: row.venueFilter,
                      })}
                    />
                  </div>
                </div>
              )}
            </div>
          </article>
        </DashboardSection>

        <DashboardSection
          title="Feedback"
          action={(
            <Button type="button" color="link-color" size="sm" onClick={onOpenReports}>
              View reports
            </Button>
          )}
        >
          <div className="grid grid-cols-1 gap-4 xl:grid-cols-5">
            <article className={`${CARD} p-6 xl:col-span-2`}>
              <div className="flex items-start justify-between gap-3">
                <div>
                  <h3 className="text-sm font-semibold text-primary">Sentiment</h3>
                  <p className="mt-0.5 text-xs text-tertiary">
                    {scoredReports.length} scored submission{scoredReports.length === 1 ? '' : 's'}
                  </p>
                </div>
                <PieChart01 className="size-5 shrink-0 text-fg-quaternary" aria-hidden="true" />
              </div>
              {sentimentData.hasData ? (
                <>
                  <div className="relative mx-auto mt-2 h-[220px] w-full max-w-[260px]" aria-hidden="true">
                    <Doughnut
                      data={sentimentChartData}
                      options={sentimentChartOptions}
                      plugins={[centerPercentPlugin]}
                    />
                  </div>
                  <ul className="sr-only">
                    {sentimentData.values.map((item) => (
                      <li key={item.label}>{item.label}: {item.value}</li>
                    ))}
                  </ul>
                  <p className="mt-4 text-xs text-tertiary">
                    Top category: <span className="font-semibold text-secondary">{topCategory}</span>
                    {' · '}
                    {unreadInRange || unreadCount} unread
                    {topPainPoint ? ` · ${topPainPoint}` : ''}
                  </p>
                </>
              ) : (
                <EmptyState icon={PieChart01} message="No scored feedback in this period." />
              )}
            </article>

            <article className={`${CARD} p-6 xl:col-span-3`}>
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div>
                  <h3 className="text-sm font-semibold text-primary">Recent</h3>
                  <p className="mt-0.5 text-xs text-tertiary">
                    {filteredReports.length} feedback · {filteredIncidents.length} incidents
                  </p>
                </div>
                <div className="flex flex-wrap gap-2">
                  <Button type="button" color="secondary" size="sm" onClick={onOpenIncidents}>
                    Incidents
                  </Button>
                  <Button type="button" color="link-color" size="sm" onClick={onOpenReports}>
                    Feedback
                  </Button>
                </div>
              </div>
              {reportsLoading ? (
                <EmptyState icon={Hourglass01} message="Loading…" />
              ) : feedItems.length === 0 ? (
                <EmptyState icon={Inbox01} message="No records in this period." />
              ) : (
                <div className="mt-4 overflow-x-auto">
                  <table className="w-full text-left">
                  <caption className="sr-only">Latest incidents and feedback</caption>
                  <thead>
                    <tr className="border-b border-secondary text-xs font-medium text-quaternary">
                        <th className="pb-2 pr-5 font-semibold lg:pr-0">Title / Case ID</th>
                        <th className="pb-2 pr-5 font-semibold lg:pr-0">Category</th>
                        <th className="pb-2 pr-5 font-semibold lg:pr-0">Barangay / Venue</th>
                        <th className="pb-2 pr-5 font-semibold lg:pr-0">Status</th>
                        <th className="pb-2 text-right font-semibold">Time</th>
                      </tr>
                    </thead>
                  <tbody className="divide-y divide-secondary">
                    {feedItems.map((item) => (
                      <tr
                        key={item.id}
                        className="cursor-pointer hover:bg-secondary/70"
                          onClick={() => handleFeedClick(item)}
                        >
                          <td className="max-w-[180px] py-3 pr-5 text-sm font-semibold text-primary lg:pr-0">
                            <button
                              type="button"
                              className="block w-full truncate border-0 bg-transparent p-0 text-left text-sm font-semibold text-primary"
                              aria-label={`Open ${item.kind === 'incident' ? 'case' : 'feedback'} ${item.title}, ${item.location}, ${item.badge}`}
                              onClick={(event) => {
                                event.stopPropagation();
                                handleFeedClick(item);
                              }}
                            >
                              {item.title}
                            </button>
                          </td>
                          <td className="py-3 pr-5 text-xs text-tertiary lg:pr-0">{item.category}</td>
                          <td className="max-w-[160px] truncate py-3 pr-5 text-xs text-tertiary lg:pr-0">{item.location}</td>
                          <td className="py-3 pr-5 lg:pr-0">
                            <Badge type="pill-color" color={item.badgeColor} size="sm">
                              {item.badge}
                            </Badge>
                          </td>
                          <td className="whitespace-nowrap py-3 text-right text-[11px] text-quaternary">{item.timeLabel}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </article>
          </div>
        </DashboardSection>
      </div>
      </div>

      <ExportDialog
        open={exportOpen}
        onClose={() => setExportOpen(false)}
        title="Export"
        scope={exportScope}
        onScopeChange={setExportScope}
        scopeOptions={[
          {
            id: 'period',
            label: 'Selected period',
            count: filterIncidentsByDateRange(safeIncidents, exportDatePreset, customStart, customEnd).length,
          },
          { id: 'all', label: 'All records', count: safeIncidents.length },
        ]}
        datePreset={exportDatePreset}
        onDatePresetChange={setExportDatePreset}
        datePresets={DASHBOARD_DATE_PRESETS}
        customStart={customStart}
        customEnd={customEnd}
        onCustomStartChange={setCustomStart}
        onCustomEndChange={setCustomEnd}
        previewStats={[
          { label: 'Total Cases', value: exportStats.total },
          { label: 'Confirmed Fakes', value: exportStats.confirmedFakes },
          { label: 'Top Barangay', value: exportStats.topBarangay },
        ]}
        previewFooter={`${formatPeso(exportStats.interceptedValue)} intercepted · ${exportFeedbackRows.length} feedback`}
        formats={['csv', 'pdf']}
        csvLabel="Incidents (CSV)"
        pdfLabel="PDF"
        filteredIncidentCount={exportIncidentRows.length}
        filteredFeedbackCount={exportFeedbackRows.length}
        onDownloadCsv={handleDownloadCsv}
        onGeneratePdf={handlePrintSummary}
      />
    </>
  );
}

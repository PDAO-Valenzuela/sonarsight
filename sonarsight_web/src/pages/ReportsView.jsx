import { useState, useEffect, useMemo, useRef } from 'react';
import {
  AlertTriangle,
  DownloadCloud02,
  Eye,
  Inbox01,
  Lightbulb02,
  MessageChatSquare,
  Minus,
  Monitor01,
  Phone01,
  RefreshCcw01,
  SearchLg,
  ThumbsDown,
  ThumbsUp,
  User01,
  Wifi,
  XClose,
} from '@untitledui/icons';
import AppHeader from '../components/AppHeader';
import ExportDialog from '../components/ExportDialog';
import ReportDescriptionBlock from '../components/ReportDescriptionBlock';
import { Table, TableCard } from '@/components/ui/application/table/table';
import { Alert } from '@/components/ui/Alert';
import { Avatar } from '@/components/ui/base/avatar/avatar';
import { Badge, BadgeWithIcon } from '@/components/ui/base/badges/badges';
import { Button } from '@/components/ui/base/buttons/button';
import { DateFilterField } from '@/components/ui/DateFilterField';
import { EmptyState } from '@/components/ui/EmptyState';
import { FilterBar } from '@/components/ui/FilterBar';
import { FilterSelect } from '@/components/ui/FilterSelect';
import { ListPagination, PAGE_SIZE } from '@/components/ui/ListPagination';
import { filterIncidentsByDateRange } from '../lib/counterfeitIncidents';

const CARD = 'rounded-2xl border border-secondary bg-primary shadow-xs';

const CATEGORY_META = {
  Bug: { color: 'error', icon: AlertTriangle },
  Suggestion: { color: 'blue', icon: Lightbulb02 },
  Usability: { color: 'purple', icon: Eye },
  General: { color: 'gray', icon: MessageChatSquare },
};

const SENTIMENT_META = {
  Positive: { color: 'success', icon: ThumbsUp },
  Neutral: { color: 'warning', icon: Minus },
  Negative: { color: 'error', icon: ThumbsDown },
};

const categoryMeta = (cat) => CATEGORY_META[cat] ?? CATEGORY_META.General;
const sentimentMeta = (tag) => (tag ? SENTIMENT_META[tag] : null);

const SENTIMENT_ITEMS = [
  { id: 'All', label: 'All sentiments' },
  { id: 'Positive', label: 'Positive' },
  { id: 'Neutral', label: 'Neutral' },
  { id: 'Negative', label: 'Negative' },
  { id: 'None', label: 'No sentiment' },
];

const SORT_ITEMS = [
  { id: 'recent', label: 'Most recent' },
  { id: 'oldest', label: 'Oldest' },
];

const selectClass = 'h-10 w-full rounded-lg border border-primary bg-primary pl-9 pr-3 text-sm text-primary shadow-xs outline-none ring-brand focus:ring-2';

const excerpt = (text, max = 88) => {
  const trimmed = (text || '').trim();
  if (!trimmed) return '—';
  if (trimmed.length <= max) return trimmed;
  return `${trimmed.slice(0, max).trim()}…`;
};

function StatCard({ label, value, sub, icon: Icon, iconTone, valueClass = 'text-xl' }) {
  return (
    <article className={`${CARD} flex items-start gap-4 p-4`}>
      {Icon ? (
        <div className={`flex size-11 shrink-0 items-center justify-center rounded-xl ${iconTone}`}>
          <Icon className="size-5" aria-hidden="true" />
        </div>
      ) : null}
      <div className="min-w-0 flex-1">
        <p className="text-xs font-medium text-tertiary">{label}</p>
        <p className={`mt-0.5 font-display font-semibold text-primary ${valueClass}`}>{value}</p>
        {sub ? <p className="mt-1 text-xs text-quaternary">{sub}</p> : null}
      </div>
    </article>
  );
}

function ReportDetailPanel({ report, onClose, onViewUser }) {
  const panelRef = useRef(null);

  useEffect(() => {
    if (!report?.id) return;
    panelRef.current?.focus();
  }, [report?.id]);

  if (!report) return null;

  const cat = categoryMeta(report.category);
  const sent = sentimentMeta(report.tag);
  const CatIcon = cat.icon;
  const SentIcon = sent?.icon;

  const techRows = [
    { icon: Phone01, label: 'Device', value: report.device },
    { icon: Monitor01, label: 'App version', value: report.appVersion },
    { icon: Eye, label: 'Vision type', value: report.visionType },
    { icon: MessageChatSquare, label: 'Screen', value: report.screen },
    { icon: Wifi, label: 'Network', value: report.network },
  ];

  return (
    <aside
      ref={panelRef}
      tabIndex={-1}
      aria-label={`Feedback from ${report.name}`}
      className={`${CARD} flex flex-col overflow-hidden outline-none xl:sticky xl:top-6 xl:max-h-[calc(100vh-7rem)]`}
    >
      <div className="flex items-start justify-between gap-3 border-b border-secondary px-5 py-4">
        <div className="flex min-w-0 items-center gap-3">
          <Avatar size="md" initials={report.initials} contrastBorder />
          <div className="min-w-0">
            <p className="truncate font-semibold text-primary">{report.name}</p>
            <p className="text-xs text-tertiary">{report.timeLabel}</p>
          </div>
        </div>
        <Button
          type="button"
          color="tertiary"
          size="sm"
          iconLeading={XClose}
          onClick={onClose}
          aria-label="Close details"
        />
      </div>

      <div className="flex-1 space-y-5 overflow-y-auto p-5">
        <div className="flex flex-wrap gap-2">
          <BadgeWithIcon type="pill-color" color={cat.color} size="sm" iconLeading={CatIcon}>
            {report.category}
          </BadgeWithIcon>
          {sent && SentIcon ? (
            <BadgeWithIcon type="pill-color" color={sent.color} size="sm" iconLeading={SentIcon}>
              {report.tag}
            </BadgeWithIcon>
          ) : (
            <Badge type="pill-color" color="gray" size="sm">No sentiment</Badge>
          )}
          {!report.isRead ? (
            <Badge type="pill-color" color="brand" size="sm">Unread</Badge>
          ) : null}
        </div>

        <ReportDescriptionBlock
          title="Details"
          text={report.summary}
          emptyLabel="No details provided."
        />

        <div>
          <h3 className="text-xs font-semibold uppercase tracking-wide text-quaternary">Technical details</h3>
          <dl className="mt-2 divide-y divide-secondary rounded-xl border border-secondary">
            {techRows.map(({ icon: Icon, label, value }) => (
              <div key={label} className="flex items-start gap-3 px-4 py-3">
                <Icon className="mt-0.5 size-4 shrink-0 text-fg-quaternary" aria-hidden="true" />
                <div className="min-w-0">
                  <dt className="text-xs font-medium text-quaternary">{label}</dt>
                  <dd className="mt-0.5 text-sm text-secondary">{value}</dd>
                </div>
              </div>
            ))}
          </dl>
          <p className="mt-3 text-[11px] leading-relaxed text-quaternary">
            For official PDAO use only.
          </p>
        </div>

        <Button
          type="button"
          color="secondary"
          size="md"
          iconLeading={User01}
          className="w-full"
          onClick={() => onViewUser(report.name)}
        >
          All reports by this user
        </Button>
      </div>
    </aside>
  );
}

export default function ReportsView({
  dataError,
  expandedReportId,
  filteredReports: allFilteredReports,
  onExport,
  onNotificationsClick: _onNotificationsClick,
  onRefresh,
  onReportCategoryChange,
  onReportSentimentChange,
  onReportSortChange,
  onGoToSettings,
  onToggleReportDetails,
  onViewUser,
  reportCategories,
  reportCategory,
  reportSentiment,
  reportSort,
  reportsLoading,
  totalReports,
  unreadCount,
}) {
  const [currentPage, setCurrentPage] = useState(1);
  const [dateFrom, setDateFrom] = useState('');
  const [dateTo, setDateTo] = useState('');
  const [query, setQuery] = useState('');
  const [exportOpen, setExportOpen] = useState(false);
  const [refreshing, setRefreshing] = useState(false);
  const [exportScope, setExportScope] = useState('filtered');
  const [datePreset, setDatePreset] = useState('custom');
  const [customStart, setCustomStart] = useState('');
  const [customEnd, setCustomEnd] = useState('');

  const filteredReports = useMemo(() => allFilteredReports.filter((r) => {
    if (dateFrom) {
      const from = new Date(dateFrom).setHours(0, 0, 0, 0);
      if (r.timestamp < from) return false;
    }
    if (dateTo) {
      const to = new Date(dateTo).setHours(23, 59, 59, 999);
      if (r.timestamp > to) return false;
    }
    return true;
  }), [allFilteredReports, dateFrom, dateTo]);

  const searchedReports = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return filteredReports;
    return filteredReports.filter((r) => (
      [r.name, r.category, r.tag, r.summary, r.device, r.screen, r.appVersion, r.visionType]
        .filter(Boolean)
        .join(' ')
        .toLowerCase()
        .includes(q)
    ));
  }, [filteredReports, query]);

  const stats = useMemo(() => {
    const pos = filteredReports.filter((r) => r.tag === 'Positive').length;
    const neg = filteredReports.filter((r) => r.tag === 'Negative').length;
    const unread = filteredReports.filter((r) => !r.isRead).length;
    const categoryCounts = filteredReports.reduce((acc, row) => {
      const key = row.category || 'General';
      acc[key] = (acc[key] || 0) + 1;
      return acc;
    }, {});
    const topCategory = Object.entries(categoryCounts).sort((a, b) => b[1] - a[1])[0]?.[0] || '—';
    return { pos, neg, unread, topCategory };
  }, [filteredReports]);

  const selectedReport = useMemo(
    () => filteredReports.find((r) => r.id === expandedReportId) || null,
    [filteredReports, expandedReportId]
  );

  useEffect(() => {
    setCurrentPage(1);
  }, [searchedReports.length, reportCategory, reportSentiment, reportSort, dateFrom, dateTo, query]);

  useEffect(() => {
    if (!expandedReportId) return;
    const index = searchedReports.findIndex((r) => r.id === expandedReportId);
    if (index >= 0) {
      setCurrentPage(Math.floor(index / PAGE_SIZE) + 1);
    }
    // Jump only when a different report is opened. Including the list in the
    // deps snapped pagination back to the open report on every Next click.
    // eslint-disable-next-line react-hooks/exhaustive-deps -- page is user-controlled after open
  }, [expandedReportId]);

  useEffect(() => {
    if (exportOpen) {
      setCustomStart(dateFrom);
      setCustomEnd(dateTo);
      setDatePreset(dateFrom || dateTo ? 'custom' : 'all');
    }
  }, [exportOpen, dateFrom, dateTo]);

  const exportRows = useMemo(() => {
    if (exportScope === 'all') {
      return filterIncidentsByDateRange(allFilteredReports, datePreset, customStart, customEnd);
    }
    return filterIncidentsByDateRange(
      allFilteredReports,
      datePreset,
      customStart || dateFrom,
      customEnd || dateTo
    );
  }, [exportScope, allFilteredReports, datePreset, customStart, customEnd, dateFrom, dateTo]);

  const pageStart = (currentPage - 1) * PAGE_SIZE;
  const pagedReports = searchedReports.slice(pageStart, pageStart + PAGE_SIZE);
  const tableItems = pagedReports.map((report) => ({ ...report, id: report.id }));
  const hasDateFilter = Boolean(dateFrom || dateTo);
  const hasSearch = Boolean(query.trim());

  const categoryItems = reportCategories.map((category) => ({ id: category, label: category }));

  const feedbackHeader = [
    'Name',
    'Category',
    'Tag',
    'Vision Type',
    'Device',
    'App Version',
    'Screen',
    'Network',
    'Time',
    'Summary',
  ];
  const mapFeedbackRow = (report) => [
    report.name,
    report.category,
    report.tag,
    report.visionType,
    report.device,
    report.appVersion,
    report.screen,
    report.network,
    report.timeLabel,
    report.summary,
  ];

  const handleDownloadCsv = () => {
    setExportOpen(false);
    onExport(exportRows, 'reports.csv', feedbackHeader, mapFeedbackRow, 'csv');
  };

  const handleDownloadExcel = () => {
    setExportOpen(false);
    onExport(exportRows, 'reports.xlsx', feedbackHeader, mapFeedbackRow, 'excel');
  };

  const sentimentCounts = useMemo(() => {
    const pos = exportRows.filter((r) => r.tag === 'Positive').length;
    const neu = exportRows.filter((r) => r.tag === 'Neutral').length;
    const neg = exportRows.filter((r) => r.tag === 'Negative').length;
    return { pos, neu, neg };
  }, [exportRows]);

  const handleRowSelect = (reportId) => {
    onToggleReportDetails(reportId);
  };

  return (
    <>
      <AppHeader />

      <div className="min-h-[calc(100vh-3.5rem)] bg-secondary p-4 sm:p-6 md:p-8">
        <div className="mx-auto max-w-7xl space-y-5">
          <div className="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
            <div>
              <h2 className="font-display text-display-sm font-semibold tracking-tight text-primary">
                Feedback Reports
              </h2>
            </div>
            <div className="flex flex-col gap-2 sm:flex-row sm:items-center">
              <div className="relative min-w-0 sm:w-72">
                <SearchLg className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-fg-quaternary" />
                <input
                  type="search"
                  className={selectClass}
                  placeholder="Search reports, devices, screens…"
                  value={query}
                  onChange={(e) => setQuery(e.target.value)}
                  aria-label="Search feedback reports"
                />
              </div>
              <Button
                color="primary"
                size="md"
                iconLeading={DownloadCloud02}
                onClick={() => setExportOpen(true)}
              >
                Export
              </Button>
              <Button
                color="secondary"
                size="md"
                iconLeading={RefreshCcw01}
                isDisabled={refreshing || reportsLoading}
                isLoading={refreshing || reportsLoading}
                onClick={async () => {
                  if (!onRefresh) return;
                  setRefreshing(true);
                  try {
                    await onRefresh();
                  } finally {
                    setRefreshing(false);
                  }
                }}
              >
                Refresh
              </Button>
            </div>
          </div>

          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
            <StatCard
              label="Total reports"
              value={filteredReports.length}
              sub={totalReports != null && totalReports !== filteredReports.length
                ? `${totalReports} overall`
                : null}
              icon={MessageChatSquare}
              iconTone="bg-brand-primary text-brand-secondary"
            />
            <StatCard
              label="Unread"
              value={stats.unread || unreadCount || 0}
              sub={null}
              icon={Inbox01}
              iconTone={(stats.unread || unreadCount || 0) > 0
                ? 'bg-utility-indigo-50 text-utility-indigo-600'
                : 'bg-secondary text-fg-quaternary'}
            />
            <StatCard
              label="Negative"
              value={stats.neg}
              sub={`${stats.pos} positive`}
              icon={ThumbsDown}
              iconTone={stats.neg > 0
                ? 'bg-utility-red-50 text-utility-red-700'
                : 'bg-secondary text-fg-quaternary'}
            />
            <StatCard
              label="Top category"
              value={stats.topCategory}
              sub={null}
              icon={categoryMeta(stats.topCategory).icon}
              iconTone="bg-utility-purple-50 text-utility-purple-600"
              valueClass="text-lg leading-tight"
            />
          </div>

          <FilterBar
            title="Filters"
            actions={
              (hasDateFilter || hasSearch) ? (
                <Button
                  color="secondary"
                  size="sm"
                  onClick={() => {
                    setDateFrom('');
                    setDateTo('');
                    setQuery('');
                  }}
                >
                  Clear filters
                </Button>
              ) : null
            }
          >
            <FilterSelect
              label="Category"
              value={reportCategory}
              onChange={onReportCategoryChange}
              items={categoryItems}
            />
            <FilterSelect
              label="Sentiment"
              value={reportSentiment}
              onChange={onReportSentimentChange}
              items={SENTIMENT_ITEMS}
            />
            <FilterSelect
              label="Sort By"
              value={reportSort}
              onChange={onReportSortChange}
              items={SORT_ITEMS}
            />
            <DateFilterField
              label="Date From"
              value={dateFrom}
              onChange={setDateFrom}
            />
            <DateFilterField
              label="Date To"
              value={dateTo}
              onChange={setDateTo}
            />
          </FilterBar>

          {dataError ? <Alert tone="error">{dataError}</Alert> : null}

          <div className={`grid grid-cols-1 gap-5 ${selectedReport ? 'xl:grid-cols-5' : ''}`}>
            <div className={selectedReport ? 'xl:col-span-3' : ''}>
              {reportsLoading ? (
                <Alert tone="gray">Loading…</Alert>
              ) : searchedReports.length === 0 ? (
                <EmptyState
                  title={hasSearch || hasDateFilter ? 'No matching records' : 'No reports'}
                  icon={Inbox01}
                />
              ) : (
                <TableCard.Root>
                  <TableCard.Header
                    title="Reports"
                    badge={`${searchedReports.length}`}
                  />
                  <Table aria-label="User feedback reports" selectionMode="none">
                    <Table.Header>
                      <Table.Head id="reporter" label="Reporter" isRowHeader />
                      <Table.Head id="category" label="Category" />
                      <Table.Head id="sentiment" label="Sentiment" />
                      <Table.Head id="summary" label="Summary" />
                      <Table.Head id="time" label="Submitted" />
                    </Table.Header>
                    <Table.Body items={tableItems}>
                      {(report) => {
                        const cat = categoryMeta(report.category);
                        const sent = sentimentMeta(report.tag);
                        const CatIcon = cat.icon;
                        const SentIcon = sent?.icon;
                        const isSelected = expandedReportId === report.id;

                        return (
                          <Table.Row
                            id={report.id}
                            className={isSelected ? 'bg-brand-primary/30 hover:bg-brand-primary/40' : undefined}
                            onAction={() => handleRowSelect(report.id)}
                          >
                            <Table.Cell>
                              <div className="flex items-center gap-3">
                                <div className="relative">
                                  <Avatar size="sm" initials={report.initials} contrastBorder />
                                  {!report.isRead ? (
                                    <span
                                      className="absolute -right-0.5 -top-0.5 size-2.5 rounded-full bg-brand-solid ring-2 ring-primary"
                                      aria-label="Unread"
                                    />
                                  ) : null}
                                </div>
                                <div className="min-w-0">
                                  <p className="truncate text-sm font-semibold text-primary">{report.name}</p>
                                  {!report.isRead ? (
                                    <p className="text-[10px] font-medium text-brand-secondary">New</p>
                                  ) : null}
                                </div>
                              </div>
                            </Table.Cell>
                            <Table.Cell>
                              <BadgeWithIcon
                                type="pill-color"
                                color={cat.color}
                                size="sm"
                                iconLeading={CatIcon}
                              >
                                {report.category}
                              </BadgeWithIcon>
                            </Table.Cell>
                            <Table.Cell>
                              {sent && SentIcon ? (
                                <BadgeWithIcon
                                  type="pill-color"
                                  color={sent.color}
                                  size="sm"
                                  iconLeading={SentIcon}
                                >
                                  {report.tag}
                                </BadgeWithIcon>
                              ) : (
                                <span className="text-xs italic text-quaternary">Unscored</span>
                              )}
                            </Table.Cell>
                            <Table.Cell>
                              <p className="max-w-xs truncate text-sm text-secondary" title={report.summary || undefined}>
                                <span aria-hidden="true">{excerpt(report.summary)}</span>
                                <span className="sr-only">{report.summary || 'No summary'}</span>
                              </p>
                            </Table.Cell>
                            <Table.Cell>
                              <span className="whitespace-nowrap text-sm text-tertiary">{report.timeLabel}</span>
                            </Table.Cell>
                          </Table.Row>
                        );
                      }}
                    </Table.Body>
                  </Table>
                  <div className="border-t border-secondary px-4 pb-4 md:px-6">
                    <ListPagination
                      page={currentPage}
                      totalItems={searchedReports.length}
                      pageSize={PAGE_SIZE}
                      onPageChange={setCurrentPage}
                      itemLabel="reports"
                    />
                  </div>
                </TableCard.Root>
              )}
            </div>

            {selectedReport ? (
              <div className="xl:col-span-2">
                <ReportDetailPanel
                  report={selectedReport}
                  onClose={() => onToggleReportDetails(selectedReport.id)}
                  onViewUser={onViewUser}
                />
              </div>
            ) : null}
          </div>
        </div>
      </div>

      <ExportDialog
        open={exportOpen}
        onClose={() => setExportOpen(false)}
        title="Export"
        scope={exportScope}
        onScopeChange={setExportScope}
        scopeOptions={[
          { id: 'filtered', label: 'Current view', count: filteredReports.length },
          { id: 'all', label: 'All records', count: allFilteredReports.length },
        ]}
        datePreset={datePreset}
        onDatePresetChange={setDatePreset}
        datePresets={[
          ['7d', 'Last 7 Days'],
          ['30d', 'Last 30 Days'],
          ['90d', 'Last 90 Days'],
          ['all', 'All Time'],
          ['custom', 'Custom'],
        ]}
        customStart={customStart}
        customEnd={customEnd}
        onCustomStartChange={setCustomStart}
        onCustomEndChange={setCustomEnd}
        previewStats={[
          { label: 'Total', value: exportRows.length },
          { label: 'Positive', value: sentimentCounts.pos },
          { label: 'Negative', value: sentimentCounts.neg },
        ]}
        formats={['csv']}
        rowCount={exportRows.length}
        onDownloadCsv={handleDownloadCsv}
        csvLabel="Feedback (CSV)"
      />
    </>
  );
}

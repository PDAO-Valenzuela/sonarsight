import { useEffect, useMemo, useRef, useState } from 'react';
import {
  ChevronRight,
  DownloadCloud02,
  FileX02,
  Lock01,
  RefreshCcw01,
  SearchLg,
  User01,
} from '@untitledui/icons';
import AppHeader from '../components/AppHeader';
import { DenominationPills } from '../components/DenominationBadge';
import ExportDialog from '../components/ExportDialog';
import { Alert } from '@/components/ui/Alert';
import { Badge } from '@/components/ui/base/badges/badges';
import { Button } from '@/components/ui/base/buttons/button';
import { EmptyState } from '@/components/ui/EmptyState';
import { FilterBar } from '@/components/ui/FilterBar';
import { FilterSelect } from '@/components/ui/FilterSelect';
import { ListPagination, PAGE_SIZE } from '@/components/ui/ListPagination';
import { Toast } from '@/components/ui/Toast';
import CaseDetailView from './CaseDetailView';
import {
  DENOMINATION_CATALOG,
  displayStatusLabel,
  downloadIncidentCsv,
  downloadIncidentExcel,
  buildExecutiveStats,
  buildExportReportMeta,
  filterIncidentsByDateRange,
  formatDateTime,
  formatDenominationLabel,
  formatPeso,
  itemMatchesFilter,
  loadCounterfeitReports,
  normalizeVenue,
  STATUS_CLOSED,
  STATUS_FILTERS,
  STATUS_IN_REVIEW,
  STATUS_PENDING,
  VALENZUELA_BARANGAYS,
} from '../lib/counterfeitIncidents';

const selectClass = 'rounded-lg border border-primary bg-primary px-3 py-2 text-sm text-primary shadow-xs';

const statusBadgeColor = (status) => {
  if (status === STATUS_PENDING) return 'warning';
  if (status === STATUS_IN_REVIEW) return 'blue';
  if (status === STATUS_CLOSED) return 'success';
  return 'gray';
};

const SORT_ITEMS = [
  { id: 'latest', label: 'Latest First' },
  { id: 'oldest', label: 'Oldest First' },
];

// Unworked cases are triaged first-in, first-out; history views read newest first.
const TRIAGE_STATUS_FILTERS = new Set(['open', STATUS_PENDING]);
const defaultSortForStatus = (statusFilter) => (
  TRIAGE_STATUS_FILTERS.has(statusFilter) ? 'oldest' : 'latest'
);

export default function CounterfeitReportsView({
  dataError,
  incidents,
  incidentsLoading,
  initialCaseId = null,
  initialCaseNumber = null,
  initialStatusFilter = null,
  initialBarangayFilter = null,
  initialDenomFilter = null,
  initialVenueFilter = null,
  onCaseFocusConsumed,
  onFiltersConsumed,
  onGoToSettings,
  onNotificationsClick: _onNotificationsClick,
  onPrintDossier,
  onRefresh,
  onSaveDocket,
  usedMockData,
}) {
  const [query, setQuery] = useState('');
  const [refreshing, setRefreshing] = useState(false);
  const [selectedCase, setSelectedCase] = useState(null);
  const [page, setPage] = useState(1);
  const [sortDir, setSortDir] = useState('latest');
  const [statusFilter, setStatusFilter] = useState('all');
  const [barangayFilter, setBarangayFilter] = useState('all');
  const [denomFilter, setDenomFilter] = useState('all');
  const [venueFilter, setVenueFilter] = useState('all');
  const [exportOpen, setExportOpen] = useState(false);
  const [exportScope, setExportScope] = useState('filtered');
  const [datePreset, setDatePreset] = useState('30d');
  const [customStart, setCustomStart] = useState('');
  const [customEnd, setCustomEnd] = useState('');
  const [includePatternSummary, setIncludePatternSummary] = useState(true);
  const [toast, setToast] = useState(null);
  const toastTimerRef = useRef(null);

  const showToast = (next) => {
    if (toastTimerRef.current) clearTimeout(toastTimerRef.current);
    setToast(next);
    toastTimerRef.current = setTimeout(() => setToast(null), 3500);
  };

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    const rows = (incidents || []).filter((row) => {
      if (statusFilter === 'open') {
        if (row.status !== STATUS_PENDING && row.status !== STATUS_IN_REVIEW) return false;
      } else if (statusFilter === 'flagged') {
        if (row.status !== STATUS_IN_REVIEW && row.status !== STATUS_CLOSED) return false;
      } else if (statusFilter !== 'all' && row.status !== statusFilter) {
        return false;
      }
      if (barangayFilter !== 'all' && row.barangay !== barangayFilter) return false;
      if (denomFilter !== 'all') {
        const [amount, kind] = denomFilter.split(':');
        if (String(row.denomination) !== amount || row.instrument_type !== kind) {
          if (!itemMatchesFilter(row.items, amount, kind)) return false;
        }
      }
      if (venueFilter !== 'all' && normalizeVenue(row.venue_type) !== venueFilter) return false;
      if (!q) return true;
      return [
        row.case_number,
        row.barangay,
        row.venue_type,
        row.reporter_name,
        row.status,
        formatDenominationLabel(row.denomination, row.instrument_type, { allowUnspecified: true }),
        (row.items || []).map((item) => formatDenominationLabel(item.denomination, item.instrument_type, { allowUnspecified: true })).join(' '),
        row.is_anonymous ? 'anonymous' : 'assistance',
      ].join(' ').toLowerCase().includes(q);
    });
    return rows.slice().sort((a, b) => {
      const da = new Date(a.created_at || 0).getTime();
      const db = new Date(b.created_at || 0).getTime();
      return sortDir === 'latest' ? db - da : da - db;
    });
  }, [incidents, query, sortDir, statusFilter, barangayFilter, denomFilter, venueFilter]);

  const totalPages = Math.max(1, Math.ceil(filtered.length / PAGE_SIZE));
  const currentPage = Math.min(page, totalPages);
  const pageRows = filtered.slice((currentPage - 1) * PAGE_SIZE, currentPage * PAGE_SIZE);

  const liveSelected = useMemo(() => {
    if (!selectedCase) return null;
    return (incidents || []).find((row) => row.id === selectedCase.id) || selectedCase;
  }, [selectedCase, incidents]);

  useEffect(() => {
    if (!initialCaseId && !initialCaseNumber) return;
    const list = incidents || [];
    if (!list.length) return;
    const match = list.find((row) => (
      (initialCaseId != null && String(row.id) === String(initialCaseId))
      || (initialCaseNumber && row.case_number === initialCaseNumber)
    ));
    if (!match) return;
    setSelectedCase(match);
    onCaseFocusConsumed?.();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- consume focus props once when set
  }, [initialCaseId, initialCaseNumber, incidents]);

  useEffect(() => {
    let applied = false;
    if (initialStatusFilter) {
      setStatusFilter(initialStatusFilter);
      setSortDir(defaultSortForStatus(initialStatusFilter));
      applied = true;
    }
    if (initialBarangayFilter) {
      setBarangayFilter(initialBarangayFilter);
      applied = true;
    }
    if (initialDenomFilter) {
      setDenomFilter(initialDenomFilter);
      applied = true;
    }
    if (initialVenueFilter) {
      setVenueFilter(initialVenueFilter);
      applied = true;
    }
    if (applied) {
      setPage(1);
      onFiltersConsumed?.();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [initialStatusFilter, initialBarangayFilter, initialDenomFilter]);

  const resetPage = () => setPage(1);

  const exportRows = useMemo(() => {
    const source = exportScope === 'all' ? (incidents || []) : filtered;
    return filterIncidentsByDateRange(source, datePreset, customStart, customEnd);
  }, [exportScope, incidents, filtered, datePreset, customStart, customEnd]);

  const exportStats = useMemo(() => buildExecutiveStats(exportRows), [exportRows]);

  const generateOfficialPdf = () => {
    if (onPrintDossier) {
      onPrintDossier({
        mode: 'masterlist',
        incidents: exportRows,
        feedback: [],
        // Counterfeit PDF always includes Venue / Denom / Top 5 as Section 1.
        includePatternSummary: true,
        meta: buildExportReportMeta({
          scope: exportScope,
          datePreset,
          customStart,
          customEnd,
          statusFilter: exportScope === 'filtered' ? statusFilter : 'all',
          source: 'counterfeit',
        }),
      });
    } else {
      window.setTimeout(() => window.print(), 80);
    }
    setExportOpen(false);
    showToast({
      tone: 'success',
      title: 'PDF ready',
      description: `${exportRows.length} incident${exportRows.length === 1 ? '' : 's'}.`,
    });
  };

  const handleDownloadCsv = () => {
    downloadIncidentCsv(exportRows);
    setExportOpen(false);
    showToast({
      tone: 'success',
      title: 'Export ready',
      description: `${exportRows.length} row${exportRows.length === 1 ? '' : 's'}.`,
    });
  };

  const handleDownloadExcel = async () => {
    await downloadIncidentExcel(exportRows);
    setExportOpen(false);
    showToast({
      tone: 'success',
      title: 'Export ready',
      description: `${exportRows.length} row${exportRows.length === 1 ? '' : 's'}.`,
    });
  };

  const statusItems = STATUS_FILTERS.map((item) => ({ id: item.value, label: item.label }));
  const barangayItems = [
    { id: 'all', label: 'All Barangays' },
    ...VALENZUELA_BARANGAYS.map((name) => ({ id: name, label: name })),
  ];
  const denomItems = [
    { id: 'all', label: 'All Bills & Coins' },
    ...DENOMINATION_CATALOG.map((item) => ({
      id: `${item.value}:${item.instrumentType}`,
      label: formatDenominationLabel(item.value, item.instrumentType),
    })),
  ];

  return (
    <>
      <AppHeader />
      <Toast
        open={Boolean(toast)}
        tone={toast?.tone || 'success'}
        title={toast?.title}
        description={toast?.description}
        onClose={() => setToast(null)}
      />

      <div className="min-h-[calc(100vh-3.5rem)] bg-secondary p-4 sm:p-6 md:p-8">
        {liveSelected ? (
          <CaseDetailView
            incident={liveSelected}
            incidents={filtered}
            onBack={() => setSelectedCase(null)}
            onSave={onSaveDocket}
            onSelectCase={setSelectedCase}
          />
        ) : (
          <div className="mx-auto max-w-7xl space-y-5">
            <div className="flex flex-col gap-4 lg:flex-row lg:items-center lg:justify-between">
              <h2 className="font-display text-display-sm font-semibold tracking-tight text-primary">
                Counterfeit Incidents
              </h2>
              <div className="flex flex-col gap-2 sm:flex-row sm:items-center">
                <div className="relative">
                  <SearchLg className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-fg-quaternary" aria-hidden="true" />
                  <input
                    type="search"
                    className={`${selectClass} h-10 w-full pl-9 sm:w-72`}
                    aria-label="Search cases, barangay, or venue"
                    placeholder="Search cases, barangay, venue…"
                    value={query}
                    onChange={(e) => {
                      setQuery(e.target.value);
                      resetPage();
                    }}
                  />
                </div>
                <Button
                  color="secondary"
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
                  isDisabled={refreshing || incidentsLoading}
                  isLoading={refreshing || incidentsLoading}
                  onClick={async () => {
                    setRefreshing(true);
                    try {
                      const { rows, error } = await loadCounterfeitReports();
                      if (onRefresh) {
                        // On failure, let the parent reload so it shows and logs the error
                        // instead of replacing the list with an empty array.
                        if (!error && Array.isArray(rows)) {
                          await onRefresh(rows);
                        } else {
                          await onRefresh();
                        }
                      }
                    } finally {
                      setRefreshing(false);
                    }
                  }}
                >
                  Refresh
                </Button>
              </div>
            </div>

            <FilterBar title="Filters">
              <FilterSelect
                label="Sort"
                value={sortDir}
                onChange={(value) => { setSortDir(value); resetPage(); }}
                items={SORT_ITEMS}
              />
              <FilterSelect
                label="Status"
                value={statusFilter}
                onChange={(value) => {
                  setStatusFilter(value);
                  setSortDir(defaultSortForStatus(value));
                  resetPage();
                }}
                items={statusItems}
              />
              <FilterSelect
                label="Barangay"
                value={barangayFilter}
                onChange={(value) => { setBarangayFilter(value); resetPage(); }}
                items={barangayItems}
              />
              <FilterSelect
                label="Denomination"
                value={denomFilter}
                onChange={(value) => { setDenomFilter(value); resetPage(); }}
                items={denomItems}
              />
            </FilterBar>

            {dataError && !usedMockData ? (
              <Alert tone="warning">{dataError}</Alert>
            ) : null}

            {incidentsLoading ? (
              <Alert tone="gray">Loading…</Alert>
            ) : pageRows.length === 0 ? (
              <EmptyState
                title="No matching records"
                icon={FileX02}
              />
            ) : (
              <section className="overflow-hidden rounded-2xl border border-secondary bg-primary shadow-xs">
                <div className="overflow-x-auto">
                  <table className="w-full min-w-[980px] text-left text-sm">
                    <caption className="sr-only">Counterfeit incidents</caption>
                    <thead>
                      <tr className="border-b border-secondary bg-secondary text-xs font-semibold uppercase tracking-wide text-tertiary">
                        <th className="px-5 py-2.5 lg:px-3">Case Number</th>
                        <th className="px-5 py-2.5 lg:px-3">Denomination</th>
                        <th className="px-5 py-2.5 lg:px-3">Barangay &amp; Venue</th>
                        <th className="px-5 py-2.5 lg:px-3">Mode</th>
                        <th className="px-5 py-2.5 lg:px-3">Status</th>
                        <th className="px-5 py-2.5 lg:px-3">Date/Time</th>
                        <th className="px-5 py-2.5 text-right lg:px-3">Action</th>
                      </tr>
                    </thead>
                    <tbody>
                      {pageRows.map((row) => {
                        const { date, time } = formatDateTime(row.created_at);
                        return (
                          <tr
                            key={row.id}
                            className="cursor-pointer border-b border-secondary last:border-0 hover:bg-primary_hover"
                            onClick={() => setSelectedCase(row)}
                          >
                            <td className="whitespace-nowrap px-5 py-2.5 font-semibold text-primary lg:px-3">
                              <button
                                type="button"
                                className="border-0 bg-transparent p-0 text-left font-semibold text-primary"
                                aria-label={`Open case ${row.case_number}, ${row.barangay}, ${displayStatusLabel(row)}`}
                                onClick={(event) => {
                                  event.stopPropagation();
                                  setSelectedCase(row);
                                }}
                              >
                                {row.case_number}
                              </button>
                              {row.reporter_updated ? (
                                <p className="mt-0.5 text-xs font-medium text-tertiary">Edited by reporter</p>
                              ) : null}
                            </td>
                            <td className="px-5 py-2.5 lg:px-3">
                              <DenominationPills items={row.items} />
                            </td>
                            <td className="px-5 py-2.5 lg:px-3">
                              <p className="font-medium text-primary">{row.barangay}</p>
                              <p className="text-xs text-tertiary">
                                {[row.venue_type, row.when_happened].filter(Boolean).join(' · ')}
                                {row.source_location && row.source_location !== 'Not provided'
                                  ? ` · ${row.source_location}`
                                  : ''}
                                {row.photos?.length ? ' · Photo' : ''}
                              </p>
                            </td>
                            <td className="px-5 py-2.5 text-secondary lg:px-3">
                              {row.is_anonymous ? (
                                <span className="inline-flex items-center gap-1.5"><Lock01 className="size-3.5" aria-hidden="true" /> Anonymous</span>
                              ) : (
                                <span className="inline-flex items-center gap-1.5"><User01 className="size-3.5" aria-hidden="true" /> Assistance</span>
                              )}
                            </td>
                            <td className="px-5 py-2.5 lg:px-3">
                              <Badge type="pill-color" color={statusBadgeColor(row.status)} size="sm">
                                {displayStatusLabel(row)}
                              </Badge>
                            </td>
                            <td className="whitespace-nowrap px-5 py-2.5 text-tertiary lg:px-3">{date} · {time}</td>
                            <td className="px-5 py-2.5 text-right lg:px-3">
                              <ChevronRight className="ml-auto size-4 text-fg-quaternary" aria-hidden="true" />
                            </td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
                <div className="border-t border-secondary bg-secondary px-3 py-3">
                  <ListPagination
                    page={currentPage}
                    totalItems={filtered.length}
                    pageSize={PAGE_SIZE}
                    onPageChange={setPage}
                    itemLabel="records"
                  />
                </div>
              </section>
            )}
          </div>
        )}
      </div>

      {exportOpen && (
        <ExportDialog
          open={exportOpen}
          onClose={() => setExportOpen(false)}
          title="Export"
          scope={exportScope}
          onScopeChange={setExportScope}
          scopeOptions={[
            { id: 'filtered', label: 'Current view', count: filtered.length },
            { id: 'all', label: 'All records', count: (incidents || []).length },
          ]}
          datePreset={datePreset}
          onDatePresetChange={setDatePreset}
          datePresets={[
            ['7d', 'Last 7 Days'],
            ['30d', 'Last 30 Days'],
            ['quarter', 'Current Quarter'],
            ['custom', 'Custom'],
          ]}
          customStart={customStart}
          customEnd={customEnd}
          onCustomStartChange={setCustomStart}
          onCustomEndChange={setCustomEnd}
          previewStats={[
            { label: 'Total Cases', value: exportStats.total },
            { label: 'Confirmed Fakes', value: exportStats.confirmedFakes },
            { label: 'Top Barangay', value: exportStats.topBarangay },
          ]}
          previewFooter={`${formatPeso(exportStats.interceptedValue)} intercepted`}
          formats={['csv']}
          onDownloadCsv={handleDownloadCsv}
          csvLabel="Incidents (CSV)"
          rowCount={exportRows.length}
          filteredIncidentCount={exportRows.length}
          filteredFeedbackCount={0}
        />
      )}
    </>
  );
}

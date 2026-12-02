import { useEffect, useMemo, useState } from 'react';
import {
  AlertTriangle,
  CheckCircle,
  CheckVerified01,
  Download01,
  Key01,
  LogIn01,
  LogOut01,
  User01,
} from '@untitledui/icons';
import AppHeader from '../components/AppHeader';
import ExportDialog from '../components/ExportDialog';
import { Alert } from '@/components/ui/Alert';
import { Table, TableCard } from '@/components/ui/application/table/table';
import { Badge, BadgeWithIcon } from '@/components/ui/base/badges/badges';
import { Button } from '@/components/ui/base/buttons/button';
import { DateFilterField } from '@/components/ui/DateFilterField';
import { EmptyState } from '@/components/ui/EmptyState';
import { FilterBar } from '@/components/ui/FilterBar';
import { FilterSelect } from '@/components/ui/FilterSelect';
import { ListPagination, PAGE_SIZE } from '@/components/ui/ListPagination';
import { filterIncidentsByDateRange } from '../lib/counterfeitIncidents';

const CATEGORY_ITEMS = [
  { id: 'all', label: 'All events' },
  { id: 'auth', label: 'Sign-in' },
  { id: 'cases', label: 'Cases' },
  { id: 'feedback', label: 'Feedback' },
  { id: 'exports', label: 'Exports' },
  { id: 'settings', label: 'Settings' },
  { id: 'release', label: 'App release' },
  { id: 'other', label: 'Other' },
];

const STATUS_ITEMS = [
  { id: 'all', label: 'All statuses' },
  { id: 'ok', label: 'Success' },
  { id: 'error', label: 'Error' },
  { id: 'idle', label: 'Idle' },
];

function actionBadgeMeta(log) {
  if (log.status === 'error') {
    return { color: 'error', icon: AlertTriangle };
  }
  if (log.eventType === 'login') {
    return { color: 'brand', icon: LogIn01 };
  }
  if (log.eventType === 'logout') {
    return { color: 'gray', icon: LogOut01 };
  }
  const action = log.action?.toLowerCase();
  if (action === 'password changed') {
    return { color: 'success', icon: Key01 };
  }
  if (action === 'username changed') {
    return { color: 'success', icon: User01 };
  }
  if (action === 'apk_published' || action === 'apk published') {
    return { color: 'success', icon: CheckVerified01 };
  }
  if (action === 'apk_downloaded' || action === 'apk downloaded') {
    return { color: 'indigo', icon: Download01 };
  }
  return { color: 'indigo', icon: CheckCircle };
}

function statusBadgeColor(status) {
  if (status === 'error') return 'error';
  if (status === 'idle') return 'gray';
  return 'success';
}

function statusLabel(status) {
  if (status === 'error') return 'Error';
  if (status === 'idle') return 'Idle';
  return 'Success';
}

function logRowId(log, index) {
  if (log.id != null) return String(log.id);
  if (log.createdAt) return `${log.createdAt}-${log.adminId || index}`;
  return `activity-${index}`;
}

export default function ActivityView({
  activityInsertError,
  activityLoading,
  activityLogs: allActivityLogs = [],
  adminName: _adminName,
  adminRole: _adminRole,
  dataError,
  onNotificationsClick: _onNotificationsClick,
  onExport,
  onGoToSettings,
  onRetry,
  unreadCount: _unreadCount,
}) {
  const [dateFrom, setDateFrom] = useState('');
  const [dateTo, setDateTo] = useState('');
  const [categoryFilter, setCategoryFilter] = useState('all');
  const [statusFilter, setStatusFilter] = useState('all');
  const [currentPage, setCurrentPage] = useState(1);
  const [exportOpen, setExportOpen] = useState(false);
  const [exportScope, setExportScope] = useState('filtered');
  const [datePreset, setDatePreset] = useState('custom');
  const [customStart, setCustomStart] = useState('');
  const [customEnd, setCustomEnd] = useState('');
  const hasDateFilter = Boolean(dateFrom || dateTo);
  const hasAnyFilter = hasDateFilter || categoryFilter !== 'all' || statusFilter !== 'all';
  const filteredActivityLogs = allActivityLogs.filter((log) => {
    if (categoryFilter !== 'all' && log.category !== categoryFilter) return false;
    if (statusFilter !== 'all' && log.status !== statusFilter) return false;
    if (!log.createdAt) return true;
    const ts = new Date(log.createdAt).getTime();
    if (dateFrom) {
      const from = new Date(dateFrom).setHours(0, 0, 0, 0);
      if (ts < from) return false;
    }
    if (dateTo) {
      const to = new Date(dateTo).setHours(23, 59, 59, 999);
      if (ts > to) return false;
    }
    return true;
  });

  useEffect(() => {
    setCurrentPage(1);
  }, [filteredActivityLogs.length, categoryFilter, statusFilter, dateFrom, dateTo]);

  useEffect(() => {
    if (exportOpen) {
      setCustomStart(dateFrom);
      setCustomEnd(dateTo);
      setDatePreset(dateFrom || dateTo ? 'custom' : 'all');
    }
  }, [exportOpen, dateFrom, dateTo]);

  const exportRows = useMemo(() => {
    const source = exportScope === 'filtered' ? filteredActivityLogs : allActivityLogs;
    const withTimestamp = (source || []).map((log) => ({
      ...log,
      created_at: log.createdAt,
      timestamp: log.createdAt ? new Date(log.createdAt).getTime() : 0,
    }));
    return filterIncidentsByDateRange(
      withTimestamp,
      datePreset,
      customStart || (exportScope === 'filtered' ? dateFrom : ''),
      customEnd || (exportScope === 'filtered' ? dateTo : '')
    );
  }, [allActivityLogs, filteredActivityLogs, datePreset, customStart, customEnd, exportScope, dateFrom, dateTo]);

  const pageStart = (currentPage - 1) * PAGE_SIZE;
  const pagedLogs = filteredActivityLogs.slice(pageStart, pageStart + PAGE_SIZE);
  const tableItems = pagedLogs.map((log, index) => ({
    ...log,
    id: logRowId(log, pageStart + index),
  }));

  const activityHeader = ['Admin Name', 'Action', 'Status', 'Details', 'Date', 'Time', 'IP', 'Location'];
  const mapActivityRow = (log) => [
    log.name,
    log.action,
    statusLabel(log.status),
    log.detail,
    log.date,
    log.time,
    log.ip,
    log.location,
  ];

  const handleDownloadCsv = () => {
    setExportOpen(false);
    onExport(exportRows, 'activity-logs.csv', activityHeader, mapActivityRow, 'csv');
  };

  const handleDownloadExcel = () => {
    setExportOpen(false);
    onExport(exportRows, 'activity-logs.xlsx', activityHeader, mapActivityRow, 'excel');
  };

  return (
    <>
      <AppHeader />

      <section className="space-y-6 p-4 sm:space-y-8 sm:p-6 lg:p-8">
        {dataError ? (
          <Alert tone="error" title={dataError}>
            {onRetry ? (
              <div className="mt-2">
                <Button type="button" color="secondary" size="sm" onClick={onRetry}>
                  Retry
                </Button>
              </div>
            ) : null}
          </Alert>
        ) : null}
        {activityInsertError ? (
          <Alert tone="error">Unable to save activity log: {activityInsertError}</Alert>
        ) : null}

        <div className="space-y-5">
          <div>
            <h2 className="font-display text-display-sm font-semibold text-primary">Activity Logs</h2>
          </div>

          <FilterBar
            title="Filters"
            actions={
              <>
                {hasAnyFilter ? (
                  <Button
                    type="button"
                    color="secondary"
                    size="sm"
                    onClick={() => {
                      setDateFrom('');
                      setDateTo('');
                      setCategoryFilter('all');
                      setStatusFilter('all');
                    }}
                  >
                    Clear filters
                  </Button>
                ) : null}
                <Button
                  type="button"
                  color="primary"
                  size="sm"
                  iconLeading={Download01}
                  onClick={() => setExportOpen(true)}
                >
                  Export
                </Button>
              </>
            }
          >
            <FilterSelect
              label="Event"
              value={categoryFilter}
              onChange={setCategoryFilter}
              items={CATEGORY_ITEMS}
            />

            <FilterSelect
              label="Status"
              value={statusFilter}
              onChange={setStatusFilter}
              items={STATUS_ITEMS}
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
        </div>

        {activityLoading ? (
          <Alert tone="gray">Loading…</Alert>
        ) : filteredActivityLogs.length === 0 ? (
          <EmptyState
            title={hasAnyFilter ? 'No matching records' : 'No records'}
          />
        ) : (
          <TableCard.Root>
            <TableCard.Header
              title="Log"
              badge={`${filteredActivityLogs.length}`}
            />
            <Table aria-label="Session history" selectionMode="none">
              <Table.Header>
                <Table.Head id="name" label="Admin" isRowHeader />
                <Table.Head id="action" label="Action" />
                <Table.Head id="timestamp" label="Timestamp" />
                <Table.Head id="location" label="Location / IP" />
                <Table.Head id="status" label="Status" />
              </Table.Header>
              <Table.Body items={tableItems}>
                {(log) => {
                  const actionMeta = actionBadgeMeta(log);
                  return (
                    <Table.Row id={log.id}>
                      <Table.Cell>
                        <div className="flex items-center gap-3">
                          <div
                            className={`flex size-8 items-center justify-center rounded-lg text-xs font-semibold ${
                              log.eventType === 'logout'
                                ? 'bg-secondary text-secondary'
                                : log.eventType === 'login'
                                  ? 'bg-brand-primary text-brand-secondary'
                                  : 'bg-utility-indigo-50 text-utility-indigo-700'
                            }`}
                          >
                            {log.initials}
                          </div>
                          <div>
                            <p className="text-sm font-semibold text-primary">{log.name}</p>
                            <p className="text-[10px] text-quaternary">ID: {log.adminId}</p>
                          </div>
                        </div>
                      </Table.Cell>
                      <Table.Cell>
                        <BadgeWithIcon
                          type="pill-color"
                          color={actionMeta.color}
                          size="sm"
                          iconLeading={actionMeta.icon}
                        >
                          {log.action}
                        </BadgeWithIcon>
                        {log.detail ? (
                          <p className="mt-1 max-w-[16rem] break-words text-xs text-tertiary">{log.detail}</p>
                        ) : null}
                      </Table.Cell>
                      <Table.Cell>
                        <p className="text-sm font-medium text-primary">{log.date}</p>
                        <p className="text-xs text-quaternary">{log.time}</p>
                      </Table.Cell>
                      <Table.Cell>
                        <p className="max-w-[12rem] text-sm font-medium text-tertiary">{log.location}</p>
                        <code className="mt-1 inline-block rounded-lg bg-secondary px-2 py-0.5 font-mono text-xs text-secondary">{log.ip}</code>
                      </Table.Cell>
                      <Table.Cell>
                        <Badge type="pill-color" color={statusBadgeColor(log.status)} size="sm">
                          {statusLabel(log.status)}
                        </Badge>
                      </Table.Cell>
                    </Table.Row>
                  );
                }}
              </Table.Body>
            </Table>
            <div className="px-4 pb-4 md:px-6">
              <ListPagination
                page={currentPage}
                totalItems={filteredActivityLogs.length}
                pageSize={PAGE_SIZE}
                onPageChange={setCurrentPage}
                itemLabel="entries"
              />
            </div>
          </TableCard.Root>
        )}

      </section>

      <ExportDialog
        open={exportOpen}
        onClose={() => setExportOpen(false)}
        title="Export"
        scope={exportScope}
        onScopeChange={setExportScope}
        scopeOptions={[
          { id: 'filtered', label: 'Current view', count: filteredActivityLogs.length },
          { id: 'all', label: 'All records', count: allActivityLogs.length },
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
          { label: 'Rows', value: exportRows.length },
          {
            label: 'Scope',
            value: exportScope === 'filtered' && hasAnyFilter ? 'Filtered' : 'All',
          },
          { label: 'Period', value: datePreset },
        ]}
        formats={['csv']}
        rowCount={exportRows.length}
        onDownloadCsv={handleDownloadCsv}
        csvLabel="Activity (CSV)"
      />
    </>
  );
}

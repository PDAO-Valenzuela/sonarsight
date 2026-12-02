import { useEffect, useId, useRef, useState } from 'react';
import { AlertTriangle, XClose } from '@untitledui/icons';
import { Button } from '@/components/ui/base/buttons/button';
import { DateFilterField } from '@/components/ui/DateFilterField';

const DEFAULT_DATE_PRESETS = [
  ['7d', 'Last 7 days'],
  ['30d', 'Last 30 days'],
  ['90d', 'Last 90 days'],
  ['quarter', 'This quarter'],
  ['custom', 'Custom'],
];

/**
 * Shared export modal: scope, date range, live preview, CSV / Excel / PDF actions.
 */
export default function ExportDialog({
  open,
  onClose,
  title = 'Export',
  description = '',
  scopeOptions = [],
  scope,
  onScopeChange,
  showDateRange = true,
  datePreset,
  onDatePresetChange,
  datePresets = DEFAULT_DATE_PRESETS,
  customStart = '',
  customEnd = '',
  onCustomStartChange,
  onCustomEndChange,
  previewStats = [],
  previewFooter = '',
  showPatternSummaryOption = false,
  includePatternSummary = false,
  onIncludePatternSummaryChange,
  formats = ['csv'],
  onDownloadCsv,
  onDownloadExcel,
  onGeneratePdf,
  csvLabel = 'Incidents (CSV)',
  excelLabel = 'Incidents (Excel)',
  pdfLabel = 'PDF',
  secondaryAction = null,
  rowCount = null,
  filteredIncidentCount = null,
  filteredFeedbackCount = null,
}) {
  const titleId = useId();
  const dialogRef = useRef(null);
  const emptyNoticeRef = useRef(null);
  const [emptyExport, setEmptyExport] = useState(null);

  useEffect(() => {
    if (!open) return undefined;
    dialogRef.current?.focus();
    const onKey = (event) => {
      if (event.key === 'Escape') onClose?.();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [open, onClose]);

  useEffect(() => {
    if (!open) setEmptyExport(null);
  }, [open]);

  useEffect(() => {
    if (emptyExport) emptyNoticeRef.current?.focus();
  }, [emptyExport]);

  if (!open) return null;

  const showCsv = formats.includes('csv');
  const showExcel = formats.includes('excel') || formats.includes('xlsx');
  const showPdf = formats.includes('pdf');
  const pdfCount = filteredIncidentCount == null && filteredFeedbackCount == null
    ? null
    : (filteredIncidentCount ?? 0) + (filteredFeedbackCount ?? 0);

  // Asks before producing a file with no records instead of downloading it silently.
  const runExport = (count, kind, action) => {
    if (count === 0) {
      setEmptyExport({ kind, action });
      return;
    }
    action?.();
  };

  const handleExportAnyway = () => {
    const action = emptyExport?.action;
    setEmptyExport(null);
    action?.();
  };

  return (
    <div className="no-print fixed inset-0 z-[60] flex items-center justify-center bg-overlay/70 p-4">
      <div
        ref={dialogRef}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        tabIndex={-1}
        className="w-full max-w-xl rounded-2xl border border-secondary bg-primary p-6 shadow-xl outline-none"
      >
        <div className="mb-4 flex items-start justify-between">
          <div>
            <h3 id={titleId} className="font-display text-lg font-semibold text-primary">{title}</h3>
            {description ? <p className="text-sm text-tertiary">{description}</p> : null}
          </div>
          <Button color="tertiary" size="sm" iconLeading={XClose} onClick={onClose} aria-label="Close" />
        </div>

        {scopeOptions.length > 0 ? (
          <fieldset className="mb-4 space-y-2">
            <legend className="mb-1 text-xs font-medium text-secondary">Scope</legend>
            {scopeOptions.map((option) => (
              <label key={option.id} className="flex items-center gap-2 text-sm text-primary">
                <input
                  type="radio"
                  name="export-scope"
                  checked={scope === option.id}
                  onChange={() => onScopeChange?.(option.id)}
                />
                {option.label}
                {option.count != null ? ` (${option.count})` : ''}
              </label>
            ))}
          </fieldset>
        ) : null}

        {showDateRange ? (
          <fieldset className="mb-4">
            <legend className="mb-1 text-xs font-medium text-secondary">Date Range</legend>
            <div className="grid grid-cols-2 gap-2">
              {datePresets.map(([value, label]) => (
                <button
                  key={value}
                  type="button"
                  className={`rounded-lg border px-3 py-2 text-left text-sm ${
                    datePreset === value
                      ? 'border-brand bg-brand-primary font-medium text-brand-secondary'
                      : 'border-secondary bg-primary text-secondary hover:bg-primary_hover'
                  }`}
                  aria-pressed={datePreset === value}
                  onClick={() => onDatePresetChange?.(value)}
                >
                  {label}
                </button>
              ))}
            </div>
            {datePreset === 'custom' ? (
              <div className="mt-2 grid grid-cols-2 gap-2">
                <DateFilterField
                  label="Start"
                  value={customStart}
                  onChange={onCustomStartChange}
                />
                <DateFilterField
                  label="End"
                  value={customEnd}
                  onChange={onCustomEndChange}
                />
              </div>
            ) : null}
          </fieldset>
        ) : null}

        {previewStats.length > 0 ? (
          <div className="mb-4 grid grid-cols-3 gap-2 rounded-xl border border-secondary bg-secondary p-3 text-center">
            {previewStats.map((stat) => (
              <div key={stat.label}>
                <p className="text-xs font-medium text-tertiary">{stat.label}</p>
                <p className={`font-semibold text-primary ${typeof stat.value === 'number' ? 'text-lg' : 'text-sm'}`}>
                  {stat.value}
                </p>
              </div>
            ))}
          </div>
        ) : null}

        {previewFooter ? (
          <p className="mb-4 text-xs text-tertiary">{previewFooter}</p>
        ) : null}

        {showPatternSummaryOption && showPdf ? (
          <label className="mb-4 flex items-start gap-2 text-sm text-primary">
            <input
              type="checkbox"
              className="mt-0.5"
              checked={includePatternSummary}
              onChange={(e) => onIncludePatternSummaryChange?.(e.target.checked)}
            />
            <span>
              <span className="font-medium">Include pattern tables</span>
            </span>
          </label>
        ) : null}

        {emptyExport ? (
          <div
            ref={emptyNoticeRef}
            role="alert"
            tabIndex={-1}
            className="rounded-xl border border-warning-200 bg-warning-primary p-4 outline-none"
          >
            <div className="flex items-start gap-3">
              <AlertTriangle className="mt-0.5 size-5 shrink-0 text-fg-warning-primary" aria-hidden="true" />
              <div>
                <p className="text-sm font-semibold text-warning-primary">Nothing to export</p>
                <p className="mt-1 text-sm text-secondary">
                  No records match the selected filters.{' '}
                  {emptyExport.kind === 'pdf'
                    ? 'The report will show zero counts.'
                    : 'The file will contain headings only.'}
                </p>
              </div>
            </div>
            <div className="mt-4 flex flex-col gap-2 sm:flex-row sm:justify-end">
              <Button color="secondary" size="md" onClick={onClose}>
                Close
              </Button>
              <Button color="primary" size="md" onClick={handleExportAnyway}>
                Export anyway
              </Button>
            </div>
          </div>
        ) : (
          <div className="flex flex-col gap-2 sm:flex-row sm:flex-wrap sm:justify-end">
            {secondaryAction ? (
              <Button color="tertiary" size="md" onClick={secondaryAction.onClick}>
                {secondaryAction.label}
              </Button>
            ) : null}
            {showCsv ? (
              <Button color="secondary" size="md" onClick={() => runExport(rowCount, 'csv', onDownloadCsv)}>
                {csvLabel}
              </Button>
            ) : null}
            {showExcel ? (
              <Button color="secondary" size="md" onClick={() => runExport(rowCount, 'excel', onDownloadExcel)}>
                {excelLabel}
              </Button>
            ) : null}
            {showPdf ? (
              <Button color="primary" size="md" onClick={() => runExport(pdfCount, 'pdf', onGeneratePdf)}>
                {pdfLabel}
              </Button>
            ) : null}
          </div>
        )}
      </div>
    </div>
  );
}

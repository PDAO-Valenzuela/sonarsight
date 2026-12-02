import * as XLSX from 'xlsx';

/** Escape formula-injection prefixes for spreadsheet cells. */
const safeCell = (value) => {
  let text = String(value ?? '');
  if (/^[=+\-@\t\r]/.test(text)) text = `'${text}`;
  return text;
};

/**
 * Download a real Excel workbook (.xlsx) from a header row + data rows.
 * @param {unknown[]} rows
 * @param {string} filename base name; `.xlsx` is ensured
 * @param {string[]} header
 * @param {(row: unknown) => unknown[]} mapRow
 */
export const downloadExcelWorkbook = (rows, filename, header, mapRow) => {
  const body = (rows || []).map((row) => {
    const mapped = typeof mapRow === 'function' ? mapRow(row) : row;
    return (Array.isArray(mapped) ? mapped : []).map(safeCell);
  });
  const sheetData = [(header || []).map(safeCell), ...body];
  const worksheet = XLSX.utils.aoa_to_sheet(sheetData);
  const workbook = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(workbook, worksheet, 'Export');
  const base = (filename || 'export').replace(/\.csv$/i, '').replace(/\.xlsx$/i, '');
  XLSX.writeFile(workbook, `${base}.xlsx`);
};
